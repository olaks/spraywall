import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

import 'model_runtime.dart';

// ONNX Runtime in the browser: onnxruntime-web, the global `ort` that
// web/index.html loads (self-hosted by scripts/fetch_ml.sh), called
// directly. It runs the model in a Web Worker (ort.env.wasm.proxy), which
// takes each input's memory over to the worker: a tensor here keeps its own
// floats and hands every run a copy, so the photo's embedding, an input to
// every decode, survives the first one.

ModelRuntime runtime() => _WebRuntime();

@JS('ort.InferenceSession')
extension type _Session._(JSObject _) implements JSObject {
  external static JSPromise<_Session> create(String url);
  external JSPromise<JSObject> run(JSObject feeds);
  external JSArray<JSString> get outputNames;
}

@JS('ort.Tensor')
extension type _Tensor._(JSObject _) implements JSObject {
  external factory _Tensor(String type, JSFloat32Array data, JSArray<JSNumber> dims);
  external JSFloat32Array get data;
  external JSArray<JSNumber> get dims;
}

class _WebRuntime implements ModelRuntime {
  @override
  Future<ModelSession> open(String key) async {
    if (!globalContext.has('ort')) {
      throw StateError('onnxruntime-web is not loaded');
    }
    // Flutter serves an asset under assets/, next to the page.
    return _WebSession(await _Session.create('assets/$key').toDart);
  }

  @override
  Future<ModelTensor> tensor(Float32List data, List<int> shape) async =>
      _WebTensor(data, shape);
}

class _WebSession implements ModelSession {
  final _Session _s;
  _WebSession(this._s);

  @override
  Future<Map<String, ModelTensor>> run(Map<String, ModelTensor> inputs) async {
    final feeds = JSObject();
    for (final MapEntry(:key, :value) in inputs.entries) {
      final t = value as _WebTensor;
      // A copy: the worker takes it.
      feeds.setProperty(key.toJS, _Tensor('float32',
          Float32List.fromList(t._data).toJS,
          [for (final d in t._shape) d.toJS].toJS));
    }
    final out = await _s.run(feeds).toDart;
    return {
      for (final name in _s.outputNames.toDart)
        name.toDart: () {
          final t = out.getProperty<_Tensor>(name);
          return _WebTensor(t.data.toDart,
              [for (final d in t.dims.toDart) d.toDartInt]);
        }(),
    };
  }
}

class _WebTensor implements ModelTensor {
  final Float32List _data;
  final List<int>   _shape;
  _WebTensor(this._data, this._shape);

  @override
  Future<Float32List> floats() async => _data;

  @override
  Future<void> dispose() async {}
}
