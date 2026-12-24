import 'package:flutter_test/flutter_test.dart';
import 'package:yuukilyrics/services/wide_frame.dart';

void main() {
  test('only sizes that are 16:9 up to rounding count as 16:9', () {
    for (final (w, h) in [(1920, 1080), (854, 480), (1366, 768), (426, 240)]) {
      expect(WideFrame.matches(w / h), isTrue, reason: '${w}x$h');
    }
    for (final (w, h) in [
      (1080, 1080),
      (640, 480),
      (1920, 1088),
      (1360, 768),
    ]) {
      expect(WideFrame.matches(w / h), isFalse, reason: '${w}x$h');
    }
  });

  test('exportSize agrees with the FFmpeg filter', () {
    // The same sizes are checked against the filter in ffmpeg_progress_test.
    for (final (w, h, width, height) in [
      (1920, 1080, 1920, 1080),
      (1366, 768, 1366, 768),
      (853, 479, 852, 478),
      (640, 480, 854, 480),
      (1080, 1920, 1920, 1080),
      (2560, 1080, 2560, 1440),
      (1080, 1080, 1920, 1080),
      (1920, 1088, 1920, 1080),
    ]) {
      expect(WideFrame.exportSize(w, h), (width: width, height: height));
    }
  });

  test('the shader narrows a square picture and flattens a wide one', () {
    expect(WideFrame.barsShader(1), contains('vec2(1.777778, 1.000000)'));
    expect(WideFrame.barsShader(64 / 27), contains('vec2(1.000000, 1.333333)'));
    expect(
      WideFrame.barsShader(1),
      contains('//!DESC ${WideFrame.shaderName}'),
    );
  });
}
