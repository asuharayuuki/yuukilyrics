import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yuukilyrics/models/ass_export_settings.dart';
import 'package:yuukilyrics/parser/lrc_parser.dart';
import 'package:yuukilyrics/services/ass_exporter.dart';
import 'package:yuukilyrics/services/font_service.dart';

typedef _Layer = ({Color color, int transparency, List<Rect> rectangles});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<List<_Layer>> export(
    WidgetTester tester,
    void Function(Canvas canvas) paint,
  ) async => (await tester.runAsync(() async {
    final directory = await Directory.systemTemp.createTemp('icon_quality');
    addTearDown(() => directory.delete(recursive: true));
    final recorder = ui.PictureRecorder();
    paint(Canvas(recorder));
    final image = await recorder.endRecording().toImage(400, 400);
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    final icon = File('${directory.path}/A.png');
    await icon.writeAsBytes(png!.buffer.asUint8List());
    final ass = await AssExporter.generateAss(
      LrcParser.parseDocument('[1|00:05:00]あ[1]い[10|00:07:00]'),
      _settings(icon.path),
    );
    return [
      for (final match in RegExp(
        r',SingerAvatar,,.*?\\1c&H00(\w{2})(\w{2})(\w{2})&\\1a&H(\w{2})&\}(.*)',
      ).allMatches(ass))
        (
          color: Color.fromARGB(
            255,
            int.parse(match[3]!, radix: 16),
            int.parse(match[2]!, radix: 16),
            int.parse(match[1]!, radix: 16),
          ),
          transparency: int.parse(match[4]!, radix: 16),
          rectangles: [
            for (final cell in RegExp(
              r'm (\d+) (\d+) l \d+ \d+ (\d+) (\d+)',
            ).allMatches(match[5]!))
              Rect.fromLTRB(
                double.parse(cell[1]!),
                double.parse(cell[2]!),
                double.parse(cell[3]!),
                double.parse(cell[4]!),
              ),
          ],
        ),
    ];
  }))!;

  testWidgets('the edge of a round icon is smooth and keeps its color', (
    tester,
  ) async {
    final layers = await export(
      tester,
      (canvas) => canvas.drawCircle(
        const Offset(200, 200),
        200,
        Paint()..color = Colors.white,
      ),
    );
    for (final layer in layers) {
      expect(layer.color.computeLuminance(), greaterThan(0.9));
    }
    final edge = layers.where((layer) => layer.transparency > 0).toList();
    expect(edge.length, greaterThan(3));
    // Nothing opaque may lie under the edge.
    final body = layers.where((layer) => layer.transparency == 0);
    for (final cell in edge.expand((layer) => layer.rectangles)) {
      for (final rectangle in body.expand((layer) => layer.rectangles)) {
        expect(rectangle.overlaps(cell), isFalse);
      }
    }
  });

  testWidgets('no gap is left between two colors', (tester) async {
    final layers = await export(
      tester,
      (canvas) => canvas
        ..drawColor(Colors.white, BlendMode.src)
        ..drawRect(
          const Rect.fromLTWH(200, 0, 200, 400),
          Paint()..color = Colors.black,
        ),
    );
    expect(layers.first.color, isSameColorAs(Colors.white));
    expect(layers.last.color, isSameColorAs(Colors.black));
    // From light to dark, each color reaches under the next one.
    for (var index = 1; index < layers.length; index++) {
      expect(
        layers[index - 1].rectangles.single.right,
        greaterThan(layers[index].rectangles.single.left),
      );
    }
  });
}

AssExportSettings _settings(String iconPath) {
  final white = AssColorValue.solid(Colors.white);
  final black = AssColorValue.solid(Colors.black);
  return AssExportSettings(
    fontName: FontService.bundledFontFamily,
    isBold: true,
    singerColors: [],
    defaultSingerName: 'A',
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
