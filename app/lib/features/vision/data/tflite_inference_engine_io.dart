import 'dart:typed_data';
import 'package:flutter/services.dart' show rootBundle;
import 'package:tflite_flutter/tflite_flutter.dart';
import '../domain/damage_classifier.dart';
import 'tflite_image_preprocessor.dart';
import 'tflite_inference_engine.dart';

/// Engine inferensi TFLite nyata untuk Android/iOS menggunakan `tflite_flutter`.
///
/// Mendukung tensor input/output `float32`, `int8` (full integer quantization),
/// maupun `uint8`. Seluruh pemuatan aset dan interpreter bersifat lazy-load pada
/// pemanggilan pertama sehingga aman di konstruktor maupun widget test.
class IoTfliteInferenceEngine implements TfliteInferenceEngine {
  final String modelAssetPath;
  final String labelsAssetPath;
  final String metadataAssetPath;

  Interpreter? _interpreter;
  List<String>? _labels;
  TfliteModelMetadata? _metadata;

  TensorType _inputType = TensorType.float32;
  double _inputScale = 1.0;
  int _inputZeroPoint = 0;

  TensorType _outputType = TensorType.float32;
  double _outputScale = 1.0;
  int _outputZeroPoint = 0;

  IoTfliteInferenceEngine({
    required this.modelAssetPath,
    required this.labelsAssetPath,
    required this.metadataAssetPath,
  });

  @override
  Future<TfliteModelMetadata> loadMetadata() async {
    if (_metadata != null) return _metadata!;
    try {
      final raw = await rootBundle.loadString(metadataAssetPath);
      _metadata = TfliteModelMetadata.fromJsonString(raw);
    } catch (_) {
      _metadata = const TfliteModelMetadata();
    }
    return _metadata!;
  }

  @override
  Future<bool> isQuantizedInput() async {
    await _ensureLoaded();
    // Hanya kembalikan true (raw uint8 0..255) jika uint8 tidak memakai skala
    // kuantisasi dari float [-1, 1]; model int8 atau uint8 berskala tetap butuh
    // Float32List ternormalisasi agar dikuantisasi persis menggunakan scale/zeroPoint.
    if (_inputType == TensorType.uint8 &&
        _inputScale == 1.0 &&
        _inputZeroPoint == 0) {
      return true;
    }
    return false;
  }

  @override
  Future<TfliteInferenceOutput> runInference(
    TflitePreprocessedInput input,
  ) async {
    await _ensureLoaded();
    final interpreter = _interpreter!;
    final labels = _labels!;
    final metadata = _metadata!;

    final inputTensor = interpreter.getInputTensor(0);
    final outputTensor = interpreter.getOutputTensor(0);
    final outShape = outputTensor.shape;
    final numClasses = outShape.isNotEmpty ? outShape.last : labels.length;

    final Object inputBuffer = _buildInputBuffer(input, inputTensor.shape);
    final bool isQuantizedOut =
        _outputType == TensorType.int8 || _outputType == TensorType.uint8;
    final Object outputBuffer = isQuantizedOut
        ? [List<int>.filled(numClasses, 0)]
        : [List<double>.filled(numClasses, 0.0)];

    try {
      interpreter.run(inputBuffer, outputBuffer);
    } catch (_) {
      throw const DamageClassifierException(
        code: 'INFERENCE_ERROR',
        message:
            'Gagal menjalankan inferensi model kerusakan bangunan pada perangkat ini.',
      );
    }

    final rawScores = _extractScores(outputBuffer);
    if (rawScores.length != labels.length) {
      throw const DamageClassifierException(
        code: 'MODEL_LABEL_MISMATCH',
        message:
            'Konfigurasi jumlah kelas model AI tidak cocok dengan berkas label yang terpasang.',
      );
    }

    return TfliteInferenceOutput(
      labels: labels,
      scores: rawScores,
      metadata: metadata,
    );
  }

