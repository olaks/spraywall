import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Offset, Size;

import 'package:image/image.dart' as img;

import 'mark_geometry.dart';
import 'outline.dart';

// Tracing a hold from a tap, in pure Dart so it runs the same on Android,
// Linux and the web build, and unit-tests on generated images.
//
// A hold is told from the wall by its edge, not its colour: chalk on a hold
// and a grey hold look like the wall, but every hold is ringed by an edge
// (its rim and the shadow under it). A window around the tap is sampled onto
// a grid of at most [_maxGrid] cells a side, in CIE Lab.
//
// The outline is a ring around the tap: one radius for each of [_rays]
// directions, found by dynamic programming as the ring along the strongest
// edges (the colour step across it, along the ray), whose radius changes
// only so fast from one direction to the next. A ring can't leak into a
// neighbour through a gap in the rim the way a flood fill does, and it adds
// up the rim's edge all the way round, so a hold whose rim is faint in
// places still traces. A ring that runs further out crosses more of the
// neighbours' edges, so the radius costs a little; and bare wall just
// outside the ring is a hold's edge too, the commonest one. A ring no wider
// than a bolt is the bolt or a speck: the ring is looked for again from past
// it. No outline (a circle instead) when the ring's edge is faint (a tap on
// bare wall, a pale hold whose rim barely shows), or the ring runs into the
// window's side.
//
// The window follows the zoom ([traceRadius]): zoomed in on a small hold, the
// grid is a pixel a cell and the outline follows its real edge.

/// A photo's pixels: RGBA, row by row.
class PhotoPixels {
  final int       width;
  final int       height;
  final Uint8List rgba;
  const PhotoPixels(this.width, this.height, this.rgba);
}

/// [jpeg] decoded in pure Dart. Slower than the engine's decoder, but it
/// needs no real time, so widget tests use it.
PhotoPixels decodePixels(Uint8List jpeg) {
  final image = img.decodeJpg(jpeg)!.convert(numChannels: 4);
  return PhotoPixels(image.width, image.height,
      image.getBytes(order: img.ChannelOrder.rgba));
}

/// How far from the tap the tracer looks, in screen pixels: about a
/// thumb's reach around it.
const kTraceScreenPx = 200.0;

/// The tracer's search radius as a fraction of photo width, at [zoom]
/// (screen px per photo px) on a photo [photoWidth] px wide: [kTraceScreenPx]
/// on screen, but never wider than the largest mark.
double traceRadius(double zoom, double photoWidth) =>
    math.min(kTraceScreenPx / zoom / photoWidth, kMaxMarkR);

/// Cells along the grid's side, at most.
const _maxGrid = 200;

/// The span an edge's strength is measured across, in photo px: about how
/// far a hold's rim blurs into the wall at the stored photo size.
const _edgePx = 4;

/// The smallest hold, in photo px across: a foot chip.
const _minHoldPx = 8.0;

/// The radius of a bolt's hole and washer, in photo px.
const _boltPx = 8.0;

/// The weakest gradient a smooth cell has, in Lab units a cell.
const _minEdge = 3.0;

/// Colour distance (Lab) within which a cell is bare wall, and within which
/// a smooth cell is taken to be wall when reading the wall's colour here.
const _wallLike = 7.0;
const _wallNear = 8.0;

/// Directions the ring has a radius in.
const _rays = 96;

/// How fast the ring's radius may change from one direction to the next,
/// against the arc between them.
const _slope = 1.5;

/// The innermost radius, in grid cells: past the specks a cell or two
/// across, a bolt's hole at fit zoom.
const _innerCells = 2.5;

/// What bare wall just outside the ring adds to its edge, in Lab units.
const _wallEdge = 10.0;

/// What running out to the window's side costs a ring, in the window's
/// mean edge.
const _radiusCost = 2.0;

/// The weakest colour step across the ring, on average, that rings a hold.
const _minRing = 9.0;

