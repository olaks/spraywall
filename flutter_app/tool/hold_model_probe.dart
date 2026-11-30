// Runs the hold model through the real runtime on the desktop, against the
// reference outlines in ../sample (see trace_eval_test.dart), and prints its
// IoU and timings:
//
//   flutter run -d linux --release -t tool/hold_model_probe.dart
//
// Needs scripts/fetch_ml.sh first. It closes itself when done. In a
// browser: hold_model_probe_web.dart.

import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';

import 'hold_model_probe_core.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const SizedBox());
  final truth = jsonDecode(File('../sample/spray_sluppen_truth.json').readAsStringSync())
      as Map<String, dynamic>;
  final png = File('../sample/${truth['photo']}').readAsBytesSync();
  exit(await probe(png, truth) ? 0 : 1);
}
