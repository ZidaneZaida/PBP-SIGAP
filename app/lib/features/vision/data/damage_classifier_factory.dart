import 'package:sigap/core/config/app_flags.dart';
import '../domain/damage_classifier.dart';
import 'mock_damage_classifier.dart';
import 'tflite_damage_classifier.dart';

/// Factory terpusat untuk menentukan implementasi default [DamageClassifier]
/// di seluruh layar SIGAP-Vision.
class DamageClassifierFactory {
  DamageClassifierFactory._();

  /// Mengembalikan classifier default aplikasi:
  /// - [MockDamageClassifier] jika build mengaktifkan `--dart-define=VISION_USE_MOCK=true`.
  /// - [TfliteDamageClassifier.shared] (on-device offline) secara default.
  static DamageClassifier createDefault() {
    if (AppFlags.useVisionMock) {
      return const MockDamageClassifier();
    }
    return TfliteDamageClassifier.shared;
  }
}
