// Runs the hold tracer on the real wall photos in ../sample/ (never
// committed: they carry GPS) and draws what it traced, for judging a change
// to the tracer by eye:
//
//   flutter test tool/trace_eval_test.dart
//
// Each photo is scaled to the stored size (2560 px long edge) and tapped at
// fit zoom (radius 0.15) and zoomed in (0.08). It prints how many holds got
// an outline and how many bare-wall taps got none, and writes a contact sheet
// per photo and radius to build/trace_eval/: a crop around each tap, the tap
// a dot (blue on bare wall), the outline green, a magenta cross for none;
// and an _own sheet with each tap's outline alone, cropped to fit it.
//
// A photo with reference outlines beside it (sample/<photo>_truth.json: each
// hold's true outline and a tap inside it, in the photo's own pixels) is
// also scored: each hold is tapped, and its outline compared with the true
// one by IoU (overlap over union). A hold is good at IoU 0.7 or more;
// otherwise it leaked (the outline is over 1.25 times the true area), fell
// short (under 0.8 times), was off, or got none. The _truth sheet shows the
// true outline white and the traced one green.

// It reports by printing.
// ignore_for_file: avoid_print

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:spraywall/marks/hold_trace.dart';

const out = 'build/trace_eval';

// Taps in each photo's own pixels; the last ones are on bare wall.
const photos = {
  'sluppen': ('../sample/spray_sluppen.png', [
    (710, 480), (360, 820), (370, 540), (310, 120), (790, 680), (150, 590),
    (1200, 220), (960, 60), (874, 540), (260, 880), (1040, 530), (936, 910),
    (900, 340), (560, 220), (1100, 180), (300, 700), (520, 800),
    (100, 460), (1080, 780), (620, 1160), (430, 1330), (800, 1250),
    (1150, 300), (640, 400),
  ], [(1265, 700), (1280, 1150), (300, 1470), (1180, 1480)]),
  'plywood': ('../sample/IMG_20210522_093949634.jpg', [
    (1020, 200), (1560, 180), (820, 1088), (1440, 1220), (620, 392),
    (1960, 1688), (1820, 3460), (1500, 2172), (2740, 1180), (1188, 2880),
    (2092, 768), (220, 500), (1270, 1430), (1820, 2060),
  ], [(2400, 1800), (800, 3200), (1700, 900)]),
};

/// [path] decoded, the right way up, scaled to the stored size; and the scale.
(img.Image, double) loadPhoto(String path) {
  final bytes = File(path).readAsBytesSync();
  var src = (path.endsWith('.png') ? img.decodePng(bytes) : img.decodeJpg(bytes))!;
  src = img.bakeOrientation(src).convert(numChannels: 4);
  final scale = 2560 / (src.width > src.height ? src.width : src.height);
  src = img.copyResize(src, width: (src.width * scale).round(),
      height: (src.height * scale).round(), interpolation: img.Interpolation.average);
  return (src, scale);
}

/// A JSON point [p], in a photo's own pixels, at [scale].
math.Point<int> at(List p, double scale) => math.Point(
    ((p[0] as num) * scale).round(), ((p[1] as num) * scale).round());

/// Whether ([x], [y]) is inside [poly] (even-odd).
bool inPoly(List<math.Point<int>> poly, double x, double y) {
  var inside = false;
  for (var i = 0, j = poly.length - 1; i < poly.length; j = i++) {
    final a = poly[i], b = poly[j];
    if ((a.y > y) != (b.y > y) &&
        x < (b.x - a.x) * (y - a.y) / (b.y - a.y) + a.x) {
      inside = !inside;
    }
  }
  return inside;
}