/// The outline of the hold at [tap] (normalised), looking [radius] (a
/// fraction of the photo's width) around it; null when there's no hold to
/// trace there.
Outline? traceHold(PhotoPixels px, Offset tap, double radius) {
  final w = px.width, h = px.height;
  final tx = (tap.dx * w).clamp(0.0, w - 1.0);
  final ty = (tap.dy * h).clamp(0.0, h - 1.0);
  final rPx = math.max(radius * w, 4.0);

  final x0 = math.max(0, (tx - rPx).floor());
  final y0 = math.max(0, (ty - rPx).floor());
  final x1 = math.min(w, (tx + rPx).ceil() + 1);
  final y1 = math.min(h, (ty + rPx).ceil() + 1);
  final step = math.max(1, ((math.max(x1 - x0, y1 - y0)) / _maxGrid).ceil());
  final gw = ((x1 - x0) / step).ceil();
  final gh = ((y1 - y0) / step).ceil();
  if (gw < 3 || gh < 3) return null;
  final n = gw * gh;

  // Each cell's mean colour, in Lab.
  final lab = Float64List(n * 3);
  for (var gy = 0; gy < gh; gy++) {
    for (var gx = 0; gx < gw; gx++) {
      var r = 0, g = 0, b = 0, k = 0;
      final sx = x0 + gx * step, sy = y0 + gy * step;
      for (var y = sy; y < math.min(sy + step, y1); y++) {
        var i = (y * w + sx) * 4;
        for (var x = sx; x < math.min(sx + step, x1); x++, i += 4) {
          r += px.rgba[i];
          g += px.rgba[i + 1];
          b += px.rgba[i + 2];
          k++;
        }
      }
      _toLab(r / k, g / k, b / k, lab, (gy * gw + gx) * 3);
    }
  }

  // Each cell's edge strength (the Sobel gradient's length in Lab, taken
  // across [_edgePx] photo px whatever the grid's step), to find smooth
  // cells by.
  final grad = Float64List(n);
  final d = math.max(1, (_edgePx / step).round());
  double at(int x, int y, int k) =>
      lab[(y.clamp(0, gh - 1) * gw + x.clamp(0, gw - 1)) * 3 + k];
  for (var y = 0; y < gh; y++) {
    for (var x = 0; x < gw; x++) {
      var m = 0.0;
      for (var k = 0; k < 3; k++) {
        final dx = at(x + d, y - d, k) + 2 * at(x + d, y, k) + at(x + d, y + d, k)
                 - at(x - d, y - d, k) - 2 * at(x - d, y, k) - at(x - d, y + d, k);
        final dy = at(x - d, y + d, k) + 2 * at(x, y + d, k) + at(x + d, y + d, k)
                 - at(x - d, y - d, k) - 2 * at(x, y - d, k) - at(x + d, y - d, k);
        m += dx * dx + dy * dy;
      }
      grad[y * gw + x] = math.sqrt(m) / 8;
    }
  }

  // Bare wall: cells near the wall's colour, which the whole photo gives
  // and the window's own smooth cells near it adjust for the light here.
  final wall0  = _wallColour(px);
  final smooth = [
    for (var c = 0; c < n; c++)
      if (grad[c] < _minEdge && _dist(lab, c, wall0) < _wallNear) c,
  ];
  final wall = smooth.length < 16
      ? wall0
      : [
          for (var k = 0; k < 3; k++)
            _median([for (final c in smooth) lab[c * 3 + k]]),
        ];
  final isWall = Uint8List(n);
  for (var c = 0; c < n; c++) {
    if (_dist(lab, c, wall) < _wallLike) isWall[c] = 1;
  }

  return _ring(lab, isWall, gw, gh, step, x0, y0, tx, ty, rPx,
      Size(w.toDouble(), h.toDouble()));
}

