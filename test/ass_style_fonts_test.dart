import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yuukilyrics/models/ass_export_settings.dart';
import 'package:yuukilyrics/parser/lrc_parser.dart';
import 'package:yuukilyrics/services/ass_exporter.dart';
import 'package:yuukilyrics/services/font_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // libass skips an event whose font it cannot find, even a drawing, and on
  // Android it only knows the fonts the app gives it for the lyrics.
  testWidgets('every style uses the font of the lyrics', (tester) async {
    await tester.runAsync(() async {
      final directory = await Directory.systemTemp.createTemp('style_fonts');
      addTearDown(() => directory.delete(recursive: true));
      final icon = File('${directory.path}/A.png');
      await icon.writeAsBytes(await _redSquare());

      final ass = await AssExporter.generateAss(
        LrcParser.parseDocument('A[1|00:05:00]あ[1]い[10|00:07:00]'),
        _settings(iconPath: icon.path),
      );

      expect(ass, contains(',SingerAvatar,,'));
      expect(ass, contains(',CountdownVector,,'));
      final fonts = {
        for (final match in RegExp(
          r'^Style: ([^,]+),([^,]+),',
          multiLine: true,
        ).allMatches(ass))
          match[1]: match[2],
      };
      expect(fonts.keys, containsAll(['SingerAvatar', 'CountdownVector']));
      expect(fonts.values.toSet(), {FontService.bundledFontFamily});
    });
  });
}

Future<List<int>> _redSquare() async {
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawRect(
    const Rect.fromLTWH(0, 0, 8, 8),
    Paint()..color = const Color(0xFFFF0000),
  );
  final image = await recorder.endRecording().toImage(8, 8);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  return data!.buffer.asUint8List();
}

AssExportSettings _settings({required String iconPath}) {
  final white = AssColorValue.solid(Colors.white);
  final black = AssColorValue.solid(Colors.black);
  return AssExportSettings(
    fontName: FontService.bundledFontFamily,
    isBold: true,
    singerColors: [
      SingerColorInfo(
        prefix: 'A',
        sungTextColor: white,
        sungOutlineColor: black,
        sungDecorationColor: white,
        unsungTextColor: white,
        unsungOutlineColor: black,
        unsungDecorationColor: white,
      ),
    ],
    showSingerPrefixesInAss: false,
    sungTextColor: white,
    sungOutlineColor: black,
    sungDecorationColor: white,
    unsungTextColor: white,
    unsungOutlineColor: black,
    unsungDecorationColor: white,
    fontSize: 85,
    pagingMode: AssPagingMode.auto2Lines,
    interludeThresholdSeconds: 10,
    horizontalMargin: 100,
    outlineWidth: 10,
    blurLevel: 0,
    resolutionHeight: 1080,
    singerAvatarPaths: {'A': iconPath},
  );
}
