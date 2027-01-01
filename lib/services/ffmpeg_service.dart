import 'package:flutter/foundation.dart';
import 'dart:async';
import 'dart:io';
import 'package:ffmpeg_kit_flutter_new/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new/ffmpeg_kit_config.dart';
import 'package:ffmpeg_kit_flutter_new/ffprobe_kit.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'atomic_file_writer.dart';
import 'wide_frame.dart';

class CancelledException implements Exception {
  @override
  String toString() => 'Export cancelled by user';
}

/// Extracts the latest `time=` value from FFmpeg's stderr stream.
///
/// Stream chunks can split a `time=HH:MM:SS.ff` token, so a short tail of
/// the previous chunk is kept and matched together with the next one.
class FfmpegProgressParser {
  static final _timePattern = RegExp(r'time=(\d+):(\d{2}):(\d{2}(?:\.\d+)?)');
  static const _tailLength = 64;

  String _tail = '';

  /// Returns the elapsed seconds reported in [chunk], or null if none.
  double? feed(String chunk) {
    final text = _tail + chunk;
    _tail = text.length > _tailLength
        ? text.substring(text.length - _tailLength)
        : text;
    final matches = _timePattern.allMatches(text);
    if (matches.isEmpty) return null;
    final last = matches.last;
    // A match touching the end may still be cut off (e.g. "time=00:00:1").
    // Keep it in the tail and report it once the next chunk completes it.
    if (last.end == text.length) {
      final earlier = matches.length > 1
          ? matches.elementAt(matches.length - 2)
          : null;
      return earlier == null ? null : _seconds(earlier);
    }
    // Drop text that was already consumed so it is not reported twice.
    final rest = text.substring(last.end);
    _tail = rest.length > _tailLength
        ? rest.substring(rest.length - _tailLength)
        : rest;
    return _seconds(last);
  }

  static double _seconds(RegExpMatch match) => FfmpegService.parseTimestamp(
    match.group(1)!,
    match.group(2)!,
    match.group(3)!,
  );
}

class FfmpegService {
  bool get isWindows => Platform.isWindows;
  bool get isMobile => Platform.isAndroid || Platform.isIOS;
  Process? _activeProcess;
  Completer<void>? _mobileCompleter;
  bool _cancelRequested = false;

  Future<String> get windowsFfmpegPath async {
    final exeDir = p.dirname(Platform.resolvedExecutable);
    final ffmpegExe = p.join(
      exeDir,
      'data',
      'flutter_assets',
      'windows_assets',
      'ffmpeg.exe',
    );

    if (await File(ffmpegExe).exists()) {
      return ffmpegExe;
    }

    // Fallback to system PATH
    try {
      final result = await Process.run('ffmpeg', ['-version']);
      if (result.exitCode == 0) {
        return 'ffmpeg';
      }
    } catch (e) {
      // Ignored
    }

    throw Exception(
      'FFmpeg が見つかりません。ffmpeg.exe を環境変数 PATH に追加するか、アプリに同梱してください。',
    );
  }

  /// Parses an FFmpeg `HH:MM:SS.ff` timestamp into seconds.
  @visibleForTesting
  static double parseTimestamp(String h, String m, String s) =>
      int.parse(h) * 3600 + int.parse(m) * 60 + double.parse(s);

  static final _durationPattern = RegExp(
    r'Duration: (\d+):(\d{2}):(\d{2}(?:\.\d+)?)',
  );

  /// Returns the media duration in seconds, or null when it is unknown.
  Future<double?> getVideoDurationSec(String videoPath) async {
    if (isWindows) {
      final ffmpeg = await windowsFfmpegPath;

      final result = await Process.run(ffmpeg, ['-i', videoPath]);
      // ffprobe is better, but we only have ffmpeg.exe bundled for now.
      // FFmpeg prints info to stderr.
      final match = _durationPattern.firstMatch(result.stderr.toString());
      if (match == null) return null;
      final seconds = parseTimestamp(
        match.group(1)!,
        match.group(2)!,
        match.group(3)!,
      );
      return seconds > 0 ? seconds : null;
    } else {
      final session = await FFprobeKit.getMediaInformation(videoPath);
      final seconds = double.tryParse(
        session.getMediaInformation()?.getDuration() ?? '',
      );
      return seconds != null && seconds > 0 ? seconds : null;
    }
  }