/// The ring around (tx, ty) (photo px) in the grid [lab] of [gw]×[gh] cells,
/// [step] px a cell from (x0, y0), out to [rPx]; from [pastBolt] out, when
/// a first ring was a bolt's.
Outline? _ring(Float64List lab, Uint8List isWall, int gw, int gh, int step,
    int x0, int y0, double tx, double ty, double rPx, Size photo,
    {double? pastBolt}) {
  // Radii a cell apart.
  final dr   = step.toDouble();
  final rMin = pastBolt ?? math.max(_minHoldPx / 2, _innerCells * dr);
  final nR   = ((rPx - rMin) / dr).floor();
  if (nR < 3) return null;
  int cellAt(double x, double y) {
    final gx = ((x - x0) / step).floor().clamp(0, gw - 1);
    final gy = ((y - y0) / step).floor().clamp(0, gh - 1);
    return gy * gw + gx;
  }
  final cosA = [for (var a = 0; a < _rays; a++) math.cos(2 * math.pi * a / _rays)];
  final sinA = [for (var a = 0; a < _rays; a++) math.sin(2 * math.pi * a / _rays)];

  // The colour step across each (direction, radius): the Lab distance
  // between a point just inside and just outside along the ray.
  final half = math.max(dr, _edgePx / 2);
  final across = Float64List(_rays * nR);
  final gain  = Float64List(_rays * nR);
  var mean = 0.0;
  for (var a = 0; a < _rays; a++) {
    for (var m = 0; m < nR; m++) {
      final r  = rMin + m * dr;
      final ci = cellAt(tx + cosA[a] * (r - half), ty + sinA[a] * (r - half));
      final co = cellAt(tx + cosA[a] * (r + half), ty + sinA[a] * (r + half));
      var d2 = 0.0;
      for (var k = 0; k < 3; k++) {
        final v = lab[ci * 3 + k] - lab[co * 3 + k];
        d2 += v * v;
      }
      across[a * nR + m] = math.sqrt(d2);
      gain[a * nR + m]  = across[a * nR + m] + _wallEdge * isWall[co];
      mean += gain[a * nR + m];
    }
  }
  mean /= gain.length;
  for (var i = 0; i < gain.length; i++) {
    gain[i] -= _radiusCost * mean * (i % nR) / nR;
  }

  // The best ring, by dynamic programming round 1.5 turns, keeping the
  // middle turn so the ring's two ends meet.
  final turns = _rays + _rays ~/ 2;
  final score = Float64List(turns * nR);
  final from  = Int32List(turns * nR);
  for (var m = 0; m < nR; m++) {
    score[m] = gain[m];
  }
  final arc = 2 * math.pi / _rays;
  for (var t = 1; t < turns; t++) {
    final a = t % _rays;
    for (var m = 0; m < nR; m++) {
      final jump = math.max(1, (_slope * (rMin + m * dr) * arc / dr).ceil());
      var best = double.negativeInfinity, arg = m;
      for (var p = math.max(0, m - jump); p <= math.min(nR - 1, m + jump); p++) {
        final v = score[(t - 1) * nR + p];
        if (v > best) (best, arg) = (v, p);
      }
      score[t * nR + m] = best + gain[a * nR + m];
      from[t * nR + m]  = arg;
    }
  }
  final path = Int32List(turns);
  for (var m = 1; m < nR; m++) {
    if (score[(turns - 1) * nR + m] > score[(turns - 1) * nR + path[turns - 1]]) {
      path[turns - 1] = m;
    }
  }
  for (var t = turns - 1; t > 0; t--) {
    path[t - 1] = from[t * nR + path[t]];
  }
  final first = _rays ~/ 4;

  var widest = 0, atSide = 0;
  var sum    = 0.0;
  for (var t = first; t < first + _rays; t++) {
    final m = path[t];
    widest = math.max(widest, m);
    if (m >= nR - 2) atSide++;
    sum += across[(t % _rays) * nR + m];
  }
  if (rMin + widest * dr <= _boltPx) {
    return pastBolt != null
        ? null
        : _ring(lab, isWall, gw, gh, step, x0, y0, tx, ty, rPx, photo,
            pastBolt: _boltPx + dr);
  }
  if (atSide > _rays ~/ 8 || sum / _rays < _minRing) return null;

  // Each point half an edge's span out: the step is read across the rim,
  // and the outline goes round it.
  final pts = [
    for (var t = first; t < first + _rays; t++)
      Offset(tx + cosA[t % _rays] * (rMin + path[t] * dr + half),
             ty + sinA[t % _rays] * (rMin + path[t] * dr + half)),
  ];
  return simplifyOutline(pts, photo, minCut: 0.6 * step, minArea: step * step.toDouble());
}

