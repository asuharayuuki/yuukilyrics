import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'waveform_extractor.dart';
import 'waveform_extractor_mobile.dart';
import 'ffmpeg_service.dart';

class WaveformExtractorRouter {
  static Future<WaveformData?> extractWaveform(
    String mediaPath, {
    int sampleRate = 16000,
    int samplesPerPixel = 100,
  }) async {
    if (Platform.isAndroid || Platform.isIOS) {
      // Mobile: use bundled FFmpegKit
      return MobileWaveformExtractor.extract(
        mediaPath,
        sampleRate,
        samplesPerPixel,
      );
    }
    if (Platform.isMacOS || Platform.isLinux) {
      // The bundled FFmpegKit also renders previews and exports here. An app
      // opened from Finder does not get the shell's PATH, so a Homebrew
      // ffmpeg would not be found; the system ffmpeg is only the fallback.
      final waveform = await MobileWaveformExtractor.extract(
        mediaPath,
        sampleRate,
        samplesPerPixel,
      );
      if (waveform != null) return waveform;
    }
    // Windows, and the fallback elsewhere: use the ffmpeg executable.
    return _extractWithSystemFfmpeg(mediaPath, sampleRate, samplesPerPixel);
  }

  static Future<WaveformData?> _extractWithSystemFfmpeg(
    String mediaPath,
    int sampleRate,
    int samplesPerPixel,
  ) async {
    final Directory tempDir = await getTemporaryDirectory();
    final String outputPath =
        '${tempDir.path}/yuukilyrics_waveform_${DateTime.now().microsecondsSinceEpoch}.pcm';

    final outputFile = File(outputPath);
    try {
      String ffmpegCommand = 'ffmpeg';
      if (Platform.isWindows) {
        ffmpegCommand = await FfmpegService().windowsFfmpegPath;
      }

      final result = await Process.run(ffmpegCommand, [
        '-y',
        '-i',
        mediaPath,
        '-ac',
        '1',
        '-ar',
        sampleRate.toString(),
        '-f',
        's16le',
        '-acodec',
        'pcm_s16le',
        outputPath,
      ]);

      if (result.exitCode == 0) {
        return await WaveformExtractor.parsePcmFile(
          outputFile,
          sampleRate,
          samplesPerPixel,
        );
      } else {
        debugPrint('FFmpeg stderr: ${result.stderr}');
        throw Exception('FFmpeg の処理に失敗しました：${result.stderr}');
      }
    } finally {
      if (await outputFile.exists()) {
        try {
          await outputFile.delete();
        } catch (e) {
          debugPrint('Failed to delete temporary waveform file: $e');
        }
      }
    }
  }
}