  /// Converts elapsed encode time into a 0–1 progress value. Returns null
  /// when the total duration is unknown, so callers can skip the update.
  @visibleForTesting
  static double? progressFraction(double elapsedSec, double? totalSec) {
    if (totalSec == null || totalSec <= 0 || elapsedSec.isNaN) return null;
    return (elapsedSec / totalSec).clamp(0.0, 1.0);
  }

  static final _audioCodecPattern = RegExp(r'Stream #[^\n]*?Audio: (\w+)');

  /// Returns the codec of every audio stream; empty when there is none or
  /// they cannot be read.
  Future<Set<String>> getAudioCodecs(String mediaPath) async {
    try {
      if (isWindows) {
        final ffmpeg = await windowsFfmpegPath;
        final result = await Process.run(ffmpeg, ['-i', mediaPath]);
        return {
          for (final match in _audioCodecPattern.allMatches(
            result.stderr.toString(),
          ))
            match.group(1)!.toLowerCase(),
        };
      }
      final session = await FFprobeKit.getMediaInformation(mediaPath);
      return {
        for (final stream
            in session.getMediaInformation()?.getStreams() ?? const [])
          if (stream.getType() == 'audio')
            stream.getCodec()?.toLowerCase() ?? 'unknown',
      };
    } catch (error) {
      debugPrint('Could not read the audio codecs: $error');
    }
    return const {};
  }

  /// Audio codecs that MP4 holds and common players (including the iOS and
  /// Android galleries) play, so they can be copied without re-encoding.
  static const _mp4CopyableAudioCodecs = {'aac', 'mp3', 'ac3', 'eac3', 'alac'};

  /// Audio arguments for the MP4 output. Other codecs (Vorbis or Opus from
  /// WebM and MKV, WMA, PCM from AVI and so on) cannot be copied into MP4,
  /// or would not play, so the audio is re-encoded to AAC unless every
  /// stream can be copied.
  @visibleForTesting
  static List<String> audioArgsFor(Set<String> sourceCodecs) =>
      sourceCodecs.isNotEmpty &&
          _mp4CopyableAudioCodecs.containsAll(sourceCodecs)
      ? const ['-c:a', 'copy']
      : const ['-c:a', 'aac', '-b:a', '192k'];

  /// The size a stored picture is displayed at: with square pixels, given
  /// its [sampleAspectRatio] such as `32:27`, and turned by [rotation].
  @visibleForTesting
  static ({int width, int height}) displaySize(
    int width,
    int height, {
    String? sampleAspectRatio,
    num rotation = 0,
  }) {
    final parts = (sampleAspectRatio ?? '').split(':').map(int.tryParse);
    if (parts.length == 2 && !parts.contains(null) && !parts.contains(0)) {
      width = (width * parts.first! / parts.last!).round();
    }
    return rotation.round() % 180 == 0
        ? (width: width, height: height)
        : (width: height, height: width);
  }

