import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yuukilyrics/l10n/generated/app_localizations.dart';
import 'package:yuukilyrics/models/lyric_ast.dart';
import 'package:yuukilyrics/parser/lrc_parser.dart';
import 'package:yuukilyrics/services/color_preset_library_service.dart';
import 'package:yuukilyrics/services/lyrics_state_service.dart';
import 'package:yuukilyrics/services/media_player_service.dart';
import 'package:yuukilyrics/widgets/toolbar_area.dart';

LyricsStateService _select(String lyrics, [int rubyIndex = 0]) {
  final state = LyricsStateService()..loadLrcText(lyrics);
  addTearDown(state.dispose);
  final nodes = state.document!.lines.first.nodes;
  final rubies = [
    for (final (index, node) in nodes.indexed)
      if (node is LyricRuby) index,
  ];
  state.setSelection(0, rubies[rubyIndex]);
  return state;
}

Future<void> _pumpToolbar(WidgetTester tester, LyricsStateService state) async {
  final player = _FakeMediaPlayer();
  final presets = ColorPresetLibraryService();
  addTearDown(player.dispose);
  addTearDown(presets.dispose);
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: ToolbarArea(
          mediaPlayer: player,
          lyricsState: state,
          colorPresetLibrary: presets,
          pageState: ToolbarAreaPageState(),
        ),
      ),
    ),
  );
}

