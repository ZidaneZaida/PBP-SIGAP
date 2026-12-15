import '../domain/damage_classifier.dart';
import 'tflite_image_preprocessor.dart';
import 'tflite_inference_engine.dart';

/// Stub engine TFLite untuk platform non-IO (Flutter Web).
class _StubTfliteInferenceEngine implements TfliteInferenceEngine {
  const _StubTfliteInferenceEngine();

  @override
  Future<TfliteModelMetadata> loadMetadata() async {
    throw const DamageClassifierException(
      code: 'PLATFORM_UNSUPPORTED',
      message:
          'Analisis kerusakan on-device (TFLite) hanya tersedia pada aplikasi Android/iOS.',
    );
  }

  @override
  Future<bool> isQuantizedInput() async {
    throw const DamageClassifierException(
      code: 'PLATFORM_UNSUPPORTED',
      message:
          'Analisis kerusakan on-device (TFLite) hanya tersedia pada aplikasi Android/iOS.',
    );
  }

  @override
  Future<TfliteInferenceOutput> runInference(
    TflitePreprocessedInput input,
  ) async {
    throw const DamageClassifierException(
      code: 'PLATFORM_UNSUPPORTED',
      message:
          'Analisis kerusakan on-device (TFLite) hanya tersedia pada aplikasi Android/iOS.',
    );
  }

  @override
  void dispose() {}
}

/// Factory stub platform Web untuk [createPlatformTfliteEngine].
TfliteInferenceEngine createTfliteInferenceEngine({
  required String modelAssetPath,
  required String labelsAssetPath,
  required String metadataAssetPath,
}) {
  return const _StubTfliteInferenceEngine();
}