  /// Returns the size the video is displayed at, or null without a video.
  Future<({int width, int height})?> getVideoResolution(
    String videoPath,
  ) async {
    if (isWindows) {
      final ffmpeg = await windowsFfmpegPath;
      final result = await Process.run(ffmpeg, ['-i', videoPath]);
      final output = result.stderr.toString();
      final regex = RegExp(r"Video:.*? (\d{3,5})x(\d{3,5})");
      final match = regex.firstMatch(output);
      if (match != null) {
        final details = output.substring(match.start);
        return displaySize(
          int.parse(match.group(1)!),
          int.parse(match.group(2)!),
          sampleAspectRatio: RegExp(
            r'^[^\n]*\[SAR (\d+:\d+)',
          ).firstMatch(details)?.group(1),
          rotation: num.parse(
            RegExp(
                  r'rotation of (-?[\d.]+) degrees',
                ).firstMatch(details)?.group(1) ??
                '0',
          ),
        );
      }
      return null;
    } else {
      final session = await FFprobeKit.getMediaInformation(videoPath);
      final mediaInfo = session.getMediaInformation();
      if (mediaInfo != null) {
        final streams = mediaInfo.getStreams();
        for (var stream in streams) {
          if (stream.getType() == 'video') {
            final width = stream.getWidth();
            final height = stream.getHeight();
            if (width != null && height != null) {
              num rotation = 0;
              final sideData = stream.getAllProperties()?['side_data_list'];
              for (final item in sideData is List ? sideData : const []) {
                final value = item is Map ? item['rotation'] : null;
                if (value is num) rotation = value;
              }
              return displaySize(
                width,
                height,
                sampleAspectRatio: stream.getSampleAspectRatio(),
                rotation: rotation,
              );
            }
          }
        }
      }
      return null;
    }
  }

  Future<Uint8List> renderAssPreview({
    required String assContent,
    required String fontSandboxDir,
    int width = 960,
    int height = 540,
    bool lowerHalfOnly = true,
  }) async {
    final tempDir = await getTemporaryDirectory();
    final id = DateTime.now().microsecondsSinceEpoch;
    final assFile = File(p.join(tempDir.path, 'ass_style_preview_$id.ass'));
    final imageFile = File(p.join(tempDir.path, 'ass_style_preview_$id.png'));

    try {
      await assFile.writeAsString(assContent);
      final filter =
          'ass=f=${escapeFilterPath(assFile.path)}:'
          'fontsdir=${escapeFilterPath(fontSandboxDir)}'
          '${lowerHalfOnly ? ',crop=iw:ih/2:0:ih/2' : ''}';
      final args = [
        '-y',
        '-loglevel',
        'error',
        '-f',
        'lavfi',
        '-i',
        'color=c=0x101218:s=${width}x$height:d=4',
        '-ss',
        '3',
        '-vf',
        filter,
        '-frames:v',
        '1',
        '-update',
        '1',
        imageFile.path,
      ];

      if (isWindows) {
        final ffmpeg = await windowsFfmpegPath;
        final result = await Process.run(
          ffmpeg,
          args,
          environment: {
            'FONTCONFIG_PATH': fontSandboxDir,
            'GDFONTPATH': fontSandboxDir,
          },
        );
        if (result.exitCode != 0) {
          throw Exception(result.stderr.toString());
        }
      } else {
        FFmpegKitConfig.setEnvironmentVariable(
          'FONTCONFIG_PATH',
          fontSandboxDir,
        );
        FFmpegKitConfig.setEnvironmentVariable('GDFONTPATH', fontSandboxDir);
        final session = await FFmpegKit.executeWithArguments(args);
        final returnCode = await session.getReturnCode();
        if (returnCode?.isValueSuccess() != true) {
          throw Exception(await session.getOutput());
        }
      }

      if (!await imageFile.exists()) {
        throw Exception('ASS プレビュー画像が生成されませんでした。');
      }
      return await imageFile.readAsBytes();
    } finally {
      try {
        if (await assFile.exists()) await assFile.delete();
      } catch (_) {}
      try {
        if (await imageFile.exists()) await imageFile.delete();
      } catch (_) {}
    }
  }

  Future<bool> checkHardwareAcceleration(String encoder) async {
    // 1-frame micro-test
    final args = [
      '-f', 'lavfi',
      '-i', 'color=c=black:s=256x256:d=0.1',
      '-pix_fmt', 'yuv420p', // Hardware encoders require specific pixel formats
      '-c:v', encoder,
      '-f', 'null',
      '-',
    ];

    if (isWindows) {
      final ffmpeg = await windowsFfmpegPath;
      final result = await Process.run(ffmpeg, args);
      return result.exitCode == 0;
    } else {
      final session = await FFmpegKit.executeWithArguments(args);
      final returnCode = await session.getReturnCode();
      return returnCode?.isValueSuccess() ?? false;
    }
  }