void main() {
  group('emptying a reading and typing it again', () {
    for (final (before, emptied, after) in [
      ('{漢|[2]かん}{字|[1]じ}', '[2]漢{字|[1]じ}', '{漢|[2]よみ}{字|[1]じ}'),
      // The text after it does not join the base.
      ('{私|[3]わたし}は', '[3]私は', '{私|[3]よみ}は'),
      ('[1]あ{私|[3]わたし}は', '[1]あ[3]私は', '[1]あ{私|[3]よみ}は'),
      (
        '{私|[3|00:01:00]わたし}[10|00:02:00]は',
        '[3|00:01:00]私[10|00:02:00]は',
        '{私|[3|00:01:00]よみ}[10|00:02:00]は',
      ),
      // Without a tag it joins the text around it.
      ('あ{私|わたし}は[1]い', 'あ私は[1]い', 'あ{私|よみ}は[1]い'),
      ('あ{私|わたし}', 'あ私', 'あ{私|よみ}'),
      (
        '{私|[3|00:01:00]わ[00:01:20]た[00:01:40]し}は',
        '{私|[3|00:01:00][00:01:20][00:01:40]}は',
        '{私|[3|00:01:00]よ[00:01:20]み[00:01:40]}は',
      ),
      ('{私達|[3]わたし＋[2]たち}は', '{私達|[3]＋[2]たち}は', '{私達|[3]よみ＋[2]たち}は'),
    ]) {
      test(before, () {
        final state = _select(before)..updateRubyText('');
        expect(state.rawText, emptied);
        state
          ..updateRubyText('y')
          ..updateRubyText('')
          ..updateRubyText('よみ');
        expect(state.rawText, after);
      });
    }
  });

  test('checks can be added while the reading is empty', () {
    final state = _select('あ{私|[2]わたし}は')
      ..updateRubyText('')
      ..addCursorToSelected()
      ..updateRubyText('わたし');
    expect(state.rawText, 'あ{私|[3]わたし}は');
  });

  test('a selected tag gives the reading to its own character', () {
    final state = LyricsStateService()..loadLrcText('[2]私は');
    addTearDown(state.dispose);
    state
      ..setSelection(0, 0)
      ..updateRubyText('わたし');
    expect(state.rawText, '{私|[2]わたし}は');
  });

  test('any detour while typing leads to the same lyrics', () {
    const parts = [
      'あ',
      'は',
      '[1]い',
      '[1|00:01:00]う',
      '[10|00:05:00]',
      '{君|[2]きみ}',
      '{空|そら}',
    ];
    const rubies = [
      '{私|[3]わたし}',
      '{私|わたし}',
      '{私|[3|00:01:00]わたし}',
      '{私|[3|00:01:00]わ[00:01:20]た[00:01:40]し}',
      '{私|[00:01:00]わたし}',
      '{私達|[3]わたし＋[2]たち}',
    ];
    const readings = ['', 'w', 'わ', 'わた', 'わたくし', 'あ'];
    final random = Random(7);
    String some() => [
      for (var i = random.nextInt(4); i > 0; i--)
        parts[random.nextInt(parts.length)],
    ].join();
    for (var round = 0; round < 1000; round++) {
      final before = some()
          .replaceAll('{', '')
          .replaceAll(RegExp(r'\|\D*\}'), '');
      final lyrics = before + rubies[random.nextInt(rubies.length)] + some();
      final state = _select(lyrics);
      final direct = _select(lyrics)..updateRubyText('わたくし');
      for (var i = random.nextInt(6); i > 0; i--) {
        state.updateRubyText(readings[random.nextInt(readings.length)]);
      }
      state.updateRubyText('わたくし');
      expect(state.rawText, direct.rawText, reason: lyrics);
    }
  });

  testWidgets('the reading field keeps the checks', (tester) async {
    final state = _select('あ{私|[3]わたし}は');
    await _pumpToolbar(tester, state);
    for (final reading in ['わた', 'わ', '', 'あ', 'あた', 'あたし']) {
      await tester.enterText(find.byType(TextField), reading);
      await tester.pump();
    }
    expect(state.rawText, 'あ{私|[3]あたし}は');
  });

  group('notation typed into a reading', () {
    for (final (typed, reading) in [
      ('か}き', 'かき'),
      ('か＋き', 'かき'),
      ('[1]か', 'か'),
      ('[10]か', 'か'),
      ('[1|00:01:00]か', 'か'),
      ('か[00:01:00]き', 'かき'),
      ('[[1]1]か', '[[1]1]か'),
      ('[1][2]か', 'か'),
      ('か[1]', 'か[1]'),
      ('か{|き', 'か{|き'),
    ]) {
      test(typed, () {
        for (final (source, prefix) in [('漢字', ''), ('[1]漢字', '[1]')]) {
          final state = LyricsStateService()..loadLrcText(source);
          addTearDown(state.dispose);
          final node = prefix.isEmpty ? 0 : 1;
          state
            ..setSelection(0, node, 0, node - 1, 1)
            ..updateRubyText(typed);
          expect(state.rawText, '{漢|$prefix$reading}字');
          final ruby = state.document!.lines.single.nodes.first as LyricRuby;
          expect(ruby.rubyNodes.whereType<LyricText>().single.text, reading);
        }
      });
    }

    test('never reaches the lyrics around it', () {
      final random = Random(3);
      const parts = ['か', '}', '{', '|', '＋', '[', ']', '1', '10', '00:01:02'];
      for (var round = 0; round < 3000; round++) {
        final typed = [
          for (var i = random.nextInt(9); i >= 0; i--)
            parts[random.nextInt(parts.length)],
        ].join();
        final state = _select('あ{漢|[2|00:01:00]か[00:01:50]ん}は')
          ..updateRubyText(typed);
        final nodes = state.document!.lines.single.nodes;
        expect(nodes, hasLength(3), reason: typed);
        final ruby = nodes[1] as LyricRuby;
        expect(ruby.baseText, '漢', reason: typed);
        expect(
          ruby.rubyNodes.whereType<LyricText>().map((n) => n.text).join(),
          LrcParser.plainReading(typed),
          reason: typed,
        );
        expect((nodes[2] as LyricText).text, 'は', reason: typed);
      }
    });
  });

  testWidgets('the reading field leaves out notation as it is typed', (
    tester,
  ) async {
    final state = _select('あ{漢|[1]かん}は');
    await _pumpToolbar(tester, state);
    await tester.tap(find.byType(TextField));
    await tester.pump();
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: 'か}ん',
        selection: TextSelection.collapsed(offset: 2),
      ),
    );
    await tester.pump();
    expect(state.rawText, 'あ{漢|[1]かん}は');
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.value,
      const TextEditingValue(
        text: 'かん',
        selection: TextSelection.collapsed(offset: 1),
      ),
    );
  });
}

class _FakeMediaPlayer extends ChangeNotifier implements MediaPlayerService {
  @override
  bool get isPlaying => false;

  @override
  double get rate => 1;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
