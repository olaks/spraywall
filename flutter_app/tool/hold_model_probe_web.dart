// The hold model probe (hold_model_probe_core.dart) in a browser, through
// onnxruntime-web. Build it and serve it with the reference photo beside it
// (not in the build: the sample photo carries GPS, and stays local):
//
//   flutter build web --wasm --profile -t tool/hold_model_probe_web.dart
//   cp ../sample/spray_sluppen.png ../sample/spray_sluppen_truth.json build/web/
//
// then open it from a server that sends COOP/COEP (or rely on
// coi-serviceworker.js) and read the console. Needs scripts/fetch_ml.sh.

// It reports by printing.
// ignore_for_file: avoid_print

import 'dart:convert';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:web/web.dart' as web;

import 'hold_model_probe_core.dart';

Future<Uint8List> _fetch(String path) async {
  final r = await web.window.fetch(path.toJS).toDart;
  return (await r.arrayBuffer().toDart).toDart.asUint8List();
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const SizedBox());
  print('probe: crossOriginIsolated ${web.window.crossOriginIsolated}, '
      '${web.window.navigator.hardwareConcurrency} cores');
  final truth = jsonDecode(utf8.decode(await _fetch('spray_sluppen_truth.json')))
      as Map<String, dynamic>;
  final png = await _fetch(truth['photo'] as String);
  try {
    final ok = await probe(png, truth);
    print('probe: done${ok ? '' : ' (no model)'}');
  } catch (e, st) {
    print('probe: failed: $e\n$st');
  }
}