  /// Detects the best available encoder for the current platform.
  /// Returns the encoder name and whether it's hardware-accelerated.
  Future<({String encoder, bool isHardware})> detectBestEncoder({
    required bool preferHwAccel,
  }) async {
    if (isWindows) {
      if (preferHwAccel) {
        // Windows: try NVIDIA > Intel QSV > AMD AMF > software
        for (final enc in ['h264_nvenc', 'h264_qsv', 'h264_amf']) {
          if (await checkHardwareAcceleration(enc)) {
            return (encoder: enc, isHardware: true);
          }
        }
      }
      return (encoder: 'libx264', isHardware: false);
    }

    if (Platform.isAndroid) {
      if (preferHwAccel) {
        // Android MediaCodec H.264 — universally supported on Android 5.0+
        // Works on Qualcomm (Adreno), MediaTek (Dimensity), Samsung (Exynos), Google (Tensor)
        if (await checkHardwareAcceleration('h264_mediacodec')) {
          return (encoder: 'h264_mediacodec', isHardware: true);
        }
      }
      // FFmpegKit Full+GPL includes libx264
      if (await checkHardwareAcceleration('libx264')) {
        return (encoder: 'libx264', isHardware: false);
      }
      return (encoder: 'mpeg4', isHardware: false);
    }

    if (Platform.isIOS || Platform.isMacOS) {
      if (preferHwAccel) {
        // Apple VideoToolbox — available on all iOS/macOS devices
        if (await checkHardwareAcceleration('h264_videotoolbox')) {
          return (encoder: 'h264_videotoolbox', isHardware: true);
        }
      }
      if (await checkHardwareAcceleration('libx264')) {
        return (encoder: 'libx264', isHardware: false);
      }
      return (encoder: 'mpeg4', isHardware: false);
    }

    // Linux and other desktop platforms
    return (encoder: 'libx264', isHardware: false);
  }

  /// Builds encoder-specific quality arguments.
  /// Hardware encoders use bitrate mode (CBR/VBR); software encoders use CRF.
  ///
  /// [avcLevel] is for MediaCodec, which gets its level together with the
  /// profile. The other encoders choose the level that fits the video.
  @visibleForTesting
  static List<String> qualityArgsFor(
    String encoder, {
    String avcLevel = '4.1',
  }) {
    switch (encoder) {
      case 'h264_mediacodec':
        // Android MediaCodec: bitrate mode (CRF not supported)
        // 8Mbps for 1080p karaoke content (text + gradients need high bitrate)
        return ['-b:v', '8M', '-profile:v', 'high', '-level', avcLevel];

      case 'h264_videotoolbox':
        // Apple VideoToolbox: supports bitrate and quality modes
        // ABR at 8Mbps, high profile for quality
        return ['-b:v', '8M', '-profile:v', 'high'];

      case 'h264_nvenc':
        // NVIDIA: CQ mode (like CRF) with quality preset
        return ['-cq', '20', '-preset', 'p4', '-profile:v', 'high'];

      case 'h264_qsv':
        // Intel QuickSync: global_quality (like CRF)
        return [
          '-global_quality',
          '22',
          '-preset',
          'medium',
          '-profile:v',
          'high',
        ];

      case 'h264_amf':
        // AMD AMF: quality_level + bitrate
        return ['-b:v', '8M', '-quality', 'balanced', '-profile:v', 'high'];

      case 'libx264':
        // Software x264: CRF mode, best quality per bitrate
        return ['-crf', '20', '-preset', 'medium', '-profile:v', 'high'];

      case 'mpeg4':
        // MPEG-4 Part 2 fallback: needs high bitrate to compensate for poor efficiency
        return ['-b:v', '10M', '-q:v', '2'];

      default:
        return ['-b:v', '8M'];
    }
  }

