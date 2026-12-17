import 'dart:io';
import 'dart:math' as math;

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// Layanan audio darurat untuk Sirine SOS dan bunyi notifikasi peringatan.
///
/// Memakai stream Android `alarm` melalui berkas WAV sementara agar tetap
/// keras dan stabil pada perangkat Samsung/Android meskipun volume media kecil.
class AlertAudioService {
  /// Instance bersama untuk layar Beranda, notifikasi foreground, dan Suar SOS.
  static final AlertAudioService instance = AlertAudioService();

  /// Konteks audio Android pada saluran Alarm agar terdengar jelas saat darurat.
  static final AudioContext alarmAudioContext = AudioContext(
    android: const AudioContextAndroid(
      contentType: AndroidContentType.sonification,
      usageType: AndroidUsageType.alarm,
      audioFocus: AndroidAudioFocus.gainTransient,
      stayAwake: true,
    ),
  );

  final AudioPlayer _sirenPlayer;
  final AudioPlayer _chimePlayer;

  Uint8List? _sirenBytes;
  Uint8List? _chimeBytes;

  /// Membuat [AlertAudioService]; pemutar audio opsional dapat disuntikkan saat tes.
  AlertAudioService({
    AudioPlayer? sirenPlayer,
    AudioPlayer? chimePlayer,
  })  : _sirenPlayer = sirenPlayer ?? AudioPlayer(),
        _chimePlayer = chimePlayer ?? AudioPlayer();

  /// Memulai pemutaran sirene dua-nada darurat berulang sampai [stopSiren].
  Future<void> startSiren() async {
    _sirenBytes ??= buildSirenWav();
    await playAlarmWav(
      _sirenPlayer,
      _sirenBytes!,
      'sigap_siren_v2.wav',
      releaseMode: ReleaseMode.loop,
    );
  }

  /// Menghentikan sirene darurat apabila sedang berbunyi.
  Future<void> stopSiren() async {
    try {
      await _sirenPlayer.stop();
    } catch (e) {
      debugPrint('Gagal menghentikan sirene: $e');
    }
  }

  /// Memutar nada peringatan singkat satu kali saat notifikasi push diterima.
  Future<void> playAlertChime() async {
    try {
      _chimeBytes ??= buildAlertChimeWav();
      await playAlarmWav(
        _chimePlayer,
        _chimeBytes!,
        'sigap_alert_chime.wav',
        releaseMode: ReleaseMode.stop,
      );
    } catch (e) {
      debugPrint('Gagal memutar bunyi notifikasi: $e');
    }
  }

  /// Memutar berkas WAV menggunakan konteks Alarm Android dan file sementara.
  ///
  /// Fallback ke [BytesSource] bila direktori sementara tidak tersedia (mis. di tes).
  static Future<void> playAlarmWav(
    AudioPlayer player,
    Uint8List wavBytes,
    String fileName, {
    required ReleaseMode releaseMode,
  }) async {
    await player.stop();
    await player.setAudioContext(alarmAudioContext);
    await player.setReleaseMode(releaseMode);
    await player.setVolume(1.0);

    try {
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/$fileName');
      if (!await file.exists() || await file.length() != wavBytes.length) {
        await file.writeAsBytes(wavBytes, flush: true);
      }
      await player.play(DeviceFileSource(file.path));
    } catch (_) {
      await player.play(BytesSource(wavBytes, mimeType: 'audio/wav'));
    }
  }

  /// Membangkitkan WAV PCM 16-bit mono 1.4 detik berisi sirene sweep 950–1450 Hz.
  static Uint8List buildSirenWav() {
    const sampleRate = 22050;
    const durationSec = 1.4;
    final totalSamples = (sampleRate * durationSec).round();
    final fadeSamples = (sampleRate * 0.025).round();
    final data = ByteData(44 + totalSamples * 2);
    _writeWavHeader(data, sampleRate: sampleRate, totalSamples: totalSamples);

    var phase = 0.0;
    for (var i = 0; i < totalSamples; i++) {
      final progress = i / totalSamples;
      final freq = 950.0 + 500.0 * (0.5 - 0.5 * math.cos(2 * math.pi * progress));
      phase += 2 * math.pi * freq / sampleRate;
      final envelope = _edgeEnvelope(i, totalSamples, fadeSamples);
      final sample = math.sin(phase) * envelope;
      data.setInt16(44 + i * 2, (sample * 32000).round(), Endian.little);
    }
    return data.buffer.asUint8List();
  }

  /// Membangkitkan WAV PCM 16-bit mono 0.9 detik berisi 3 nada peringatan cepat.
  static Uint8List buildAlertChimeWav() {
    const sampleRate = 22050;
    const durationSec = 0.9;
    final totalSamples = (sampleRate * durationSec).round();
    final fadeSamples = (sampleRate * 0.015).round();
    final data = ByteData(44 + totalSamples * 2);
    _writeWavHeader(data, sampleRate: sampleRate, totalSamples: totalSamples);

    const tones = [880.0, 1174.66, 1396.91];
    final slotSamples = totalSamples ~/ tones.length;
    for (var i = 0; i < totalSamples; i++) {
      final toneIdx = (i ~/ slotSamples).clamp(0, tones.length - 1);
      final localIdx = i % slotSamples;
      final activeLen = (slotSamples * 0.78).round();
      var sample = 0.0;
      if (localIdx < activeLen) {
        final env = _edgeEnvelope(localIdx, activeLen, fadeSamples);
        final t = localIdx / sampleRate;
        sample = math.sin(2 * math.pi * tones[toneIdx] * t) * env;
      }
      data.setInt16(44 + i * 2, (sample * 30000).round(), Endian.little);
    }
    return data.buffer.asUint8List();
  }

  static double _edgeEnvelope(int index, int length, int fadeSamples) {
    if (fadeSamples <= 0) return 1.0;
    if (index < fadeSamples) return index / fadeSamples;
    if (index > length - fadeSamples) return (length - index) / fadeSamples;
    return 1.0;
  }

  static void _writeWavHeader(
    ByteData data, {
    required int sampleRate,
    required int totalSamples,
  }) {
    void writeAscii(int offset, String text) {
      for (var i = 0; i < text.length; i++) {
        data.setUint8(offset + i, text.codeUnitAt(i));
      }
    }

    writeAscii(0, 'RIFF');
    data.setUint32(4, 36 + totalSamples * 2, Endian.little);
    writeAscii(8, 'WAVEfmt ');
    data.setUint32(16, 16, Endian.little);
    data.setUint16(20, 1, Endian.little);
    data.setUint16(22, 1, Endian.little);
    data.setUint32(24, sampleRate, Endian.little);
    data.setUint32(28, sampleRate * 2, Endian.little);
    data.setUint16(32, 2, Endian.little);
    data.setUint16(34, 16, Endian.little);
    writeAscii(36, 'data');
    data.setUint32(40, totalSamples * 2, Endian.little);
  }
}
