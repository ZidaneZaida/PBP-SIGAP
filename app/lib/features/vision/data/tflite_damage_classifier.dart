import 'dart:io';
import 'dart:math' as math;
import '../domain/damage_classifier.dart';
import '../domain/models/damage_models.dart';
import 'tflite_image_preprocessor.dart';
import 'tflite_inference_engine.dart';

/// Implementasi classifier kerusakan bangunan on-device berbasis TensorFlow Lite.
///
/// Seluruh inferensi berjalan 100% offline di perangkat menggunakan bundel aset:
/// - `assets/models/sigap_vision_v1.tflite`
/// - `assets/models/sigap_vision_labels.txt`
/// - `assets/models/sigap_vision_metadata.json`
///
/// Mendukung skema 4 kelas pola visual (`minor`, `shear_crack`, `rebar_spalling`,
/// `not_building`) serta fallback 3 kelas (`minor`, `damaged`, `not_building`).
///
/// Prinsip kejujuran & keselamatan pascagempa:
/// - Tidak pernah mengembalikan bounding box fiktif (`detectedRegions` kosong).
/// - Menolak foto non-bangunan (`not_building`) dengan pesan perbaikan yang jelas.
/// - Menerapkan ambang waspada lebih rendah (`damageAlertThreshold`) untuk
///   kelas kerusakan serius agar `rebar_spalling` / `shear_crack` tidak lolos
///   sebagai `minor` saat skor berada di zona perbatasan.
class TfliteDamageClassifier implements DamageClassifier {
  static const String defaultModelAssetPath =
      'assets/models/sigap_vision_v1.tflite';
  static const String defaultLabelsAssetPath =
      'assets/models/sigap_vision_labels.txt';
  static const String defaultMetadataAssetPath =
      'assets/models/sigap_vision_metadata.json';

  /// Instance bersama dengan lazy-load agar ringan dan aman di `initState`.
  static final TfliteDamageClassifier shared = TfliteDamageClassifier();

  final TfliteInferenceEngine _engine;
  final TfliteImagePreprocessor _preprocessor;

  TfliteDamageClassifier({
    TfliteInferenceEngine? engine,
    TfliteImagePreprocessor? preprocessor,
  })  : _engine = engine ??
            createPlatformTfliteEngine(
              modelAssetPath: defaultModelAssetPath,
              labelsAssetPath: defaultLabelsAssetPath,
              metadataAssetPath: defaultMetadataAssetPath,
            ),
        _preprocessor = preprocessor ?? const TfliteImagePreprocessor();

  @override
  String get name => 'SIGAP-Vision TFLite On-Device';

  @override
  bool get isSimulation => false;

  @override
  bool get requiresInternet => false;