  /// Name, largest frame and most macroblocks per second of H.264 levels.
  static const _avcLevels = [
    ('4.1', 8192, 245760),
    ('4.2', 8704, 522240),
    ('5', 22080, 589824),
    ('5.1', 36864, 983040),
    ('5.2', 36864, 2073600),
    ('6.0', 139264, 4177920),
    ('6.1', 139264, 8355840),
  ];

  /// The lowest H.264 level from 4.1 on that allows such a video.
  @visibleForTesting
  static String avcLevelFor(int width, int height, double frameRate) {
    final frame = ((width + 15) ~/ 16) * ((height + 15) ~/ 16);
    for (final (name, maxFrame, maxRate) in _avcLevels) {
      if (frame <= maxFrame && frame * frameRate <= maxRate) return name;
    }
    return '6.2';
  }

  Future<String> _avcLevelOf(String videoPath) async {
    try {
      final size = await getVideoResolution(videoPath);
      if (size == null) return '4.1';
      final output = WideFrame.exportSize(size.width, size.height);
      return avcLevelFor(
        output.width,
        output.height,
        await _frameRateOf(videoPath) ?? 30,
      );
    } catch (error) {
      debugPrint('Could not determine the H.264 level: $error');
      return '4.1';
    }
  }

  /// Only for the platforms with FFprobeKit.
  Future<double?> _frameRateOf(String videoPath) async {
    final session = await FFprobeKit.getMediaInformation(videoPath);
    for (final stream
        in session.getMediaInformation()?.getStreams() ?? const []) {
      if (stream.getType() != 'video') continue;
      return parseFrameRate(stream.getAverageFrameRate());
    }
    return null;
  }

  /// Reads a rate such as `30000/1001`.
  @visibleForTesting
  static double? parseFrameRate(String? source) {
    final parts = (source ?? '').split('/').map(double.tryParse).toList();
    final numerator = parts.first;
    final denominator = parts.length > 1 ? parts[1] : 1.0;
    if (numerator == null || denominator == null) return null;
    if (numerator <= 0 || denominator <= 0) return null;
    return numerator / denominator;
  }

  @visibleForTesting
  static String escapeFilterPath(String path) {
    // The path is read twice: as a filter option, then as part of the filter
    // graph. Each reading has its own special characters, so each gets its
    // own round of escaping, the inner one first.
    String escape(String value, RegExp special) =>
        value.replaceAllMapped(special, (match) => '\\${match[0]}');
    final option = escape(path, RegExp(r"[\\':]"));
    return escape(option, RegExp(r"[\\'\[\],;]"));
  }

  // 16:9 up to rounding, as in WideFrame.matches.
  static const _isWide = 'lt(abs(iw/ih*9/16-1),0.003)';

  // A tall video keeps its long side: 1080x1920 fits into 1920x1080 rather
  // than growing to 3414x1920, which hardware encoders may refuse.
  static const _fitScale =
      'if($_isWide,1,min(1,max(max(iw,ih),1920)/max(iw,ih*16/9)))';

  /// Prepares the picture for the subtitles, which are laid out for 16:9:
  /// on any other shape their characters would overlap.
  ///
  ///  * crop: H.264 in yuv420p needs an even width and height.
  ///  * scale, setsar: make pixels square, so 16:9 is 16:9 as displayed.
  ///  * scale, pad: add black bars to 16:9 around the centered picture.
  ///
  /// Every step leaves an even-sized 16:9 video as it is.
  @visibleForTesting
  static const frameFilter =
      'crop=trunc(iw/2)*2:trunc(ih/2)*2:0:0,'
      "scale=w='trunc(iw*sar/2)*2':h=ih,setsar=1,"
      "scale=w='trunc(iw*$_fitScale/2)*2':h='trunc(ih*$_fitScale/2)*2',"
      "pad=w='if($_isWide,iw,ceil(max(iw,ih*16/9)/2)*2)':"
      "h='if($_isWide,ih,ceil(max(ih,iw*9/16)/2)*2)':"
      "x='(ow-iw)/2':y='(oh-ih)/2':color=black,setsar=1";

