import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:ffmpeg_kit_flutter_new/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new/return_code.dart';

import '../services/waveform_extractor.dart';

/// Waveform extractor using the bundled FFmpegKit.
/// Used on Android and iOS, and first on macOS and Linux.
class MobileWaveformExtractor {
  static Future<WaveformData?> extract(
    String mediaPath,
    int sampleRate,
    int samplesPerPixel,
  ) async {
    File? outputFile;
    try {
      final Directory tempDir = await getTemporaryDirectory();
      final String outputPath =
          '${tempDir.path}/yuukilyrics_waveform_${DateTime.now().microsecondsSinceEpoch}.pcm';
      outputFile = File(outputPath);

      final session = await FFmpegKit.executeWithArguments([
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
      final returnCode = await session.getReturnCode();

      if (returnCode != null && ReturnCode.isSuccess(returnCode)) {
        return await WaveformExtractor.parsePcmFile(
          outputFile,
          sampleRate,
          samplesPerPixel,
        );
      } else {
        debugPrint('Mobile FFmpeg extraction failed: $returnCode');
        return null;
      }
    } catch (e) {
      debugPrint('Mobile waveform extraction error: $e');
      return null;
    } finally {
      if (outputFile != null && await outputFile.exists()) {
        try {
          await outputFile.delete();
        } catch (e) {
          debugPrint('Failed to delete temporary waveform file: $e');
        }
      }
    }
  }
}
