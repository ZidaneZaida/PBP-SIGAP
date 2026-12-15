import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;

/// Mode normalisasi piksel RGB sebelum diteruskan ke tensor input TFLite.
enum TfliteInputNormalization {
  /// Rentang `[-1.0, 1.0]` lewat `(channel / 127.5) - 1.0` (MobileNetV3).
  minus1To1,

  /// Rentang `[0.0, 1.0]` lewat `channel / 255.0`.
  zeroTo1,

  /// Rentang `[0.0, 255.0]` tanpa penskalaan.
  zeroTo255;

  /// Mengonversi string konfigurasi metadata JSON menjadi enum normalisasi.
  static TfliteInputNormalization fromString(String? value) {
    final normalized = value?.trim().toLowerCase();
    switch (normalized) {
      case 'zero_to_1':
      case '0_1':
      case 'zero1':
        return TfliteInputNormalization.zeroTo1;
      case 'zero_to_255':
      case '0_255':
      case 'none':
        return TfliteInputNormalization.zeroTo255;
      case 'minus1_1':
      case 'minus1_to_1':
      case '-1_1':
      default:
        return TfliteInputNormalization.minus1To1;
    }
  }
}

/// Hasil preprocessing gambar yang siap dimasukkan ke tensor input TFLite.
class TflitePreprocessedInput {
  final Float32List? floatPixels;
  final Uint8List? uint8Pixels;
  final int inputSize;
  final bool isQuantizedUint8;

  const TflitePreprocessedInput({
    this.floatPixels,
    this.uint8Pixels,
    required this.inputSize,
    required this.isQuantizedUint8,
  });
}

/// Preprocessor gambar on-device untuk model TFLite SIGAP-Vision.
///
/// Tahapan deterministik yang dijalankan identik dengan pipeline training Colab:
/// 1. Decode gambar dan terapkan orientasi EXIF (`bakeOrientation`).
/// 2. Center-crop rasio 1:1 menggunakan sisi terpendek agar retakan tidak gepeng.
/// 3. Resize bilinear ke `[inputSize, inputSize]`.
/// 4. Susun buffer RGB HWC (`Float32List` ternormalisasi atau `Uint8List`).
class TfliteImagePreprocessor {
  final bool useIsolate;

  const TfliteImagePreprocessor({this.useIsolate = true});

  /// Membaca dan memproses [imageFile] menjadi buffer tensor siap inferensi.
  Future<TflitePreprocessedInput> preprocessFile(
    File imageFile, {
    required int inputSize,
    required TfliteInputNormalization normalization,
    bool quantizedUint8 = false,
  }) async {
    final bytes = await imageFile.readAsBytes();
    final request = _PreprocessRequest(
      bytes: bytes,
      inputSize: inputSize,
      normalization: normalization,
      quantizedUint8: quantizedUint8,
    );

    if (useIsolate) {
      return compute(_preprocessImageBytes, request);
    }
    return _preprocessImageBytes(request);
  }
}

class _PreprocessRequest {
  final Uint8List bytes;
  final int inputSize;
  final TfliteInputNormalization normalization;
  final bool quantizedUint8;

  const _PreprocessRequest({
    required this.bytes,
    required this.inputSize,
    required this.normalization,
    required this.quantizedUint8,
  });
}

TflitePreprocessedInput _preprocessImageBytes(_PreprocessRequest req) {
  final decoded = img.decodeImage(req.bytes);
  if (decoded == null) {
    throw const FormatException('Berkas gambar tidak dapat didecode.');
  }

  // Terapkan rotasi EXIF agar foto kamera portrait/landscape tidak terbalik.
  final oriented = img.bakeOrientation(decoded);

  // Center-crop persegi 1:1 agar proporsi retakan struktur tetap terjaga.
  final minSide =
      oriented.width < oriented.height ? oriented.width : oriented.height;
  final cropX = (oriented.width - minSide) ~/ 2;
  final cropY = (oriented.height - minSide) ~/ 2;
  final cropped = (oriented.width == oriented.height)
      ? oriented
      : img.copyCrop(
          oriented,
          x: cropX,
          y: cropY,
          width: minSide,
          height: minSide,
        );

  final resized = (cropped.width == req.inputSize &&
          cropped.height == req.inputSize)
      ? cropped
      : img.copyResize(
          cropped,
          width: req.inputSize,
          height: req.inputSize,
          interpolation: img.Interpolation.linear,
        );

  final size = req.inputSize;
  final totalElements = size * size * 3;

  if (req.quantizedUint8) {
    final out = Uint8List(totalElements);
    int idx = 0;
    for (int y = 0; y < size; y++) {
      for (int x = 0; x < size; x++) {
        final p = resized.getPixel(x, y);
        out[idx++] = p.r.toInt().clamp(0, 255);
        out[idx++] = p.g.toInt().clamp(0, 255);
        out[idx++] = p.b.toInt().clamp(0, 255);
      }
    }
    return TflitePreprocessedInput(
      uint8Pixels: out,
      inputSize: size,
      isQuantizedUint8: true,
    );
  }

  final out = Float32List(totalElements);
  int idx = 0;
  for (int y = 0; y < size; y++) {
    for (int x = 0; x < size; x++) {
      final p = resized.getPixel(x, y);
      out[idx++] = _normalizeChannel(p.r.toDouble(), req.normalization);
      out[idx++] = _normalizeChannel(p.g.toDouble(), req.normalization);
      out[idx++] = _normalizeChannel(p.b.toDouble(), req.normalization);
    }
  }
  return TflitePreprocessedInput(
    floatPixels: out,
    inputSize: size,
    isQuantizedUint8: false,
  );
}

double _normalizeChannel(double value, TfliteInputNormalization mode) {
  switch (mode) {
    case TfliteInputNormalization.minus1To1:
      return (value / 127.5) - 1.0;
    case TfliteInputNormalization.zeroTo1:
      return value / 255.0;
    case TfliteInputNormalization.zeroTo255:
      return value;
  }
}