  /// Burns the subtitles into a copy of the video at [outputPath]. A file
  /// that is already there is replaced only once the new one is complete.
  Future<void> exportVideo({
    required String videoPath,
    required String assPath,
    required String fontSandboxDir,
    required String outputPath,
    required bool useHwAccel,
    required Function(double) onProgress,
    Function(String)? onEncoderDetected,
  }) async {
    _cancelRequested = false;
    void throwIfCancelled() {
      if (_cancelRequested) throw CancelledException();
    }

    final output = File(outputPath);
    if (await output.exists() &&
        await FileSystemEntity.identical(videoPath, outputPath)) {
      throw Exception('元の動画には上書きできません。別のファイル名で保存してください。');
    }

    final totalDuration = await getVideoDurationSec(videoPath);
    throwIfCancelled();
    final audioArgs = audioArgsFor(await getAudioCodecs(videoPath));
    throwIfCancelled();

    // Detect the best available encoder for this device
    final detected = await detectBestEncoder(preferHwAccel: useHwAccel);
    throwIfCancelled();
    final encoder = detected.encoder;
    debugPrint('Selected encoder: $encoder (hardware: ${detected.isHardware})');
    void report(({String encoder, bool isHardware}) used) =>
        onEncoderDetected?.call(
          '${used.encoder} (${used.isHardware ? "Hardware" : "Software"})',
        );
    report(detected);

    String finalAssPath = escapeFilterPath(assPath);
    String finalFontsDir = escapeFilterPath(fontSandboxDir);
    final filterGraph =
        '[0:v]$frameFilter,'
        'ass=f=$finalAssPath:fontsdir=$finalFontsDir,format=yuv420p[out]';

    List<String> argsFor(String encoder, String avcLevel, String path) => [
      '-y',
      '-threads', '0', // Auto-select optimal thread count
      '-i', videoPath,
      '-filter_complex', filterGraph,
      '-map', '[out]',
      '-map', '0:a?',
      '-c:v', encoder,
      ...qualityArgsFor(encoder, avcLevel: avcLevel),
      ...audioArgs,
      '-movflags', '+faststart', // Enable streaming-compatible layout
      path,
    ];

    final avcLevel = encoder == 'h264_mediacodec'
        ? await _avcLevelOf(videoPath)
        : '4.1';
    throwIfCancelled();
    await AtomicFileWriter.replaceWith(output, (staged) async {
      await encodeWithFallback(
        detected,
        encode: (encoder) => _encode(
          argsFor(encoder, avcLevel, staged.path),
          fontSandboxDir: fontSandboxDir,
          totalDuration: totalDuration,
          onProgress: onProgress,
        ),
        detectSoftware: () async {
          throwIfCancelled();
          final software = await detectBestEncoder(preferHwAccel: false);
          throwIfCancelled();
          onProgress(0);
          report(software);
          return software.encoder;
        },
      );
      throwIfCancelled();
    }, fallbackDirectory: await getTemporaryDirectory());
  }

  /// Runs [encode] with the detected encoder. The check in
  /// [detectBestEncoder] encodes one tiny frame, so a hardware encoder can
  /// pass it and still refuse the real video, for example because of its
  /// size. The video is then encoded once more by software.
  @visibleForTesting
  static Future<void> encodeWithFallback(
    ({String encoder, bool isHardware}) detected, {
    required Future<void> Function(String encoder) encode,
    required Future<String> Function() detectSoftware,
  }) async {
    try {
      await encode(detected.encoder);
    } on CancelledException {
      rethrow;
    } catch (error) {
      if (!detected.isHardware) rethrow;
      debugPrint('${detected.encoder} failed, using software: $error');
      await encode(await detectSoftware());
    }
  }