// ── Colour ─────────────────────────────────────────────────────────────────

/// Distance in Lab between cell [c] of [lab] and [ref].
double _dist(Float64List lab, int c, List<double> ref) {
  final dl = lab[c * 3] - ref[0], da = lab[c * 3 + 1] - ref[1],
        db = lab[c * 3 + 2] - ref[2];
  return math.sqrt(dl * dl + da * da + db * db);
}

double _median(List<double> v) {
  v.sort();
  return v[v.length ~/ 2];
}

final _wallColours = Expando<List<double>>();

/// The wall's colour in [px], in Lab: the commonest colour among patches
/// about 1/200 of the photo across. Worked out once a photo.
List<double> _wallColour(PhotoPixels px) =>
    _wallColours[px] ??= _commonestColour(px);

List<double> _commonestColour(PhotoPixels px) {
  final step   = math.max(1, math.max(px.width, px.height) ~/ 200);
  final counts = <int, int>{};
  final sums   = <int, List<double>>{};
  final lab    = Float64List(3);
  for (var y = 0; y + step <= px.height; y += step) {
    for (var x = 0; x + step <= px.width; x += step) {
      var r = 0, g = 0, b = 0;
      for (var yy = y; yy < y + step; yy++) {
        var i = (yy * px.width + x) * 4;
        for (var xx = x; xx < x + step; xx++, i += 4) {
          r += px.rgba[i];
          g += px.rgba[i + 1];
          b += px.rgba[i + 2];
        }
      }
      final k = step * step;
      _toLab(r / k, g / k, b / k, lab, 0);
      // Bins 4 Lab units a side.
      final bin = ((lab[0] ~/ 4) * 64 + (lab[1] ~/ 4 + 32)) * 64 + lab[2] ~/ 4 + 32;
      counts[bin] = (counts[bin] ?? 0) + 1;
      final sum = sums.putIfAbsent(bin, () => [0, 0, 0]);
      for (var j = 0; j < 3; j++) {
        sum[j] += lab[j];
      }
    }
  }
  final top = counts.entries.reduce((a, b) => a.value >= b.value ? a : b);
  return [for (final s in sums[top.key]!) s / top.value];
}

void _toLab(double r, double g, double b, Float64List out, int i) {
  double lin(double c) {
    c /= 255;
    return c <= 0.04045 ? c / 12.92 : math.pow((c + 0.055) / 1.055, 2.4).toDouble();
  }
  final rl = lin(r), gl = lin(g), bl = lin(b);
  // sRGB to XYZ (D65), each over the white point.
  final x = (0.4124 * rl + 0.3576 * gl + 0.1805 * bl) / 0.95047;
  final y =  0.2126 * rl + 0.7152 * gl + 0.0722 * bl;
  final z = (0.0193 * rl + 0.1192 * gl + 0.9505 * bl) / 1.08883;
  double f(double t) =>
      t > 0.008856 ? math.pow(t, 1 / 3).toDouble() : 7.787 * t + 16 / 116;
  final fx = f(x), fy = f(y), fz = f(z);
  out[i]     = 116 * fy - 16;
  out[i + 1] = 500 * (fx - fy);
  out[i + 2] = 200 * (fy - fz);
}
