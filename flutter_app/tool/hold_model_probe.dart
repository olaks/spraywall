// Runs the hold model through the real runtime on the desktop, against the
// reference outlines in ../sample (see trace_eval_test.dart), and prints its
// IoU and timings:
//
//   flutter run -d linux --release -t tool/hold_model_probe.dart
//
// Needs scripts/fetch_ml.sh first. It closes itself when done.

// It reports by printing.
// ignore_for_file: avoid_print

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:image/image.dart' as img;
import 'package:spraywall/marks/hold_detection.dart';
import 'package:spraywall/marks/hold_model.dart';
import 'package:spraywall/marks/hold_trace.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const SizedBox());
  var sw = Stopwatch()..start();
  final model = await HoldModel.load();
  print('probe: model ${model == null ? 'MISSING' : 'loaded'} in ${sw.elapsedMilliseconds} ms');
  if (model == null) exit(1);

  final truth = jsonDecode(File('../sample/spray_sluppen_truth.json').readAsStringSync())
      as Map<String, dynamic>;
  var src = img.decodePng(File('../sample/${truth['photo']}').readAsBytesSync())!;
  src = src.convert(numChannels: 4);
  final scale = 2560 / math.max(src.width, src.height);
  src = img.copyResize(src, width: (src.width * scale).round(),
      height: (src.height * scale).round(), interpolation: img.Interpolation.average);
  final px = PhotoPixels(src.width, src.height, src.getBytes(order: img.ChannelOrder.rgba));

  sw = Stopwatch()..start();
  final e = await model.encode(px);
  print('probe: encode ${sw.elapsedMilliseconds} ms (${px.width}×${px.height})');

  Uint8List fill(List<Offset> poly) {
    final m = img.Image(width: px.width, height: px.height, numChannels: 1);
    img.fillPolygon(m, vertices: [for (final p in poly) img.Point(p.dx, p.dy)],
        color: img.ColorUint8.rgb(255, 255, 255));
    return Uint8List.fromList([for (final p in m) p.r > 0 ? 1 : 0]);
  }
  final ious = <String, List<double>>{'centre': [], 'off-centre': []};
  final times = <int>[];
  for (final h in truth['holds'] as List) {
    final outline = [
      for (final p in h['outline'] as List)
        Offset((p as List)[0] * scale, p[1] * scale),
    ];
    final t = fill(outline);
    final tx = (h['tap'] as List)[0] * scale, ty = h['tap'][1] * scale;
    final taps = [Offset(tx, ty)];
    for (final (dx, dy) in const [(1, 0), (-1, 0), (0, 1), (0, -1)]) {
      var r = 0;
      bool inside(int r) {
        final x = (tx + dx * r).round(), y = (ty + dy * r).round();
        return x >= 0 && y >= 0 && x < px.width && y < px.height && t[y * px.width + x] == 1;
      }
      while (inside(r + 1)) {
        r++;
      }
      taps.add(Offset(tx + dx * r / 2, ty + dy * r / 2));
    }
    for (final (k, tap) in taps.indexed) {
      sw = Stopwatch()..start();
      final o = await model.outline(e, Offset(tap.dx / px.width, tap.dy / px.height));
      times.add(sw.elapsedMilliseconds);
      var iou = 0.0;
      if (o != null) {
        final m = fill([for (final p in o) Offset(p.dx * px.width, p.dy * px.height)]);
        var inter = 0, union = 0;
        for (var i = 0; i < t.length; i++) {
          inter += t[i] & m[i];
          union += t[i] | m[i];
        }
        iou = inter / union;
      }
      ious[k == 0 ? 'centre' : 'off-centre']!.add(iou);
    }
  }
  for (final MapEntry(:key, :value) in ious.entries) {
    print('probe: $key mean IoU ${(value.reduce((a, b) => a + b) / value.length).toStringAsFixed(2)}, '
        'good ${value.where((v) => v >= 0.7).length}/${value.length}');
  }
  times.sort();
  print('probe: decode median ${times[times.length ~/ 2]} ms, max ${times.last} ms');

  // Finding every hold by itself, as on a photo just added. A 16 ms timer
  // (a frame) runs meanwhile: how late it fires is how long the main
  // isolate, which draws the app, is held up.
  sw = Stopwatch()..start();
  final late = <int>[];
  var last = sw.elapsedMilliseconds;
  final tick = Timer.periodic(const Duration(milliseconds: 16), (_) {
    final t = sw.elapsedMilliseconds;
    late.add(t - last - 16);
    last = t;
  });
  final found = await detectHolds((at) => model.outline(e, at),
      photo: Size(px.width.toDouble(), px.height.toDouble()));
  tick.cancel();
  final secs = sw.elapsedMilliseconds / 1000;
  late.sort();
  print('probe: while detecting, a 16 ms frame timer fired late by median '
      '${late[late.length ~/ 2]} ms, 95th ${late[late.length * 95 ~/ 100]} ms, '
      'max ${late.last} ms; ${late.where((l) => l >= 50).length} of '
      '${late.length} ticks 50 ms or more late');
  final masks = [
    for (final o in found)
      fill([for (final p in o) Offset(p.dx * px.width, p.dy * px.height)]),
  ];
  var well = 0, roughly = 0;
  for (final h in truth['holds'] as List) {
    final t = fill([
      for (final p in h['outline'] as List)
        Offset((p as List)[0] * scale, p[1] * scale),
    ]);
    var best = 0.0;
    for (final m in masks) {
      var inter = 0, union = 0;
      for (var i = 0; i < t.length; i++) {
        inter += t[i] & m[i];
        union += t[i] | m[i];
      }
      if (union > 0) best = math.max(best, inter / union);
    }
    if (best >= 0.7) well++;
    if (best >= 0.5) roughly++;
  }
  final n = (truth['holds'] as List).length;
  print('probe: detection found ${found.length} holds in ${secs.toStringAsFixed(0)} s; '
      'reference holds found well (IoU>=0.7) $well/$n, roughly (>=0.5) $roughly/$n');
  await e.dispose();
  exit(0);
}