  Future<void> _encode(
    List<String> args, {
    required String fontSandboxDir,
    required double? totalDuration,
    required Function(double) onProgress,
  }) async {
    if (isWindows) {
      final ffmpeg = await windowsFfmpegPath;

      _activeProcess = await Process.start(
        ffmpeg,
        args,
        environment: {
          'FONTCONFIG_PATH': fontSandboxDir,
          'GDFONTPATH': fontSandboxDir,
        },
      );

      // A cancel may have arrived while the process was starting.
      if (_cancelRequested) _activeProcess!.kill();

      final stderrBuffer = StringBuffer();
      final progressParser = FfmpegProgressParser();
      _activeProcess!.stderr.transform(SystemEncoding().decoder).listen((
        output,
      ) {
        debugPrint('FFMPEG LOG: $output');
        stderrBuffer.write(output);
        final elapsed = progressParser.feed(output);
        if (elapsed == null) return;
        final progress = progressFraction(elapsed, totalDuration);
        if (progress != null) onProgress(progress);
      });

      final exitCode = await _activeProcess!.exitCode;
      _activeProcess = null;
      if (_cancelRequested) throw CancelledException();
      if (exitCode != 0) {
        throw Exception(
          'Windows での FFmpeg エンコードに失敗しました'
          '（終了コード：$exitCode）。\nログ：\n$stderrBuffer',
        );
      }
    } else {
      // Mobile - execute with environment variables for libass
      FFmpegKitConfig.setEnvironmentVariable('FONTCONFIG_PATH', fontSandboxDir);
      FFmpegKitConfig.setEnvironmentVariable('GDFONTPATH', fontSandboxDir);

      // We use FFmpegKit's async execution
      _mobileCompleter = Completer<void>();
      await FFmpegKit.executeWithArgumentsAsync(
        args,
        (session) async {
          if (_mobileCompleter?.isCompleted == true) return;
          final returnCode = await session.getReturnCode();
          if (returnCode?.isValueSuccess() == true) {
            _mobileCompleter?.complete();
          } else {
            final failLog = await session.getOutput();
            _mobileCompleter?.completeError(
              Exception(
                "FFmpeg encoding failed (code $returnCode).\nLog:\n$failLog",
              ),
            );
          }
        },
        (log) {},
        (statistics) {
          final progress = progressFraction(
            statistics.getTime() / 1000.0,
            totalDuration,
          );
          if (progress != null) onProgress(progress);
        },
      );
      // A cancel may have arrived before the completer existed.
      if (_cancelRequested) cancelExport();
      try {
        await _mobileCompleter!.future;
      } finally {
        _mobileCompleter = null;
      }
    }
  }

  /// Stops the running export. Also works before encoding has started:
  /// [exportVideo] then throws [CancelledException] instead of starting.
  void cancelExport() {
    _cancelRequested = true;
    if (isWindows) {
      _activeProcess?.kill();
    } else {
      FFmpegKit.cancel();
      if (_mobileCompleter != null && !_mobileCompleter!.isCompleted) {
        _mobileCompleter!.completeError(CancelledException());
      }
    }
  }

  // ─── Temp File Cleanup ──────────────────────────────────────────

  /// Cleans up orphaned temporary files from previous sessions.
  /// Call this on app startup.
  static Future<void> cleanupTempFiles() async {
    try {
      final tempDir = await getTemporaryDirectory();
      final dir = Directory(tempDir.path);
      if (!await dir.exists()) return;

      final patterns = [
        RegExp(r'^temp_modified_\d+\.ass$'),
        RegExp(r'^temp_export\.ass$'),
        RegExp(r'^preview_temp\.ass$'),
        RegExp(r'^preview_bars\.glsl$'),
        RegExp(r'^ass_style_preview_\d+\.(ass|png)$'),
        RegExp(r'^yuukilyrics_waveform_\d+\.pcm$'),
        RegExp(r'_hardsub(\.tmp\.\d+)?\.mp4$'),
        RegExp(r'^yuukilyrics_\d+\.mp4$'),
      ];

      await for (final entity in dir.list()) {
        if (entity is File) {
          final name = p.basename(entity.path);
          for (final pattern in patterns) {
            if (pattern.hasMatch(name)) {
              try {
                await entity.delete();
                debugPrint('Cleaned up temp file: $name');
              } catch (_) {}
              break;
            }
          }
        }
      }
    } catch (e) {
      debugPrint('Temp cleanup error: $e');
    }
  }
}
