import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yuukilyrics/models/lyric_ast.dart';
import 'package:yuukilyrics/screens/ass_export_screen.dart';
import 'package:yuukilyrics/services/ass_exporter.dart';
import 'package:yuukilyrics/services/font_service.dart';

AssExportSettings _settings(List<SingerColorInfo> singers) => AssExportSettings(
  fontName: FontService.bundledFontFamily,
  isBold: true,
  singerColors: singers,
  showSingerPrefixesInAss: false,
  sungTextColor: const AssColorValue.solid(Color(0xFF0000AF)),
  sungOutlineColor: const AssColorValue.solid(Color(0xFFFFFFFF)),
  sungDecorationColor: const AssColorValue.solid(Color(0xFFFFE196)),
  unsungTextColor: const AssColorValue.solid(Color(0xFFFFFFFF)),
  unsungOutlineColor: const AssColorValue.solid(Color(0xFF000000)),
  unsungDecorationColor: const AssColorValue.solid(Color(0xFF96BFFF)),
  fontSize: 85,
  pagingMode: AssPagingMode.auto2Lines,
  interludeThresholdSeconds: 10,
  horizontalMargin: 100,
  outlineWidth: 10,
  blurLevel: 0,
  resolutionHeight: 1080,
);

SingerColorInfo _singer(String prefix, int sungText) => SingerColorInfo(
  prefix: prefix,
  sungTextColor: AssColorValue.solid(Color(sungText)),
  sungOutlineColor: const AssColorValue.solid(Color(0xFFFFFFFF)),
  sungDecorationColor: const AssColorValue.solid(Color(0xFFFFE196)),
  unsungTextColor: const AssColorValue.solid(Color(0xFFFFFFFF)),
  unsungOutlineColor: const AssColorValue.solid(Color(0xFF000000)),
  unsungDecorationColor: const AssColorValue.solid(Color(0xFF96BFFF)),
);

LyricDocument _line(String text) => LyricDocument(
  lines: [
    LyricLine(
      nodes: [
        LyricTimeTag(time: '00:01:00'),
        LyricText(text),
        LyricTimeTag(type: 10, time: '00:02:00'),
      ],
    ),
  ],
);

Iterable<String> _dialogues(String ass) =>
    ass.split('\n').where((line) => line.startsWith('Dialogue:'));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a singer name typed with spaces still matches its marker', () async {
    final ass = await AssExporter.generateAss(
      _line('Aあ'),
      _settings([_singer(' A ', 0xFF123456)]),
    );
    // The singer's sung color is used, and the marker is not drawn.
    expect(ass, contains('&H00563412&'));
    expect(_dialogues(ass).where((line) => line.endsWith('A')), isEmpty);
  });

  test('a singer name of only spaces is not a marker', () async {
    final ass = await AssExporter.generateAss(
      _line('a b'),
      _settings([_singer(' ', 0xFF123456)]),
    );
    expect(ass, isNot(contains('&H00563412&')));
  });

  test('of two singers with the same name, the first one wins', () async {
    final ass = await AssExporter.generateAss(
      _line('Aあ'),
      _settings([_singer('A', 0xFF123456), _singer('A', 0xFF654321)]),
    );
    expect(ass, contains('&H00563412&'));
    expect(ass, isNot(contains('&H00214365&')));
  });

  test('a line without any time is not drawn', () async {
    final document = LyricDocument(
      lines: [
        LyricLine(nodes: [LyricText('題')]),
        ..._line('あ').lines,
      ],
    );
    final ass = await AssExporter.generateAss(document, _settings([]));
    expect(_dialogues(ass).where((line) => line.endsWith('題')), isEmpty);
    expect(_dialogues(ass).where((line) => line.endsWith('あ')), isNotEmpty);
  });
}
