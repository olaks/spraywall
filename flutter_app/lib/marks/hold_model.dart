import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Offset, Size;

import 'package:flutter/foundation.dart' show compute;
import 'package:flutter_onnxruntime/flutter_onnxruntime.dart';

import 'hold_trace.dart';
import 'mark_geometry.dart';
import 'outline.dart';

// The hold model (ADR 0003): MobileSAM, a small segmentation model, outlines
// the hold under a tap. Its encoder reads the whole photo once, when the
// editor opens it, at [kFrame] px on the long side; its decoder takes the tap
// and returns a few masks with a confidence each, fast enough for every tap.
// Where the model isn't there (a build without scripts/fetch_ml.sh, the
// tests) or the photo is still encoding, [traceHold] traces instead.

/// The long side of the frame the encoder reads, in px.
const kFrame = 1024;

/// The decoder's masks, in cells a side: a cell is 4 frame px.
const _maskCells = 256;

/// The least confidence in a mask taken for a hold. Measured on two walls:
/// every hold tap scored 0.885 or more, bare wall 0.6 or less.
const _minScore = 0.85;

/// A bolt's washer, as a radius in photo px: a mask this small is the bolt,
/// not the hold it's in.
const _boltPx = 8.0;

/// A photo scaled for the encoder: RGB floats 0–255, row by row, [w]×[h].
typedef FramePixels = ({Float32List rgb, int w, int h, double scale});

/// [px] scaled so its long side is [kFrame] px, each frame px the mean of
/// the photo px under it.
FramePixels framePixels(PhotoPixels px) {
  final scale = kFrame / math.max(px.width, px.height);
  final w = (px.width * scale).round(), h = (px.height * scale).round();
  final rgb = Float32List(w * h * 3);
  for (var y = 0; y < h; y++) {
    final sy0 = (y / scale).floor(), sy1 = math.max(sy0 + 1, ((y + 1) / scale).floor());
    for (var x = 0; x < w; x++) {
      final sx0 = (x / scale).floor(), sx1 = math.max(sx0 + 1, ((x + 1) / scale).floor());
      var r = 0, g = 0, b = 0, n = 0;
      for (var sy = sy0; sy < math.min(sy1, px.height); sy++) {
        var i = (sy * px.width + sx0) * 4;
        for (var sx = sx0; sx < math.min(sx1, px.width); sx++, i += 4) {
          r += px.rgba[i];
          g += px.rgba[i + 1];
          b += px.rgba[i + 2];
          n++;
        }
      }
      final o = (y * w + x) * 3;
      rgb[o]     = r / n;
      rgb[o + 1] = g / n;
      rgb[o + 2] = b / n;
    }
  }
  return (rgb: rgb, w: w, h: h, scale: scale);
}

/// Which of the decoder's masks is the hold: the most confident whose area
/// ([areas], photo px²) is more than a bolt's and no more than the largest
/// mark's on a photo [photoWidth] px wide; none when that one's confidence
/// is under [_minScore].
int? pickMask(List<double> scores, List<double> areas, double photoWidth) {
  final bolt = 2 * math.pi * _boltPx * _boltPx;
  final big  = math.pi * math.pow(kMaxMarkR * photoWidth, 2);
  final order = List.generate(scores.length, (i) => i)
    ..sort((a, b) => scores[b].compareTo(scores[a]));
  for (final i in order) {
    if (areas[i] > bolt && areas[i] <= big) {
      return scores[i] >= _minScore ? i : null;
    }
  }
  return null;
}

