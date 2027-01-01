import 'package:flutter/painting.dart' show Color;

import 'ass_export_settings.dart' show AssColorValue;
import 'font_library_asset.dart';
import 'project_font.dart';

enum SongInfoPosition {
  topLeft,
  topCenter,
  topRight,
  bottomLeft,
  bottomCenter,
  bottomRight;

  bool get isTop => index < bottomLeft.index;
  bool get isCentered => this == topCenter || this == bottomCenter;
  bool get isLeft => this == topLeft || this == bottomLeft;
}

/// A text that stays at one place of the screen, such as the song title.
/// Sizes are in pixels of a 1080p screen.
class SongInfoItem {
  /// May have several lines.
  String text;
  SongInfoPosition position;

  /// From the left or right edge; centered text ignores it.
  int horizontalMargin;

  /// From the top or bottom edge. Text that would cover another item at the
  /// same edge moves away from it.
  int verticalMargin;

  /// Null: from the start of the video.
  Duration? start;

  /// Null: until the end of the video.
  Duration? end;

  /// Null: the same fonts as the lyrics.
  FontFaceSelection? font;

  /// The font that was asked for but is not in the font library.
  ProjectFont? missingFont;
  int fontSize;
  bool isBold;
  bool isItalic;
  AssColorValue textColor;
  AssColorValue outlineColor;
  AssColorValue decorationColor;
  int outlineWidth;
  int decorationWidth;

  SongInfoItem({
    this.text = '',
    this.position = SongInfoPosition.topLeft,
    this.horizontalMargin = 40,
    this.verticalMargin = 30,
    this.start,
    this.end,
    this.font,
    this.missingFont,
    this.fontSize = 40,
    this.isBold = true,
    this.isItalic = false,
    this.textColor = const AssColorValue.solid(Color(0xFFFFFFFF)),
    this.outlineColor = const AssColorValue.solid(Color(0xFF000000)),
    this.decorationColor = const AssColorValue.solid(Color(0xFF96BFFF)),
    this.outlineWidth = 4,
    this.decorationWidth = 0,
  });

  SongInfoItem copy() => SongInfoItem(
    text: text,
    position: position,
    horizontalMargin: horizontalMargin,
    verticalMargin: verticalMargin,
    start: start,
    end: end,
    font: font,
    missingFont: missingFont,
    fontSize: fontSize,
    isBold: isBold,
    isItalic: isItalic,
    textColor: textColor,
    outlineColor: outlineColor,
    decorationColor: decorationColor,
    outlineWidth: outlineWidth,
    decorationWidth: decorationWidth,
  );

  bool get hasValidTimes => end == null || end! > (start ?? Duration.zero);

  /// Whether both are on the screen at some moment.
  bool overlaps(SongInfoItem other) =>
      (end == null || end! > (other.start ?? Duration.zero)) &&
      (other.end == null || other.end! > (start ?? Duration.zero));
}
