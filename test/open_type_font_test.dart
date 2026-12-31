import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:yuukilyrics/services/open_type_font.dart';

void main() {
  test('ASS font name uses the family instead of a styled full name', () {
    const face = OpenTypeFontFaceInfo(
      index: 0,
      familyName: 'Noto Serif CJK JP',
      subfamilyName: 'Bold',
      fullName: 'Noto Serif CJK JP Bold',
      postScriptName: 'NotoSerifCJKjp-Bold',
      isPostScript: true,
    );

    expect(face.assFontName, 'Noto Serif CJK JP');
    expect(face.assFaceName, 'NotoSerifCJKjp-Bold');
  });

  test('a face without a PostScript name uses its existing family lookup', () {
    const face = OpenTypeFontFaceInfo(
      index: 0,
      familyName: 'Example Serif',
      subfamilyName: 'Regular',
      fullName: 'Example Serif Regular',
      postScriptName: '',
      isPostScript: true,
    );

    expect(face.assFaceName, 'Example Serif');
  });

  test('a TrueType face is named by its full name, as libass looks it up', () {
    const face = OpenTypeFontFaceInfo(
      index: 0,
      familyName: 'Example Gothic',
      subfamilyName: 'Bold',
      fullName: 'Example Gothic Bold',
      postScriptName: 'ExampleGothic-Bold',
    );
    expect(face.assFaceName, 'Example Gothic Bold');

    final bundled = OpenTypeFontFile.parse(
      File('assets/fonts/KosugiMaru-Regular.ttf').readAsBytesSync(),
    ).faceAt(0);
    expect(bundled.info.isPostScript, isFalse);
    expect(bundled.info.assFaceName, bundled.info.fullName);
  });

  group('the line box of libass', () {
    final bytes = File('assets/fonts/KosugiMaru-Regular.ttf').readAsBytesSync();

    OpenTypeFontFace withWindowsMetrics(int ascent, int descent) {
      final copy = Uint8List.fromList(bytes);
      final data = ByteData.sublistView(copy);
      for (var i = 0; i < data.getUint16(4); i++) {
        final record = 12 + i * 16;
        if (String.fromCharCodes(copy, record, record + 4) != 'OS/2') continue;
        final offset = data.getUint32(record + 8);
        data
          ..setInt16(offset + 74, ascent)
          ..setInt16(offset + 76, descent);
      }
      return OpenTypeFontFile.parse(copy).faceAt(0);
    }

    test('is made of the Windows metrics', () {
      final face = withWindowsMetrics(1700, 500);
      expect((face.assAscent, face.assDescent), (1700, 500));
      final original = OpenTypeFontFile.parse(bytes).faceAt(0);
      expect((face.ascent, face.descent), (original.ascent, original.descent));
    });

    test('falls back to hhea without them', () {
      final face = withWindowsMetrics(0, 0);
      expect((face.assAscent, face.assDescent), (face.ascent, face.descent));
    });
  });
}