  Future<void> _ensureLoaded() async {
    if (_interpreter != null && _labels != null && _metadata != null) {
      return;
    }

    final metadata = await loadMetadata();
    final labels = await _loadLabels(metadata);

    ByteData modelData;
    try {
      modelData = await rootBundle.load(modelAssetPath);
    } catch (_) {
      throw const DamageClassifierException(
        code: 'MODEL_NOT_INSTALLED',
        message:
            'Model AI on-device (sigap_vision_v1.tflite) belum terpasang pada build aplikasi ini. Latih dan tempatkan berkas model di app/assets/models/ lalu bangun ulang aplikasi.',
      );
    }

    final bytes = modelData.buffer.asUint8List(
      modelData.offsetInBytes,
      modelData.lengthInBytes,
    );
    if (bytes.isEmpty) {
      throw const DamageClassifierException(
        code: 'MODEL_NOT_INSTALLED',
        message:
            'Berkas model AI on-device kosong atau belum valid. Periksa kembali app/assets/models/sigap_vision_v1.tflite.',
      );
    }

    Interpreter? interpreter;
    try {
      final options = InterpreterOptions()..threads = 2;
      interpreter = Interpreter.fromBuffer(bytes, options: options);
      interpreter.allocateTensors();
    } catch (_) {
      interpreter?.close();
      throw const DamageClassifierException(
        code: 'MODEL_LOAD_FAILED',
        message:
            'Model AI on-device tidak dapat dimuat oleh runtime perangkat. Pastikan berkas .tflite valid.',
      );
    }

    final inputTensor = interpreter.getInputTensor(0);
    final outputTensor = interpreter.getOutputTensor(0);

    _interpreter = interpreter;
    _labels = labels;
    _metadata = metadata;

    _inputType = inputTensor.type;
    _inputScale = inputTensor.params.scale == 0
        ? 1.0
        : inputTensor.params.scale;
    _inputZeroPoint = inputTensor.params.zeroPoint;

    _outputType = outputTensor.type;
    _outputScale = outputTensor.params.scale == 0
        ? 1.0
        : outputTensor.params.scale;
    _outputZeroPoint = outputTensor.params.zeroPoint;
  }

  Future<List<String>> _loadLabels(TfliteModelMetadata metadata) async {
    try {
      final raw = await rootBundle.loadString(labelsAssetPath);
      final parsed = raw
          .split(RegExp(r'\r?\n'))
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toList();
      if (parsed.isNotEmpty) return parsed;
    } catch (_) {
      // Gunakan daftar kelas pada metadata bila berkas label tidak terbaca.
    }
    return metadata.classes;
  }

  Object _buildInputBuffer(
    TflitePreprocessedInput input,
    List<int> expectedShape,
  ) {
    final size = input.inputSize;
    final h = expectedShape.length >= 2 ? expectedShape[1] : size;
    final w = expectedShape.length >= 3 ? expectedShape[2] : size;
    final c = expectedShape.length >= 4 ? expectedShape[3] : 3;
    final total = h * w * c;

    if (_inputType == TensorType.int8) {
      final floats = input.floatPixels ?? Float32List(total);
      final quantized = Int8List(total);
      for (int i = 0; i < total && i < floats.length; i++) {
        quantized[i] =
            ((floats[i] / _inputScale) + _inputZeroPoint).round().clamp(-128, 127);
      }
      return quantized.reshape([1, h, w, c]);
    }

    if (_inputType == TensorType.uint8) {
      if (!input.isQuantizedUint8 && input.floatPixels != null) {
        final floats = input.floatPixels!;
        final quantized = Uint8List(total);
        for (int i = 0; i < total && i < floats.length; i++) {
          quantized[i] =
              ((floats[i] / _inputScale) + _inputZeroPoint).round().clamp(0, 255);
        }
        return quantized.reshape([1, h, w, c]);
      }
      final flat = input.uint8Pixels ?? Uint8List(total);
      return flat.reshape([1, h, w, c]);
    }

    final flat = input.floatPixels ?? Float32List(total);
    return flat.reshape([1, h, w, c]);
  }

  List<double> _extractScores(Object outputBuffer) {
    final rows = outputBuffer as List<dynamic>;
    final row = rows.first as List<dynamic>;
    if (_outputType == TensorType.int8 || _outputType == TensorType.uint8) {
      return row
          .map((v) => ((v as num).toDouble() - _outputZeroPoint) * _outputScale)
          .toList();
    }
    return row.map((v) => (v as num).toDouble()).toList();
  }

  @override
  void dispose() {
    _interpreter?.close();
    _interpreter = null;
    _labels = null;
    _inputType = TensorType.float32;
    _inputScale = 1.0;
    _inputZeroPoint = 0;
    _outputType = TensorType.float32;
    _outputScale = 1.0;
    _outputZeroPoint = 0;
  }
}

/// Factory platform IO (Android/iOS/Desktop) untuk [createPlatformTfliteEngine].
TfliteInferenceEngine createTfliteInferenceEngine({
  required String modelAssetPath,
  required String labelsAssetPath,
  required String metadataAssetPath,
}) {
  return IoTfliteInferenceEngine(
    modelAssetPath: modelAssetPath,
    labelsAssetPath: labelsAssetPath,
    metadataAssetPath: metadataAssetPath,
  );
}