/// The hold traced from [tap] in [px], against its true outline [truth]
/// (photo px): the outline traced, IoU, a verdict (good, leaked, short, off,
/// none), and the box round both.
({List<math.Point<int>> traced, double iou, String verdict,
  int x0, int y0, int w, int h})
    score(PhotoPixels px, List<math.Point<int>> truth, math.Point<int> tap,
        double radius) {
  final o = traceHold(px, Offset(tap.x / px.width, tap.y / px.height), radius);
  final traced = [
    for (final p in o ?? const <Offset>[])
      math.Point((p.dx * px.width).round(), (p.dy * px.height).round()),
  ];
  // Both outlines on one mask window around them.
  final all = [...truth, ...traced];
  final x0 = all.map((p) => p.x).reduce(math.min) - 2;
  final y0 = all.map((p) => p.y).reduce(math.min) - 2;
  final w  = all.map((p) => p.x).reduce(math.max) - x0 + 3;
  final h  = all.map((p) => p.y).reduce(math.max) - y0 + 3;
  final t  = fillMask(truth, x0, y0, w, h);
  var inter = 0, union = 0, tArea = 0, oArea = 0;
  if (o != null) {
    final m = fillMask(traced, x0, y0, w, h);
    for (var k = 0; k < t.length; k++) {
      inter += t[k] & m[k];
      union += t[k] | m[k];
      oArea += m[k];
    }
  }
  for (final v in t) {
    tArea += v;
  }
  final iou = union == 0 ? 0.0 : inter / union;
  final verdict = o == null              ? 'none'
                : iou >= 0.7             ? 'good'
                : oArea > 1.25 * tArea   ? 'leaked'
                : oArea < 0.8 * tArea    ? 'short'
                :                          'off';
  return (traced: traced, iou: iou, verdict: verdict, x0: x0, y0: y0, w: w, h: h);
}

/// [poly] filled on a [w]×[h] mask whose corner is at ([x0], [y0]).
Uint8List fillMask(List<math.Point<int>> poly, int x0, int y0, int w, int h) {
  final m = img.Image(width: w, height: h, numChannels: 1);
  img.fillPolygon(m, vertices: [for (final p in poly) img.Point(p.x - x0, p.y - y0)],
      color: img.ColorUint8.rgb(255, 255, 255));
  return Uint8List.fromList([for (final p in m) p.r > 0 ? 1 : 0]);
}

