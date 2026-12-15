import 'dart:convert';
import 'tflite_image_preprocessor.dart';
import 'tflite_inference_engine_stub.dart'
    if (dart.library.io) 'tflite_inference_engine_io.dart' as platform_engine;

/// Metadata konfigurasi model TFLite yang dibaca dari `sigap_vision_metadata.json`.
class TfliteModelMetadata {
  final String modelVersion;
  final String architecture;
  final int inputSize;
  final TfliteInputNormalization normalization;
  final double confidenceThreshold;
  final double damageAlertThreshold;
  final double marginThreshold;
  final double notBuildingThreshold;
  final List<String> classes;

  const TfliteModelMetadata({
    this.modelVersion = '1.0.0',
    this.architecture = 'MobileNetV3Small',
    this.inputSize = 224,
    this.normalization = TfliteInputNormalization.minus1To1,
    this.confidenceThreshold = 0.60,
    this.damageAlertThreshold = 0.45,
    this.marginThreshold = 0.12,
    this.notBuildingThreshold = 0.45,
    this.classes = const [
      'minor',
      'shear_crack',
      'rebar_spalling',
      'not_building',
    ],
  });

  /// Mengurai JSON metadata dengan fallback nilai default aman per field.
  factory TfliteModelMetadata.fromJsonString(String rawJson) {
    final decoded = jsonDecode(rawJson);
    if (decoded is! Map<String, dynamic>) {
      return const TfliteModelMetadata();
    }
    final rawClasses = decoded['classes'];
    final parsedClasses = rawClasses is List
        ? rawClasses.map((e) => e.toString().trim()).where((e) => e.isNotEmpty).toList()
        : const <String>[];

    return TfliteModelMetadata(
      modelVersion:
          (decoded['model_version'] as String?)?.trim().isNotEmpty == true
              ? (decoded['model_version'] as String).trim()
              : '1.0.0',
      architecture:
          (decoded['architecture'] as String?)?.trim().isNotEmpty == true
              ? (decoded['architecture'] as String).trim()
              : 'MobileNetV3Small',
      inputSize: ((decoded['input_size'] as num?)?.toInt() ?? 224).clamp(64, 512),
      normalization: TfliteInputNormalization.fromString(
        decoded['normalization'] as String?,
      ),
      confidenceThreshold:
          ((decoded['confidence_threshold'] as num?)?.toDouble() ?? 0.60)
              .clamp(0.1, 0.99),
      damageAlertThreshold:
          ((decoded['damage_alert_threshold'] as num?)?.toDouble() ?? 0.45)
              .clamp(0.1, 0.99),
      marginThreshold:
          ((decoded['margin_threshold'] as num?)?.toDouble() ?? 0.12)
              .clamp(0.0, 0.9),
      notBuildingThreshold:
          ((decoded['not_building_threshold'] as num?)?.toDouble() ?? 0.45)
              .clamp(0.1, 0.99),
      classes: parsedClasses.isNotEmpty
          ? parsedClasses
          : const ['minor', 'shear_crack', 'rebar_spalling', 'not_building'],
    );
  }
}

/// Hasil mentah inferensi tensor keluaran TFLite sebelum dipetakan ke domain UI.
class TfliteInferenceOutput {
  final List<String> labels;
  final List<double> scores;
  final TfliteModelMetadata metadata;

  const TfliteInferenceOutput({
    required this.labels,
    required this.scores,
    required this.metadata,
  });
}

/// Kontrak engine inferensi TFLite agar dapat disuntikkan dengan implementasi
/// palsu pada unit test tanpa bergantung pada pustaka native.
abstract class TfliteInferenceEngine {
  /// Memuat metadata model (ukuran input, mode normalisasi, dan threshold).
  Future<TfliteModelMetadata> loadMetadata();

  /// Menandakan apakah tensor input model bertipe `uint8` terkuantisasi.
  Future<bool> isQuantizedInput();

  /// Menjalankan inferensi pada [input] dan mengembalikan daftar label & skor.
  Future<TfliteInferenceOutput> runInference(TflitePreprocessedInput input);

  /// Melepaskan sumber daya interpreter native bila sudah dimuat.
  void dispose();
}

/// Membuat instance engine TFLite sesuai platform runtime (IO vs Web stub).
TfliteInferenceEngine createPlatformTfliteEngine({
  required String modelAssetPath,
  required String labelsAssetPath,
  required String metadataAssetPath,
}) {
  return platform_engine.createTfliteInferenceEngine(
    modelAssetPath: modelAssetPath,
    labelsAssetPath: labelsAssetPath,
    metadataAssetPath: metadataAssetPath,
  );
}
