import 'dart:typed_data';

import 'model_runtime_native.dart'
    if (dart.library.js_interop) 'model_runtime_web.dart' as platform;

// What the hold model (hold_model.dart) needs of ONNX Runtime: open a model
// from the app's assets, make float tensors, run, read the floats back. On
// Android and Linux that's the flutter_onnxruntime plugin; on the web it's
// onnxruntime-web, called directly (the plugin's web side breaks under
// --wasm and can mix up tensors made in the same millisecond).

/// A float32 tensor in the runtime.
abstract interface class ModelTensor {
  Future<Float32List> floats();
  Future<void> dispose();
}

/// A loaded model.
abstract interface class ModelSession {
  Future<Map<String, ModelTensor>> run(Map<String, ModelTensor> inputs);
}

/// ONNX Runtime on this platform.
abstract interface class ModelRuntime {
  /// The model in the asset [key] (as listed in pubspec.yaml).
  Future<ModelSession> open(String key);
  Future<ModelTensor> tensor(Float32List data, List<int> shape);
}

ModelRuntime modelRuntime() => platform.runtime();