/// The outline of the region of [logits] (one of the decoder's masks,
/// [_maskCells] a side over the padded [kFrame]-px square) at [tap] (frame
/// px), on a photo of [photo] px scaled by [scale] to a [w]×[h] frame. The
/// mask is scaled up to frame px the way SAM does (bilinear), around the
/// region only. Null when the mask holds nothing near the tap.
Outline? maskOutline(Float32List logits, Offset tap, int w, int h,
    double scale, Size photo) {
  const cell = kFrame / _maskCells;
  // The positive cells' box, a cell wider each way, in frame px.
  var c0 = _maskCells, c1 = -1, r0 = _maskCells, r1 = -1;
  for (var r = 0; r < _maskCells; r++) {
    for (var c = 0; c < _maskCells; c++) {
      if (logits[r * _maskCells + c] > 0) {
        c0 = math.min(c0, c);
        c1 = math.max(c1, c);
        r0 = math.min(r0, r);
        r1 = math.max(r1, r);
      }
    }
  }
  if (c1 < 0) return null;
  final x0 = math.max(0, ((c0 - 1) * cell).floor());
  final y0 = math.max(0, ((r0 - 1) * cell).floor());
  final x1 = math.min(w, ((c1 + 2) * cell).ceil());
  final y1 = math.min(h, ((r1 + 2) * cell).ceil());
  final bw = x1 - x0, bh = y1 - y0;
  if (bw < 2 || bh < 2) return null;

  double at(int c, int r) => logits[r.clamp(0, _maskCells - 1) * _maskCells +
      c.clamp(0, _maskCells - 1)];
  final mask = Uint8List(bw * bh);
  for (var y = 0; y < bh; y++) {
    final v  = (y0 + y + 0.5) / cell - 0.5;
    final r  = v.floor();
    final fv = v - r;
    for (var x = 0; x < bw; x++) {
      final u  = (x0 + x + 0.5) / cell - 0.5;
      final c  = u.floor();
      final fu = u - c;
      final l = (at(c, r) * (1 - fu) + at(c + 1, r) * fu) * (1 - fv) +
                (at(c, r + 1) * (1 - fu) + at(c + 1, r + 1) * fu) * fv;
      if (l > 0) mask[y * bw + x] = 1;
    }
  }

  // The piece at the tap, or the biggest when the tap is just off it.
  final region = _pieceAt(mask, bw, bh,
      (tap.dx - x0).round().clamp(0, bw - 1), (tap.dy - y0).round().clamp(0, bh - 1));
  if (region == null) return null;
  final contour = _traceContour(region, bw, bh);
  if (contour.length < 3) return null;
  final pts = [
    for (final (x, y) in contour)
      Offset((x0 + x + 0.5) / scale, (y0 + y + 0.5) / scale),
  ];
  return simplifyOutline(pts, photo, minCut: 0.6 / scale, minArea: 1 / (scale * scale));
}

/// The 4-connected piece of [m] holding (tx, ty), or the largest piece when
/// that cell is empty; null when [m] is empty.
Uint8List? _pieceAt(Uint8List m, int w, int h, int tx, int ty) {
  final label = Int32List(w * h);
  var best = -1, bestSize = 0, at = -1;
  var next = 1;
  for (var s = 0; s < w * h; s++) {
    if (m[s] == 0 || label[s] != 0) continue;
    final id = next++;
    final stack = [s];
    label[s] = id;
    var size = 0;
    while (stack.isNotEmpty) {
      final c = stack.removeLast();
      size++;
      final x = c % w, y = c ~/ w;
      for (final (nx, ny) in [(x - 1, y), (x + 1, y), (x, y - 1), (x, y + 1)]) {
        if (nx < 0 || ny < 0 || nx >= w || ny >= h) continue;
        final n = ny * w + nx;
        if (m[n] == 1 && label[n] == 0) {
          label[n] = id;
          stack.add(n);
        }
      }
    }
    if (size > bestSize) (best, bestSize) = (id, size);
  }
  if (best < 0) return null;
  if (label[ty * w + tx] != 0) at = label[ty * w + tx];
  final keep = at > 0 ? at : best;
  return Uint8List.fromList([for (final l in label) l == keep ? 1 : 0]);
}

/// Clockwise from north, with y down.
const _dirs = [(0, -1), (1, -1), (1, 0), (1, 1), (0, 1), (-1, 1), (-1, 0), (-1, -1)];

/// The outer edge of [m]'s top-left region, cell by cell, by Moore-neighbour
/// tracing.
List<(int, int)> _traceContour(Uint8List m, int w, int h) {
  bool at(int x, int y) => x >= 0 && y >= 0 && x < w && y < h && m[y * w + x] == 1;

  (int, int)? start;
  for (var y = 0; y < h && start == null; y++) {
    for (var x = 0; x < w; x++) {
      if (at(x, y)) {
        start = (x, y);
        break;
      }
    }
  }
  if (start == null) return const [];

  // From cell p, with the empty cell we came from at [back], the next edge
  // cell clockwise and the new direction back.
  ((int, int), int)? next((int, int) p, int back) {
    for (var k = 1; k <= 8; k++) {
      final d = (back + k) % 8;
      final q = (p.$1 + _dirs[d].$1, p.$2 + _dirs[d].$2);
      if (at(q.$1, q.$2)) {
        final prevDir = _dirs[(d + 7) % 8];
        final prev    = (p.$1 + prevDir.$1, p.$2 + prevDir.$2);
        final rel     = (prev.$1 - q.$1, prev.$2 - q.$2);
        return (q, _dirs.indexOf(rel));
      }
    }
    return null;
  }

  // The cell west of the start is empty: it was scanned before it.
  final first = next(start, 6);
  if (first == null) return [start];
  final contour = [start];
  var (p, back) = first;
  for (var guard = 0; guard < 4 * w * h; guard++) {
    if (p == start) {
      final n = next(p, back);
      if (n == null || n.$1 == first.$1) break;
    }
    contour.add(p);
    final n = next(p, back)!;
    (p, back) = n;
  }
  return contour;
}

