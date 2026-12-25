import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:yuukilyrics/services/ffmpeg_service.dart';

void main() {
  group('FfmpegProgressParser', () {
    test('reads time= from a single chunk', () {
      final parser = FfmpegProgressParser();
      expect(
        parser.feed('frame=  10 fps=0.0 time=00:00:05.50 bitrate=1k\r'),
        5.5,
      );
    });

    test('reads a time= token split across chunks', () {
      final parser = FfmpegProgressParser();
      expect(parser.feed('frame= 120 fps=30 ti'), isNull);
      expect(parser.feed('me=00:01:0'), isNull);
      expect(parser.feed('2.25 bitrate=900k\r'), 62.25);
    });

    test('reports the latest of several updates in one chunk', () {
      final parser = FfmpegProgressParser();
      expect(parser.feed('time=00:00:01.00 x\rtime=00:00:02.00 x\r'), 2.0);
    });

    test('ignores time=N/A', () {
      final parser = FfmpegProgressParser();
      expect(parser.feed('size=N/A time=N/A bitrate=N/A\r'), isNull);
    });
  });

  group('progressFraction', () {
    test('scales and clamps elapsed time', () {
      expect(FfmpegService.progressFraction(0.25, 0.5), 0.5);
      expect(FfmpegService.progressFraction(10, 5), 1.0);
    });

    test('returns null when the duration is unknown or zero', () {
      expect(FfmpegService.progressFraction(1, null), isNull);
      expect(FfmpegService.progressFraction(1, 0), isNull);
    });
  });

  test('parseTimestamp keeps fractional seconds', () {
    expect(FfmpegService.parseTimestamp('01', '02', '03.50'), 3723.5);
  });

  group('audioArgsFor', () {
    test('copies audio that MP4 holds and players support', () {
      for (final codec in ['aac', 'mp3', 'ac3', 'eac3', 'alac']) {
        expect(FfmpegService.audioArgsFor({codec}), ['-c:a', 'copy']);
      }
    });

    test('re-encodes other or unknown audio to AAC', () {
      for (final codecs in <Set<String>>[
        {'vorbis'},
        {'opus'},
        {'pcm_s16le'},
        {'aac', 'flac'},
        {},
      ]) {
        expect(FfmpegService.audioArgsFor(codecs), [
          '-c:a',
          'aac',
          '-b:a',
          '192k',
        ]);
      }
    });
  });

  group('frameFilter', () {
    // Runs the real filter where ffmpeg is installed.
    final hasFfmpeg = () {
      try {
        return Process.runSync('ffmpeg', ['-version']).exitCode == 0;
      } on ProcessException {
        return false;
      }
    }();

    String outputSize(String size) {
      final result = Process.runSync('ffmpeg', [
        '-hide_banner',
        ...['-f', 'lavfi', '-i', 'color=s=$size:d=0.1,format=yuv444p'],
        ...['-vf', FfmpegService.frameFilter],
        ...['-c:v', 'rawvideo', '-f', 'null', '-'],
      ]);
      expect(result.exitCode, 0, reason: '${result.stderr}');
      final output = '${result.stderr}'.split('Output #0').last;
      return RegExp(r'Video:.*? ([1-9]\d+x\d+)').firstMatch(output)![1]!;
    }

    test('keeps 16:9 and adds bars to other shapes', () {
      expect(
        {
          for (final size in [
            '1920x1080',
            '1366x768',
            '853x479',
            '640x480',
            '1080x1920',
            '2560x1080',
            '1080x1080',
            '1920x1088',
          ])
            size: outputSize(size),
        },
        {
          '1920x1080': '1920x1080',
          '1366x768': '1366x768',
          '853x479': '852x478',
          '640x480': '854x480',
          '1080x1920': '1920x1080',
          '2560x1080': '2560x1440',
          '1080x1080': '1920x1080',
          '1920x1088': '1920x1080',
        },
      );
    }, skip: hasFfmpeg ? false : 'ffmpeg is not installed');
  });

  test('displaySize applies the pixel shape and the rotation', () {
    expect(FfmpegService.displaySize(1920, 1080), (width: 1920, height: 1080));
    expect(FfmpegService.displaySize(1920, 1080, rotation: -90), (
      width: 1080,
      height: 1920,
    ));
    expect(FfmpegService.displaySize(720, 480, sampleAspectRatio: '32:27'), (
      width: 853,
      height: 480,
    ));
    expect(FfmpegService.displaySize(720, 480, sampleAspectRatio: '0:1'), (
      width: 720,
      height: 480,
    ));
  });

  test('escapeFilterPath escapes for the option and then for the graph', () {
    expect(
      FfmpegService.escapeFilterPath(r"C:\Users\O'Brien, J\t.ass"),
      r"C\\:\\\\Users\\\\O\\\'Brien\, J\\\\t.ass",
    );
    expect(
      FfmpegService.escapeFilterPath('/tmp/夢 100%/a.ass'),
      '/tmp/夢 100%/a.ass',
    );
  });

  test('the H.264 level fits the size and frame rate', () {
    expect(FfmpegService.avcLevelFor(1280, 720, 30), '4.1');
    expect(FfmpegService.avcLevelFor(1920, 1080, 30), '4.1');
    expect(FfmpegService.avcLevelFor(1920, 1080, 60), '4.2');
    expect(FfmpegService.avcLevelFor(3840, 2160, 30), '5.1');
    expect(FfmpegService.avcLevelFor(3840, 2160, 60), '5.2');
    expect(FfmpegService.qualityArgsFor('libx264'), isNot(contains('4.1')));
    expect(
      FfmpegService.qualityArgsFor('h264_mediacodec', avcLevel: '5.2'),
      contains('5.2'),
    );
  });

  test('parseFrameRate reads fractions', () {
    expect(FfmpegService.parseFrameRate('30000/1001'), closeTo(29.97, 0.01));
    expect(FfmpegService.parseFrameRate('60'), 60);
    for (final source in [null, '', '0/0', 'N/A']) {
      expect(FfmpegService.parseFrameRate(source), isNull);
    }
  });

  group('encodeWithFallback', () {
    Future<List<String>> encoders({
      required bool isHardware,
      required Object error,
    }) async {
      final used = <String>[];
      try {
        await FfmpegService.encodeWithFallback(
          (encoder: 'first', isHardware: isHardware),
          encode: (encoder) async {
            used.add(encoder);
            if (encoder == 'first') throw error;
          },
          detectSoftware: () async => 'libx264',
        );
      } catch (caught) {
        expect(caught, same(error));
        used.add('failed');
      }
      return used;
    }

    test('uses software after a hardware encoder failed', () async {
      expect(await encoders(isHardware: true, error: Exception()), [
        'first',
        'libx264',
      ]);
    });

    test('does not repeat a software or cancelled encode', () async {
      expect(await encoders(isHardware: false, error: Exception()), [
        'first',
        'failed',
      ]);
      expect(await encoders(isHardware: true, error: CancelledException()), [
        'first',
        'failed',
      ]);
    });
  });
}
