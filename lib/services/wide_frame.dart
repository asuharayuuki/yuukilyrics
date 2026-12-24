import 'dart:math' as math;

/// The 16:9 frame that every video is previewed and exported in. Pictures of
/// another shape are centered in it with black bars.
class WideFrame {
  const WideFrame._();

  static const aspect = 16 / 9;

  /// Sizes that are 16:9 up to rounding, such as 854x480 and 1366x768.
  static bool matches(double pictureAspect) =>
      (pictureAspect / aspect - 1).abs() < 0.003;

  /// The size of the exported video for a picture displayed at [width] x
  /// [height]. Mirrors FfmpegService.frameFilter.
  static ({int width, int height}) exportSize(int width, int height) {
    int even(num value) => value ~/ 2 * 2;
    int evenUp(num value) => (value / 2).ceil() * 2;
    final w = even(width);
    final h = even(height);
    if (w <= 0 || h <= 0 || matches(w / h)) return (width: w, height: h);
    final scale = math.min(
      1.0,
      math.max(math.max(w, h), 1920) / math.max(w, h * aspect),
    );
    final innerWidth = even(w * scale);
    final innerHeight = even(h * scale);
    return (
      width: evenUp(math.max(innerWidth, innerHeight * aspect)),
      height: evenUp(math.max(innerHeight, innerWidth / aspect)),
    );
  }

  /// Name of the shader pass, by which mpv reports whether it runs.
  static const shaderName = 'yuukilyrics 16:9 bars';

  /// An mpv user shader that shrinks the picture inside a frame stretched to
  /// 16:9, so that it regains its own shape between black bars. mpv draws
  /// the subtitles afterwards, over the whole frame.
  ///
  /// The mobile and desktop builds of libmpv in use come without FFmpeg's
  /// `pad` filter, so the bars cannot be made there.
  static String barsShader(double pictureAspect) {
    final isNarrow = pictureAspect < aspect;
    final x = isNarrow ? aspect / pictureAspect : 1.0;
    final y = isNarrow ? 1.0 : pictureAspect / aspect;
    return '''
//!HOOK MAIN
//!BIND HOOKED
//!DESC $shaderName
vec4 hook() {
    vec2 scale = vec2(${x.toStringAsFixed(6)}, ${y.toStringAsFixed(6)});
    vec2 pos = (HOOKED_pos - vec2(0.5)) * scale + vec2(0.5);
    vec2 inside = step(vec2(0.0), pos) * step(pos, vec2(1.0));
    return mix(vec4(0.0, 0.0, 0.0, 1.0), HOOKED_tex(pos), inside.x * inside.y);
}
''';
  }
}
