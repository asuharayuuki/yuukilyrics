import 'dart:io';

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
}
