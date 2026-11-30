import 'dart:typed_data';

import 'package:flutter_onnxruntime/flutter_onnxruntime.dart';

import 'model_runtime.dart';

// ONNX Runtime through the flutter_onnxruntime plugin (Android, Linux).

ModelRuntime runtime() => _PluginRuntime();

class _PluginRuntime implements ModelRuntime {
  final _ort = OnnxRuntime();

  @override
  Future<ModelSession> open(String key) async =>
      _PluginSession(await _ort.createSessionFromAsset(key));

  @override
  Future<ModelTensor> tensor(Float32List data, List<int> shape) async =>
      _PluginTensor(await OrtValue.fromList(data, shape));
}

class _PluginSession implements ModelSession {
  final OrtSession _s;
  _PluginSession(this._s);

  @override
  Future<Map<String, ModelTensor>> run(Map<String, ModelTensor> inputs) async {
    final out = await _s.run({
      for (final MapEntry(:key, :value) in inputs.entries)
        key: (value as _PluginTensor)._v,
    });
    return {for (final MapEntry(:key, :value) in out.entries) key: _PluginTensor(value)};
  }
}

class _PluginTensor implements ModelTensor {
  final OrtValue _v;
  _PluginTensor(this._v);

  @override
  Future<Float32List> floats() async {
    final flat = await _v.asFlattenedList();
    return flat is Float32List
        ? flat
        : Float32List.fromList([for (final v in flat) (v as num).toDouble()]);
  }

  @override
  Future<void> dispose() => _v.dispose();
}
