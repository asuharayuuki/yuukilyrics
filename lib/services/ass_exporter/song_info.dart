part of '../ass_exporter.dart';

// Fixed texts such as the song title and the artist.

/// Later than the end of any video; the exporter does not know how long the
/// video is.
const _endOfVideo = Duration(hours: 9, minutes: 59, seconds: 59);

/// Room between two items, and between the lines of one, in font sizes.
const _songInfoGap = 0.2;

Future<void> _writeSongInfo(
  StringBuffer sb,
  List<SongInfoItem> items,
  AssExportSettings settings, {
  required double scale,
  required OpenTypeFontFace lyricFont,
  required OpenTypeFontFace? latinFont,
}) async {
  final playResX = AssExporter.getPlayResX(settings).toDouble();
  final playResY = AssExporter.getPlayResY(settings).toDouble();
  final texts = <_SongInfoText>[];
  for (final item in items) {
    final font = item.font;
    texts.add(
      font == null
          ? _SongInfoText(
              item,
              scale: scale,
              font: lyricFont,
              fontName: settings.fontName,
              latinFont: latinFont,
            )
          : _SongInfoText(
              item,
              scale: scale,
              font: await FontService().loadSelectedFace(
                fontFilePath: font.path,
                faceIndex: font.faceIndex,
              ),
            ),
    );
  }

  // Each edge is filled from the top down or from the bottom up, so that the
  // items of an edge keep their order on the screen.
  final placed = <_SongInfoText>[];
  for (final text in [
    ...texts.where((text) => text.item.position.isTop),
    ...texts.reversed.where((text) => !text.item.position.isTop),
  ]) {
    text.place(playResX, placed);
    placed.add(text);
    text.write(sb, playResX, playResY);
  }
}

class _SongInfoText {
  final SongInfoItem item;
  final OpenTypeFontFace font;
  final OpenTypeFontFace? latinFont;
  final String fontName;
  final double fontSize;
  final double outlineWidth;
  final double decorationWidth;
  final double horizontalMargin;
  final double verticalMargin;
  final List<String> lines;

  /// Draws the letters in the same fonts as the lyrics.
  final _AssTextMetrics _metrics;
  late final double width = lines.map(_widthOf).reduce(max);
  late final double _lineHeight =
      fontSize * (1 + _songInfoGap) + outlineWidth * 2;
  late final double height =
      _lineHeight * lines.length - fontSize * _songInfoGap;
  double left = 0;

  /// From the top or the bottom edge, whichever the item belongs to.
  double distance = 0;

  _SongInfoText(
    this.item, {
    required double scale,
    required this.font,
    this.latinFont,
    String? fontName,
  }) : fontName =
           fontName ??
           (item.font?.path == null
               ? font.info.assFontName
               : font.info.assFaceName),
       fontSize = item.fontSize * scale,
       outlineWidth = item.outlineWidth * scale,
       decorationWidth = item.decorationWidth * scale,
       horizontalMargin = item.horizontalMargin * scale,
       verticalMargin = item.verticalMargin * scale,
       lines = [
         for (final line in item.text.trim().split(RegExp(r'\r\n|\r|\n')))
           line.replaceAll('\t', ' ').trim(),
       ],
       _metrics = _AssTextMetrics(
         fontFace: font,
         latinFontFace: latinFont,
         baseFontSize: item.fontSize * scale,
         baseOutlineWidth: item.outlineWidth * scale,
         baseLayoutEdgeWidth: item.outlineWidth * scale * 2,
         // There is no ruby.
         rubyFontSize: -1,
         rubyOutlineWidth: 0,
         rubyLayoutEdgeWidth: 0,
       );

  double _widthOf(String line) {
    var width = outlineWidth * 2;
    for (final char in line.characters) {
      final face = _metrics._faceFor(char);
      for (final rune in char.runes) {
        width +=
            face.metricsForCodePoint(rune).advanceWidth *
            fontSize /
            face.unitsPerEm;
      }
    }
    return width;
  }

  /// Keeps to the margins, but moves away from the edge until it covers none
  /// of the texts [placed] before.
  void place(double playResX, List<_SongInfoText> placed) {
    final position = item.position;
    left = position.isCentered
        ? (playResX - width) / 2
        : position.isLeft
        ? horizontalMargin
        : playResX - horizontalMargin - width;
    distance = verticalMargin;
    final neighbors = [
      for (final other in placed)
        if (other.item.position.isTop == position.isTop &&
            other.item.overlaps(item) &&
            other.left < left + width &&
            left < other.left + other.width)
          other,
    ]..sort((a, b) => a.distance.compareTo(b.distance));
    for (final other in neighbors) {
      if (distance < other.distance + other.height &&
          other.distance < distance + height) {
        distance = other.distance + other.height + fontSize * _songInfoGap;
      }
    }
  }