// ── The runtime ────────────────────────────────────────────────────────────

/// A photo as the encoder read it: its embedding stays in the runtime.
class HoldEmbedding {
  final OrtValue value;
  final int      w;
  final int      h;
  final double   scale;
  final Size     photo;
  HoldEmbedding(this.value, this.w, this.h, this.scale, this.photo);

  Future<void> dispose() => value.dispose();
}

/// MobileSAM's encoder and decoder, loaded from the app's assets.
class HoldModel {
  final OrtSession _encoder;
  final OrtSession _decoder;
  HoldModel._(this._encoder, this._decoder);

  /// The model, or null where it can't run: its files weren't fetched into
  /// the build, or the runtime failed to load.
  static Future<HoldModel?> load() async {
    try {
      final ort = OnnxRuntime();
      final encoder = await ort.createSessionFromAsset('assets/ml/mobile_sam_encoder.onnx');
      final decoder = await ort.createSessionFromAsset('assets/ml/mobile_sam_decoder.onnx');
      return HoldModel._(encoder, decoder);
    } catch (_) {
      return null;
    }
  }

  /// [px] read by the encoder: scaled in an isolate, then run.
  Future<HoldEmbedding> encode(PhotoPixels px) async {
    final frame = await compute(framePixels, px);
    final input = await OrtValue.fromList(frame.rgb, [frame.h, frame.w, 3]);
    try {
      final out = await _encoder.run({'input_image': input});
      return HoldEmbedding(out['image_embeddings']!, frame.w, frame.h,
          frame.scale, Size(px.width.toDouble(), px.height.toDouble()));
    } finally {
      await input.dispose();
    }
  }

  /// The outline of the hold at [tap] (normalised) in [e], or null when the
  /// model sees no hold there.
  Future<Outline?> outline(HoldEmbedding e, Offset tap) async {
    final fx = tap.dx * e.photo.width * e.scale, fy = tap.dy * e.photo.height * e.scale;
    final inputs = {
      'point_coords':   await OrtValue.fromList(Float32List.fromList([fx, fy, 0, 0]), [1, 2, 2]),
      'point_labels':   await OrtValue.fromList(Float32List.fromList([1, -1]), [1, 2]),
      'mask_input':     await OrtValue.fromList(Float32List(_maskCells * _maskCells), [1, 1, _maskCells, _maskCells]),
      'has_mask_input': await OrtValue.fromList(Float32List(1), [1]),
      'orig_im_size':   await OrtValue.fromList(
          Float32List.fromList([e.h.toDouble(), e.w.toDouble()]), [2]),
    };
    Map<String, OrtValue>? out;
    try {
      out = await _decoder.run({'image_embeddings': e.value, ...inputs});
      final scores = [
        for (final s in await out['iou_predictions']!.asFlattenedList()) (s as num).toDouble(),
      ];
      final flat   = await out['low_res_masks']!.asFlattenedList();
      final logits = flat is Float32List ? flat : Float32List.fromList([
        for (final v in flat) (v as num).toDouble(),
      ]);
      const n = _maskCells * _maskCells;
      // A cell is (4 frame px)², a frame px 1/scale photo px across.
      final cellArea = math.pow(kFrame / _maskCells / e.scale, 2).toDouble();
      final areas = [
        for (var k = 0; k < scores.length; k++)
          cellArea * _count(logits, k * n, n),
      ];
      final k = pickMask(scores, areas, e.photo.width);
      if (k == null) return null;
      return maskOutline(Float32List.sublistView(logits, k * n, (k + 1) * n),
          Offset(fx, fy), e.w, e.h, e.scale, e.photo);
    } finally {
      for (final v in inputs.values) {
        await v.dispose();
      }
      for (final v in out?.values ?? const <OrtValue>[]) {
        await v.dispose();
      }
    }
  }
}

int _count(Float32List l, int from, int n) {
  var k = 0;
  for (var i = from; i < from + n; i++) {
    if (l[i] > 0) k++;
  }
  return k;
}
