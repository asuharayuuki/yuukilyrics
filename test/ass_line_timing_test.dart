import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yuukilyrics/models/lyric_ast.dart';
import 'package:yuukilyrics/parser/lrc_parser.dart';
import 'package:yuukilyrics/screens/ass_export_screen.dart';
import 'package:yuukilyrics/services/ass_exporter.dart';
import 'package:yuukilyrics/services/font_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<List<String>> export(String lyrics) async {
    final ass = await AssExporter.generateAss(
      LyricDocument(
        lines: [
          for (final line in lyrics.split('\n')) LrcParser.parseLine(line),
        ],
      ),
      AssExportSettings(
        fontName: FontService.bundledFontFamily,
        isBold: true,
        singerColors: const [],
        showSingerPrefixesInAss: false,
        sungTextColor: const AssColorValue.solid(Color(0xFF012595)),
        sungOutlineColor: const AssColorValue.solid(Color(0xFFFFFFFF)),
        sungDecorationColor: const AssColorValue.solid(Color(0xFFE1E196)),
        unsungTextColor: const AssColorValue.solid(Color(0xFFEBEBEB)),
        unsungOutlineColor: const AssColorValue.solid(Color(0xFF000000)),
        unsungDecorationColor: const AssColorValue.solid(Color(0xFFE1E196)),
        fontSize: 85,
        pagingMode: AssPagingMode.auto2Lines,
        interludeThresholdSeconds: 100,
        horizontalMargin: 50,
        outlineWidth: 2,
        blurLevel: 0,
        resolutionHeight: 1080,
      ),
    );
    return ass
        .split('\n')
        .map((line) => line.trimRight())
        .where((line) => line.startsWith('Dialogue'))
        .toList();
  }

  /// When the event of the character [text] disappears.
  String endOf(List<String> events, String text) =>
      events.firstWhere((line) => line.endsWith('}$text')).split(',')[2];

  test('a line timed only at its start lasts until the next one', () async {
    final events = await export('[00:10:00]あいうえおかきくけこ\n[00:14:00]さ');
    expect(endOf(events, 'あ'), '0:00:14.20');
    expect(endOf(events, 'さ'), '0:00:16.20');
  });

  test('an unclosed line does not stretch over an interlude', () async {
    final events = await export('[00:10:00]あいうえおかきくけこ\n[01:00:00]さ');
    expect(endOf(events, 'あ'), '0:00:15.20');
  });

  test('a last key-up without a time does not remove the line', () async {
    final events = await export('[1|00:10:00]あ[1|00:11:00]い[10]');
    expect(endOf(events, 'い'), '0:00:13.20');
  });

  test('a closed line keeps its end', () async {
    final typed = await export('[1|00:10:00]あ[10|00:11:00]」\n[1|00:20:00]い');
    expect(endOf(typed, 'あ'), '0:00:11.20');
    final plain = await export('[00:10:00]か[00:11:00]、\n[00:20:00]い');
    expect(endOf(plain, 'か'), '0:00:11.20');
  });

  test(
    'untimed text after a ruby does not end it before its last check',
    () async {
      for (final prefix in ['', '[1|00:01:00]${'長い歌詞の行' * 6}']) {
        final events = await export(
          '$prefix{夢|[2|00:10:00]ゆ[00:10:90]め}、、、'
          '[1|00:11:00]あ[10|00:12:00]',
        );
        for (final event in events) {
          for (final match in RegExp(r'\\t\((\d+),(\d+),').allMatches(event)) {
            final start = int.parse(match[1]!);
            final end = int.parse(match[2]!);
            // An instant step is written with its end 1 ms before its start.
            expect(end, greaterThanOrEqualTo(start - 1), reason: event);
          }
        }
      }
    },
  );

  test('a ruby without a reading is sung as its base', () async {
    for (final last in [
      '{火|[1|00:11:00]}',
      '{火|[2|00:10:50][00:11:00]}',
      '{花火|[1|00:10:50]＋[1|00:11:00]}',
      '{花火|[1|00:10:50]はな＋[1|00:11:00]}',
    ]) {
      final events = await export('[1|00:10:00]花$last');
      expect(endOf(events, '火'), '0:00:13.20', reason: last);
    }
    final closed = await export('[1|00:10:00]花{火|[1|00:11:00]}[10|00:12:00]');
    expect(endOf(closed, '火'), '0:00:12.20');
    final read = await export('[1|00:10:00]花{火|[1|00:11:00]び}[10|00:12:00]');
    expect(endOf(read, '火'), '0:00:12.20');
  });

  test('each check of a ruby without a reading sings its share', () async {
    final events = await export('{火|[2|00:10:00][00:11:00]}[10|00:12:00]');
    // Shown from 7 s on: half until 11 s, the rest until 12 s.
    final sweep = events.lastWhere((line) => line.endsWith('}火'));
    final wipes = [
      for (final match in RegExp(
        r'\\t\((\d+),(\d+),\\clip\([\d.]+,[\d.]+,([\d.]+),',
      ).allMatches(sweep))
        if (int.parse(match[2]!) - int.parse(match[1]!) > 1)
          (int.parse(match[2]!), double.parse(match[3]!)),
    ];
    expect(wipes.map((wipe) => wipe.$1), [4000, 5000]);
    expect(wipes.first.$2, closeTo(960, 1));
    expect(wipes.last.$2, greaterThan(990));
  });

  test('a joined character without a reading waits for its check', () async {
    final events = await export(
      '{永遠|[2|00:10:00]と[00:11:00]わ＋[1|00:12:00]}[10|00:13:00]',
    );
    expect(endOf(events, '遠'), '0:00:13.20');
    // Shown from 7 s on, and swept in three parts.
    final sweep = events.lastWhere((line) => line.endsWith('}遠'));
    final wipes = [
      for (final match in RegExp(
        r'\\t\((\d+),(\d+),\\clip\([\d.]+,[\d.]+,([\d.]+),',
      ).allMatches(sweep))
        if (int.parse(match[2]!) - int.parse(match[1]!) > 1)
          (int.parse(match[2]!), double.parse(match[3]!)),
    ];
    expect(wipes.map((wipe) => wipe.$1), [4000, 5000, 6000]);
    expect(wipes[1].$2, greaterThan(wipes[0].$2));
    expect(wipes[2].$2, greaterThan(wipes[1].$2));
  });
}