  void write(StringBuffer sb, double playResX, double playResY) {
    final position = item.position;
    final top = position.isTop ? distance : playResY - distance - height;
    final (alignment, x) = position.isCentered
        ? (5, playResX / 2)
        : position.isLeft
        ? (4, left + outlineWidth)
        : (6, left + width - outlineWidth);
    for (final (index, line) in lines.indexed) {
      if (line.isEmpty) continue;
      _writeLine(
        sb,
        line,
        top: top + _lineHeight * index,
        position: (double y) =>
            '\\an$alignment\\q2'
            '\\pos(${x.toStringAsFixed(1)},${y.toStringAsFixed(1)})',
      );
    }
  }

  void _writeLine(
    StringBuffer sb,
    String line, {
    required double top,
    required String Function(double y) position,
  }) {
    // Runs of the same font. The tallest one decides where libass puts the
    // baseline of the line.
    final text = StringBuffer();
    OpenTypeFontFace? current;
    var ascent = 0.0;
    var descent = 0.0;
    for (final char in line.characters) {
      final face = _metrics._faceFor(char);
      if (face != current) {
        current = face;
        ascent = max(ascent, face.assAscent / face.unitsPerEm);
        descent = max(descent, face.assDescent / face.unitsPerEm);
        final name = face == font ? fontName : face.info.assFaceName;
        text.write(
          '{\\fn${name.replaceAll(RegExp(r'[\\{}\r\n]'), '')}'
          '\\fs${_formatAssNumber(_metrics.assFontSize(fontSize, face))}}',
        );
      }
      text.write(_escapeAssText(char));
    }
    final singleFontCenter = _metrics.assCenterYForDrawBottom(
      top + fontSize + outlineWidth * 2,
      fontSize,
    );
    final baseline =
        singleFontCenter + _AssTextMetrics._baselineFromCenter(font, fontSize);
    final style =
        '${position(baseline - fontSize * (ascent - descent) / 2)}'
        '\\b${item.isBold ? 1 : 0}\\i${item.isItalic ? 1 : 0}$_fade';
    final centerY = top + outlineWidth + fontSize / 2;

    void writeLayer(
      int layer,
      AssColorValue fill,
      AssColorValue border, {
      required double borderWidth,
      double blur = 0,
    }) {
      final range = _n3GradientRange(
        centerY: centerY,
        fontSize: fontSize,
        outlineWidth: outlineWidth,
      );
      final isGradient = fill.isGradient || border.isGradient;
      for (final band in _gradientBands(
        clipTop: centerY - fontSize * 1.5,
        clipBottom: centerY + fontSize * 1.5,
        gradientTop: range.$1,
        gradientBottom: range.$2,
        enabled: isGradient,
        smooth:
            blur > 0 ||
            fill.mode == AssColorMode.gradient ||
            border.mode == AssColorMode.gradient,
        breakpoints: {
          for (final stop in [...fill.effectiveStops, ...border.effectiveStops])
            stop.position,
        },
      )) {
        String color(AssColorValue value) => _colorToAss(
          _blurredColorAt(value, band.position, blur / (range.$2 - range.$1)),
        );
        final clip = isGradient
            ? '\\clip(0,${band.top.toStringAsFixed(1)},10000,${band.bottom.toStringAsFixed(1)})'
            : '';
        sb.writeln(
          'Dialogue: $layer,${_formatTime(item.start ?? Duration.zero)},${_formatTime(item.end ?? _endOfVideo)},SongInfo,,0,0,0,,'
          '{$style\\1c${color(fill)}\\3c${color(border)}'
          '\\bord${borderWidth.toStringAsFixed(1)}'
          '\\blur${blur.toStringAsFixed(1)}$clip}$text',
        );
      }
    }

    if (decorationWidth > 0) {
      writeLayer(
        0,
        item.decorationColor,
        item.decorationColor,
        borderWidth: outlineWidth + decorationWidth / 2,
        blur: decorationWidth,
      );
    }
    writeLayer(1, item.textColor, item.outlineColor, borderWidth: outlineWidth);
  }

  /// Text that comes or goes during the video does so softly.
  String get _fade {
    final start = item.start ?? Duration.zero;
    final end = item.end ?? _endOfVideo;
    final time = min(500, (end - start).inMilliseconds ~/ 2);
    final fadeIn = start > Duration.zero ? time : 0;
    final fadeOut = item.end == null ? 0 : time;
    return fadeIn + fadeOut == 0 ? '' : '\\fad($fadeIn,$fadeOut)';
  }
}

/// Keeps libass from reading [char] as the start of a tag or a line break.
String _escapeAssText(String char) => switch (char) {
  '{' || '}' => '\\$char',
  // The word joiner separates it from a following `N`, for example.
  '\\' => '\\\u2060',
  _ => char,
};