  @override
  Future<DamageClassificationResult> classify({
    required File imageFile,
    required ImageQualityReport qualityReport,
    void Function(DamageAnalysisStep step)? onStepChanged,
    bool Function()? isCancelled,
  }) async {
    void checkCancelled() {
      if (isCancelled?.call() == true) {
        throw const DamageClassifierException(
          code: 'CANCELLED',
          message: 'Proses analisis dibatalkan oleh pengguna.',
          isCancelled: true,
        );
      }
    }

    checkCancelled();
    onStepChanged?.call(DamageAnalysisStep.photoSelected);

    checkCancelled();
    onStepChanged?.call(DamageAnalysisStep.checkingImage);

    if (!await imageFile.exists()) {
      throw const DamageClassifierException(
        code: 'IMAGE_MISSING',
        message:
            'Berkas foto tidak ditemukan saat analisis dimulai. Silakan pilih atau ambil foto ulang.',
      );
    }

    if (!qualityReport.isValid) {
      throw const DamageClassifierException(
        code: 'INVALID_IMAGE',
        message:
            'Foto tidak memenuhi syarat teknis untuk dianalisis. Silakan ganti dengan foto yang lebih jelas.',
      );
    }

    checkCancelled();
    onStepChanged?.call(DamageAnalysisStep.preparingImage);

    final metadata = await _engine.loadMetadata();
    final quantizedInput = await _engine.isQuantizedInput();
    checkCancelled();

    final TflitePreprocessedInput preprocessed;
    try {
      preprocessed = await _preprocessor.preprocessFile(
        imageFile,
        inputSize: metadata.inputSize,
        normalization: metadata.normalization,
        quantizedUint8: quantizedInput,
      );
    } on DamageClassifierException {
      rethrow;
    } catch (_) {
      throw const DamageClassifierException(
        code: 'IMAGE_PREPROCESS_FAILED',
        message:
            'Gambar tidak dapat diproses sebelum analisis. Silakan pilih atau ambil foto ulang.',
      );
    }

    checkCancelled();
    onStepChanged?.call(DamageAnalysisStep.analyzingDamage);

    final output = await _engine.runInference(preprocessed);

    checkCancelled();
    onStepChanged?.call(DamageAnalysisStep.preparingResult);

    if (output.scores.isEmpty || output.labels.isEmpty) {
      throw const DamageClassifierException(
        code: 'INFERENCE_EMPTY',
        message: 'Model tidak menghasilkan skor prediksi yang valid.',
      );
    }

    final probs = _normalizeToProbabilities(output.scores);
    final entries = <_ClassScore>[];
    for (int i = 0; i < output.labels.length && i < probs.length; i++) {
      entries.add(
        _ClassScore(
          label: output.labels[i].trim().toLowerCase(),
          score: probs[i],
        ),
      );
    }
    entries.sort((a, b) => b.score.compareTo(a.score));

    final top = entries.first;
    final notBuildingScore = _scoreForNonBuilding(entries);

    if (_isNonBuildingLabel(top.label) ||
        notBuildingScore >= output.metadata.notBuildingThreshold) {
      throw const DamageClassifierException(
        code: 'NOT_A_BUILDING',
        message:
            'Foto tidak terdeteksi sebagai bagian bangunan. Arahkan kamera ke dinding, kolom, balok, atau retakan bangunan dari jarak 1–2 meter lalu coba lagi.',
      );
    }

    final buildingEntries =
        entries.where((e) => !_isNonBuildingLabel(e.label)).toList();
    if (buildingEntries.isEmpty) {
      throw const DamageClassifierException(
        code: 'INFERENCE_EMPTY',
        message: 'Tidak ada kelas bangunan yang tersedia pada model.',
      );
    }

    final bestBuilding = buildingEntries.first;
    final secondScore =
        buildingEntries.length > 1 ? buildingEntries[1].score : 0.0;
    final margin = bestBuilding.score - secondScore;

    // Ambang waspada lebih rendah untuk kelas kerusakan serius: jika kelas
    // shear_crack / rebar_spalling / damaged melewati damageAlertThreshold,
    // jangan sampai foto terklasifikasi sebagai "minor" atau tertolak diam-diam.
    final alertDamageEntries = buildingEntries
        .where((e) => _isDamageAlertLabel(e.label))
        .toList();
    final bestAlertDamage =
        alertDamageEntries.isNotEmpty ? alertDamageEntries.first : null;

    if (bestAlertDamage != null &&
        bestAlertDamage.score >= output.metadata.damageAlertThreshold) {
      final triggeredByAlertOverride = bestBuilding.label != bestAlertDamage.label ||
          bestAlertDamage.score < output.metadata.confidenceThreshold ||
          margin < output.metadata.marginThreshold;

      final category = DamageCategory.fromName(bestAlertDamage.label);
      return _buildClassificationResult(
        category: category,
        rawLabel: bestAlertDamage.label,
        confidenceScore: bestAlertDamage.score.clamp(0.0, 1.0),
        modelVersion: output.metadata.modelVersion,
        isAlertThresholdWarning: triggeredByAlertOverride,
      );
    }

    if (bestBuilding.score < output.metadata.confidenceThreshold ||
        margin < output.metadata.marginThreshold) {
      final percent =
          (bestBuilding.score * 100).clamp(0, 100).toStringAsFixed(0);
      throw DamageClassifierException(
        code: 'LOW_CONFIDENCE',
        message:
            'Tingkat keyakinan model terlalu rendah ($percent%) untuk menentukan pola kerusakan secara andal. Ambil foto ulang dengan pencahayaan cukup dan fokus lebih jelas pada area dinding atau kolom.',
      );
    }

    final category = DamageCategory.fromName(bestBuilding.label);
    return _buildClassificationResult(
      category: category,
      rawLabel: bestBuilding.label,
      confidenceScore: bestBuilding.score.clamp(0.0, 1.0),
      modelVersion: output.metadata.modelVersion,
      isAlertThresholdWarning: false,
    );
  }

  /// Melepaskan resource interpreter TFLite saat tidak lagi dibutuhkan.
  void dispose() => _engine.dispose();

  static bool _isNonBuildingLabel(String label) {
    return label == 'not_building' ||
        label == 'non_building' ||
        label == 'other' ||
        label == 'background';
  }

  static bool _isDamageAlertLabel(String label) {
    return label == 'shear_crack' ||
        label == 'rebar_spalling' ||
        label == 'damaged' ||
        label == 'moderate' ||
        label == 'critical' ||
        label == 'severe' ||
        label == 'crack_structural_wall' ||
        label == 'severe_column_failure';
  }

  static double _scoreForNonBuilding(List<_ClassScore> entries) {
    double maxScore = 0.0;
    for (final entry in entries) {
      if (_isNonBuildingLabel(entry.label) && entry.score > maxScore) {
        maxScore = entry.score;
      }
    }
    return maxScore;
  }

  static List<double> _normalizeToProbabilities(List<double> raw) {
    if (raw.isEmpty) return const [];
    final hasNegative = raw.any((v) => v < 0.0 || !v.isFinite);
    final sum = raw.fold<double>(0.0, (acc, v) => acc + (v.isFinite ? v : 0.0));
    final alreadyProbabilities = !hasNegative && (sum - 1.0).abs() <= 0.05;
    if (alreadyProbabilities && sum > 0.0) {
      return raw.map((v) => v / sum).toList();
    }

    final maxVal = raw.where((v) => v.isFinite).fold<double>(
          double.negativeInfinity,
          (a, b) => a > b ? a : b,
        );
    final safeMax = maxVal.isFinite ? maxVal : 0.0;
    final exps = raw
        .map((v) => v.isFinite ? math.exp((v - safeMax).clamp(-50.0, 50.0)) : 0.0)
        .toList();
    final expSum = exps.fold<double>(0.0, (a, b) => a + b);
    if (expSum <= 0.0) {
      final uniform = 1.0 / raw.length;
      return List<double>.filled(raw.length, uniform);
    }
    return exps.map((e) => e / expSum).toList();
  }

