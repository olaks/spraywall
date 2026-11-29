import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:spraywall/marks/hold_model.dart';
import 'package:spraywall/marks/hold_trace.dart';
import 'package:spraywall/marks/outline.dart';

// The hold model's own parts that run in Dart: scaling a photo for the
// encoder, choosing among the decoder's masks, and turning a mask into an
// outline. The model itself needs the runtime: tool/hold_model_probe.dart.

/// A decoder mask (256 cells a side over the 1024 px frame): positive
/// logits inside an ellipse at ([cx], [cy]) frame px, radii [rx]×[ry].
Float32List ellipseLogits(double cx, double cy, double rx, double ry) {
  final l = Float32List(256 * 256);
  for (var r = 0; r < 256; r++) {
    for (var c = 0; c < 256; c++) {
      final dx = ((c + 0.5) * 4 - cx) / rx, dy = ((r + 0.5) * 4 - cy) / ry;
      l[r * 256 + c] = (1 - math.sqrt(dx * dx + dy * dy)) * 20;
    }
  }
  return l;
}

double area(List<Offset> p) {
  var a = 0.0;
  for (var i = 0; i < p.length; i++) {
    final q = p[(i + 1) % p.length];
    a += p[i].dx * q.dy - q.dx * p[i].dy;
  }
  return a.abs() / 2;
}

void main() {
  test('framePixels scales the long side to 1024 and averages the pixels', () {
    // 2048×1024, left half black, right half white.
    final rgba = Uint8List(2048 * 1024 * 4);
    for (var y = 0; y < 1024; y++) {
      for (var x = 1024; x < 2048; x++) {
        rgba.fillRange((y * 2048 + x) * 4, (y * 2048 + x) * 4 + 4, 255);
      }
    }
    final f = framePixels(PhotoPixels(2048, 1024, rgba));
    expect((f.w, f.h, f.scale), (1024, 512, 0.5));
    expect(f.rgb[(100 * 1024 + 100) * 3], 0);
    expect(f.rgb[(100 * 1024 + 900) * 3], 255);
  });

  group('pickMask', () {
    const w = 2560.0;
    test('takes the most confident mask of a hold\'s size', () {
      expect(pickMask([0.90, 0.97, 0.93], [5000, 6000, 900000], w), 1);
    });
    test('passes over a bolt-sized mask for the hold it\'s in', () {
      expect(pickMask([0.99, 0.95], [150, 5000], w), 1);
    });
    test('passes over a mask bigger than the largest mark', () {
      final big = math.pi * math.pow(0.15 * w, 2) + 1;
      expect(pickMask([0.99, 0.91], [big, 5000], w), 1);
    });
    test('gives none when the mask it would take is unsure: bare wall', () {
      expect(pickMask([0.55, 0.40], [40000, 5000], w), isNull);
    });
  });

  group('maskOutline', () {
    const photo = Size(2560, 1920);
    const scale = 0.4; // 2560 → 1024
    test('outlines the masked hold, in normalised photo coordinates', () {
      // A hold 100×60 frame px at (500, 400): 250×150 photo px at (1250, 1000).
      final o = maskOutline(ellipseLogits(500, 400, 50, 30), const Offset(500, 400),
          1024, 768, scale, photo)!;
      final poly = [for (final p in o) Offset(p.dx * 2560, p.dy * 1920)];
      final truth = math.pi * 125 * 75;
      expect(area(poly), inInclusiveRange(truth * 0.9, truth * 1.1));
      expect(pointInPolygon(const Offset(1250, 1000), poly), isTrue);
      expect(pointInPolygon(const Offset(1250, 1100), poly), isFalse);
      expect(o.length, lessThanOrEqualTo(16));
    });
    test('keeps the piece at the tap when the mask has two', () {
      final a = ellipseLogits(300, 300, 30, 30), b = ellipseLogits(700, 300, 40, 40);
      final l = Float32List.fromList([
        for (var i = 0; i < a.length; i++) math.max(a[i], b[i]),
      ]);
      final o = maskOutline(l, const Offset(300, 300), 1024, 768, scale, photo)!;
      final poly = [for (final p in o) Offset(p.dx * 2560, p.dy * 1920)];
      expect(pointInPolygon(const Offset(750, 750), poly), isTrue);
      expect(pointInPolygon(const Offset(1750, 750), poly), isFalse);
    });
    test('gives none for an empty mask', () {
      expect(maskOutline(Float32List(256 * 256)..fillRange(0, 256 * 256, -5),
          const Offset(10, 10), 1024, 768, scale, photo), isNull);
    });
  });
}