void main() {
  test('trace the sample photos', () {
    Directory(out).createSync(recursive: true);
    for (final MapEntry(key: name, value: (path, holds, bare)) in photos.entries) {
      if (!File(path).existsSync()) {
        print('$path: missing, skipped');
        continue;
      }
      final (src, scale) = loadPhoto(path);
      final px = PhotoPixels(src.width, src.height, src.getBytes(order: img.ChannelOrder.rgba));
      for (final radius in [0.15, 0.08]) {
        final canvas = img.Image.from(src).convert(numChannels: 3);
        var traced = 0, wallNull = 0, points = 0;
        final sw = Stopwatch()..start();
        final traces = <List<Offset>?>[];
        for (final (i, (x0, y0)) in [...holds, ...bare].indexed) {
          final x = (x0 * scale).round(), y = (y0 * scale).round();
          final o = traceHold(px, Offset(x / px.width, y / px.height), radius);
          traces.add(o);
          final onWall = i >= holds.length;
          img.fillCircle(canvas, x: x, y: y, radius: 8,
              color: onWall ? img.ColorRgb8(0, 0, 255) : img.ColorRgb8(0, 0, 0));
          if (o == null) {
            if (onWall) wallNull++;
            for (final d in [1, -1]) {
              img.drawLine(canvas, x1: x - 20, y1: y - 20 * d, x2: x + 20, y2: y + 20 * d,
                  color: img.ColorRgb8(255, 0, 255), thickness: 5);
            }
            continue;
          }
          if (!onWall) {
            traced++;
            points += o.length;
          }
          for (var k = 0; k < o.length; k++) {
            final a = o[k], b = o[(k + 1) % o.length];
            img.drawLine(canvas,
                x1: (a.dx * px.width).round(), y1: (a.dy * px.height).round(),
                x2: (b.dx * px.width).round(), y2: (b.dy * px.height).round(),
                color: img.ColorRgb8(0, 255, 0), thickness: 4);
          }
        }
        final ms = sw.elapsedMilliseconds / (holds.length + bare.length);
        print('$name r=$radius outlined $traced/${holds.length} holds, '
            'bare wall null $wallNull/${bare.length}, '
            '${(points / (traced == 0 ? 1 : traced)).toStringAsFixed(1)} points, '
            '${ms.toStringAsFixed(0)} ms/tap');
        // A contact sheet: each tap's surroundings, 6 across.
        final taps = [...holds, ...bare];
        const tile = 220, across = 6;
        final sheet = img.Image(width: tile * across,
            height: tile * ((taps.length + across - 1) ~/ across));
        final half = (radius * px.width * 0.6).round();
        for (final (i, (x0, y0)) in taps.indexed) {
          final x = (x0 * scale).round(), y = (y0 * scale).round();
          final crop = img.copyCrop(canvas, x: x - half, y: y - half,
              width: 2 * half, height: 2 * half);
          img.compositeImage(sheet, img.copyResize(crop, width: tile, height: tile),
              dstX: (i % across) * tile, dstY: (i ~/ across) * tile);
          img.drawString(sheet, '$i', font: img.arial24,
              x: (i % across) * tile + 4, y: (i ~/ across) * tile + 4,
              color: img.ColorRgb8(255, 255, 0));
        }
        File('$out/${name}_$radius.jpg')
            .writeAsBytesSync(img.encodeJpg(sheet));

        // Each tap alone: the clean photo cropped to its outline (with a
        // margin), only that outline drawn, so a leak into a neighbour shows.
        final own = img.Image(width: tile * across,
            height: tile * ((taps.length + across - 1) ~/ across));
        for (final (i, (x0, y0)) in taps.indexed) {
          final x = (x0 * scale).round(), y = (y0 * scale).round();
          final o = traces[i];
          var r = 60.0;
          for (final p in o ?? const <Offset>[]) {
            r = [r, (p.dx * px.width - x).abs(), (p.dy * px.height - y).abs()]
                .reduce((a, b) => a > b ? a : b);
          }
          final h = (r * 1.25).round();
          final crop = img.copyCrop(src, x: x - h, y: y - h,
              width: 2 * h, height: 2 * h).convert(numChannels: 3);
          if (o != null) {
            for (var k = 0; k < o.length; k++) {
              final a = o[k], b = o[(k + 1) % o.length];
              img.drawLine(crop,
                  x1: (a.dx * px.width).round() - x + h,
                  y1: (a.dy * px.height).round() - y + h,
                  x2: (b.dx * px.width).round() - x + h,
                  y2: (b.dy * px.height).round() - y + h,
                  color: img.ColorRgb8(0, 255, 0), thickness: (h / 60).ceil());
            }
          }
          img.fillCircle(crop, x: h, y: h, radius: (h / 30).ceil() + 2,
              color: img.ColorRgb8(0, 0, 0));
          img.compositeImage(own, img.copyResize(crop, width: tile, height: tile),
              dstX: (i % across) * tile, dstY: (i ~/ across) * tile);
          img.drawString(own, '$i', font: img.arial24,
              x: (i % across) * tile + 4, y: (i ~/ across) * tile + 4,
              color: img.ColorRgb8(255, 255, 0));
        }
        File('$out/${name}_${radius}_own.jpg')
            .writeAsBytesSync(img.encodeJpg(own));
      }
    }
  });

  test('score against reference outlines', () {
    Directory(out).createSync(recursive: true);
    final files = Directory('../sample').listSync()
        .whereType<File>().where((f) => f.path.endsWith('_truth.json'));
    for (final file in files) {
      final truth = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
      final name  = (truth['photo'] as String).split('.').first;
      final (src, scale) = loadPhoto('../sample/${truth['photo']}');
      final px    = PhotoPixels(src.width, src.height, src.getBytes(order: img.ChannelOrder.rgba));
      final holds = [
        for (final h in truth['holds'] as List)
          (
            tap:     at(h['tap'] as List, scale),
            outline: [
              for (final p in h['outline'] as List)
                at(p as List, scale),
            ],
          ),
      ];
      for (final radius in [0.15, 0.08]) {
        final counts = <String, int>{};
        var iouSum   = 0.0;
        final verdicts = <String>[];
        final sheetTiles = <img.Image>[];
        for (final (i, hold) in holds.indexed) {
          final (:traced, :iou, :verdict, :x0, :y0, :w, :h) =
              score(px, hold.outline, hold.tap, radius);
          counts[verdict] = (counts[verdict] ?? 0) + 1;
          iouSum += iou;
          verdicts.add('$i:$verdict ${iou.toStringAsFixed(2)}');

          // The tile: the photo around both outlines, the true one white.
          final side = math.max(w, h) + 40;
          final cx = x0 + w ~/ 2, cy = y0 + h ~/ 2;
          final crop = img.copyCrop(src, x: cx - side ~/ 2, y: cy - side ~/ 2,
              width: side, height: side).convert(numChannels: 3);
          final ox = cx - side ~/ 2, oy = cy - side ~/ 2;
          final thick = (side / 110).ceil();
          void draw(List<math.Point<int>> poly, img.Color c) {
            for (var k = 0; k < poly.length; k++) {
              final a = poly[k], b = poly[(k + 1) % poly.length];
              img.drawLine(crop, x1: a.x - ox, y1: a.y - oy, x2: b.x - ox,
                  y2: b.y - oy, color: c, thickness: thick);
            }
          }
          draw(hold.outline, img.ColorRgb8(255, 255, 255));
          draw(traced, img.ColorRgb8(0, 255, 0));
          img.fillCircle(crop, x: hold.tap.x - ox, y: hold.tap.y - oy,
              radius: thick + 2, color: img.ColorRgb8(0, 0, 0));
          final tile = img.copyResize(crop, width: 220, height: 220);
          img.drawString(tile, '$i $verdict ${iou.toStringAsFixed(2)}',
              font: img.arial14, x: 4, y: 4, color: img.ColorRgb8(255, 255, 0));
          sheetTiles.add(tile);
        }
        print('$name r=$radius truth: mean IoU '
            '${(iouSum / holds.length).toStringAsFixed(2)}, '
            '${[for (final k in ['good', 'leaked', 'short', 'off', 'none']) '$k ${counts[k] ?? 0}'].join(', ')}'
            ' of ${holds.length}');
        print('  ${verdicts.join('  ')}');

        // Off-centre: four taps a hold, halfway from its centre tap to its
        // rim, left, right, up and down. People don't tap the middle.
        final offCounts = <String, int>{};
        var offSum = 0.0, offN = 0;
        for (final hold in holds) {
          for (final (dx, dy) in const [(1, 0), (-1, 0), (0, 1), (0, -1)]) {
            var r = 0;
            while (inPoly(hold.outline, hold.tap.x + dx * (r + 1.0),
                hold.tap.y + dy * (r + 1.0))) {
              r++;
            }
            final tap = math.Point(hold.tap.x + dx * r ~/ 2, hold.tap.y + dy * r ~/ 2);
            final (:iou, :verdict, traced: _, x0: _, y0: _, w: _, h: _) =
                score(px, hold.outline, tap, radius);
            offCounts[verdict] = (offCounts[verdict] ?? 0) + 1;
            offSum += iou;
            offN++;
          }
        }
        print('$name r=$radius off-centre: mean IoU '
            '${(offSum / offN).toStringAsFixed(2)}, '
            '${[for (final k in ['good', 'leaked', 'short', 'off', 'none']) '$k ${offCounts[k] ?? 0}'].join(', ')}'
            ' of $offN');
        const across = 6, tile = 220;
        final sheet = img.Image(width: tile * across,
            height: tile * ((sheetTiles.length + across - 1) ~/ across));
        for (final (i, t) in sheetTiles.indexed) {
          img.compositeImage(sheet, t,
              dstX: (i % across) * tile, dstY: (i ~/ across) * tile);
        }
        File('$out/${name}_${radius}_truth.jpg').writeAsBytesSync(img.encodeJpg(sheet));
      }
    }
  });
}