  DamageClassificationResult _buildClassificationResult({
    required DamageCategory category,
    required String rawLabel,
    required double confidenceScore,
    required String modelVersion,
    required bool isAlertThresholdWarning,
  }) {
    final classifierLabel = 'SIGAP-Vision On-Device (v$modelVersion)';
    final cautionNote = isAlertThresholdWarning
        ? ' Catatan: pola ini terdeteksi pada ambang waspada awal sehingga tetap dianjurkan pemeriksaan lanjutan.'
        : '';

    switch (category) {
      case DamageCategory.ringan:
        return DamageClassificationResult(
          category: DamageCategory.ringan,
          confidenceScore: confidenceScore,
          summary:
              'Tidak terlihat tanda kerusakan serius (retak geser diagonal maupun beton terkelupas dengan tulangan terlihat) pada foto ini. Hasil ini merupakan triase visual awal dan bukan jaminan bangunan aman.',
          recommendations: const [
            'Tetap waspada terhadap kemungkinan gempa susulan di wilayah Kota Padang.',
            'Periksa bagian dinding, plafon, serta sambungan pipa dan instalasi listrik di sekitar area yang difoto.',
            'Dokumentasikan kondisi bangunan secara berkala apabila muncul retakan baru atau retakan melebar.',
            'Jika ragu terhadap kondisi kolom atau balok utama, konsultasikan dengan tenaga teknis atau BPBD setempat.',
          ],
          urgentWarning: null,
          isSimulation: false,
          classifierName: classifierLabel,
          analyzedAt: DateTime.now(),
          detectedRegions: const [],
        );

      case DamageCategory.sedang:
        final patternLabel = rawLabel == 'damaged'
            ? 'kerusakan bangunan yang memerlukan kewaspadaan'
            : 'pola retak geser diagonal / X pada dinding bata atau elemen struktur';
        return DamageClassificationResult(
          category: DamageCategory.sedang,
          confidenceScore: confidenceScore,
          summary:
              'Analisis on-device mendeteksi indikasi $patternLabel.$cautionNote Hasil ini merupakan triase visual awal dan bukan pengganti penilaian insinyur struktur.',
          recommendations: const [
            'Batasi akses dan jauhi ruangan atau sisi bangunan yang memperlihatkan retakan diagonal/lebar, terutama bila gempa susulan masih mungkin terjadi.',
            'Matikan aliran listrik utama dan tutup katup gas apabila ditemukan instalasi yang terganggu.',
            'Jangan memperbaiki atau membongkar bagian struktur sebelum diperiksa petugas teknis berwenang.',
            'Laporkan kondisi bangunan kepada RT/RW, BPBD Kota Padang, atau layanan darurat 112 untuk pemeriksaan lanjutan.',
          ],
          urgentWarning:
              'Peringatan Keselamatan: Indikasi retak geser dapat membahayakan saat terjadi gempa susulan. Jauhi area dinding yang retak dan segera hubungi petugas berwenang (BPBD Kota Padang / 112).',
          isSimulation: false,
          classifierName: classifierLabel,
          analyzedAt: DateTime.now(),
          detectedRegions: const [],
        );

      case DamageCategory.berat:
        return DamageClassificationResult(
          category: DamageCategory.berat,
          confidenceScore: confidenceScore,
          summary:
              'Analisis on-device mendeteksi indikasi beton terkelupas dengan tulangan besi terlihat (rebar spalling) atau kerusakan struktural berat.$cautionNote Segera lakukan evaluasi keselamatan oleh petugas berwenang.',
          recommendations: const [
            'SEGERA keluar dan jauhi bangunan menuju area terbuka atau titik kumpul evakuasi terdekat yang aman.',
            'Dilarang memasuki kembali bangunan untuk mengambil barang sebelum dinyatakan aman oleh tim teknis berwenang.',
            'Pastikan seluruh anggota keluarga dan warga sekitar menjauh dari radius jatuhan material bangunan.',
            'Segera hubungi Layanan Darurat 112, PUSDALOPS BPBD Kota Padang ((0751) 778775), atau Basarnas jika ada bahaya langsung.',
          ],
          urgentWarning:
              'BAHAYA POTENSIAL: Indikasi kerusakan struktural berat (rebar spalling)! Segera jauhi bangunan yang berisiko runtuh saat gempa susulan dan hubungi BPBD Kota Padang / Darurat 112.',
          isSimulation: false,
          classifierName: classifierLabel,
          analyzedAt: DateTime.now(),
          detectedRegions: const [],
        );
    }
  }
}

class _ClassScore {
  final String label;
  final double score;

  const _ClassScore({required this.label, required this.score});
}
