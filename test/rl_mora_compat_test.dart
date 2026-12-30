import 'package:flutter_test/flutter_test.dart';
import 'package:yuukilyrics/models/lyric_ast.dart';
import 'package:yuukilyrics/services/lyrics_state_service.dart';
import 'package:yuukilyrics/services/morae.dart';

/// Records one timestamp per slot (1 s, 2 s, ...) and returns the raw text
/// after each. The default -230 ms offset makes 1 s read as 00:00:77.
List<String> _tagAll(String lrc, {int? limit}) {
  final state = LyricsStateService()..loadLrcText(lrc);
  addTearDown(state.dispose);
  state.startTagging();
  final steps = <String>[];
  for (var i = 0; state.activeCursor != null && i < (limit ?? 16); i++) {
    state.recordTimestamp(Duration(seconds: i + 1));
    steps.add(state.rawText);
  }
  return steps;
}

void main() {
  group('splitMorae matches RhythmicaLyrics SakuraYomiBunkai', () {
    final cases = {
      'きょう': ['きょ', 'う'],
      'とうきょう': ['と', 'う', 'きょ', 'う'],
      'ちゃっ': ['ちゃっ'],
      'くゎ': ['くゎ'],
      'いっヶ': ['いっヶ'],
      'らーめん': ['らー', 'め', 'ん'],
      'ろ’': ['ろ’'],
      // Not joined by RhythmicaLyrics.
      'か゛': ['か', '゛'],
      // Joining only follows a full-width character.
      'aー': ['a', 'ー'],
      'ｷｮ': ['ｷ', 'ｮ'],
    };
    cases.forEach((reading, morae) {
      test(reading, () => expect(splitMorae(reading), morae));
    });
  });

  group('timing ruby morae', () {
    test('the second check of きょう times う, not ょう', () {
      expect(_tagAll('{今日|[2]きょう}').last, '{今日|[2|00:00:77]きょ[00:01:77]う}');
    });

    test('each check of とうきょう lands on its own mora', () {
      expect(
        _tagAll('{東京|[4]とうきょう}').last,
        '{東京|[4|00:00:77]と[00:01:77]う[00:02:77]きょ[00:03:77]う}',
      );
    });

    test('a reading timed by character in an old file is corrected', () {
      final state = LyricsStateService()
        ..loadLrcText('{今日|[2|00:00:50]き[00:01:00]ょう}');
      addTearDown(state.dispose);
      state.setActiveCursorByTap(0, 0, 1);
      state.recordTimestamp(const Duration(seconds: 2));
      expect(state.rawText, '{今日|[2|00:00:50]きょ[00:01:77]う}');
    });
  });

  group('no trailing [] placeholders in saved text', () {
    test('a partly timed multi-check word', () {
      final steps = _tagAll('[3]Hello');
      expect(steps, everyElement(isNot(contains('[]'))));
      // The checks belong to the first character, as in RhythmicaLyrics.
      expect(steps[1], '{H|[3|00:00:77][00:01:77]}ello');
      expect(steps.last, '{H|[3|00:00:77][00:01:77][00:02:77]}ello');
    });

    test('a partly timed ruby', () {
      final steps = _tagAll('{漢字|[3]かんじ}', limit: 2);
      expect(steps.last, '{漢字|[3|00:00:77]か[00:01:77]んじ}');
    });

    test('no placeholder is written before a timed mora either', () {
      // RhythmicaLyrics has no marker for a skipped check: its later times
      // are one ordered list. A placeholder would be read as ruby text.
      final ruby = LyricRuby(
        baseText: '漢字',
        rubyNodes: [
          LyricTimeTag(type: 3, time: ''),
          LyricText('か'),
          LyricTimeTag(time: '00:01:00'),
          LyricText('ん'),
          LyricTimeTag(time: ''),
          LyricText('じ'),
        ],
      );
      expect(ruby.toLrcString(), '{漢字|[3]か[00:01:00]んじ}');
    });

    test('a later check cannot be timed while an earlier one is not', () {
      final state = LyricsStateService()..loadLrcText('{漢字|[3]かんじ}');
      addTearDown(state.dispose);
      state.setActiveCursorByTap(0, 0, 2);
      expect(state.activeCursor?.slotIndex, 1);
      state.recordTimestamp(const Duration(seconds: 2));
      expect(state.rawText, '{漢字|[3]か[00:01:77]んじ}');
      expect(state.activeCursor?.slotIndex, 2);
    });

    test('trailing placeholders are dropped', () {
      final ruby = LyricRuby(
        baseText: '漢字',
        rubyNodes: [
          LyricTimeTag(type: 3, time: '00:01:00'),
          LyricText('か'),
          LyricTimeTag(time: ''),
          LyricText('ん'),
          LyricTimeTag(time: ''),
          LyricText('じ'),
        ],
      );
      expect(ruby.toLrcString(), '{漢字|[3|00:01:00]かんじ}');
    });
  });

  test('splitting a ruby node keeps morae whole', () {
    final state = LyricsStateService()..loadLrcText('{東京|とうきょう}');
    addTearDown(state.dispose);
    state.setSelection(0, 0);
    state.splitSelectedNode();
    final rubies = state.document!.lines.single.nodes.whereType<LyricRuby>();
    expect(
      rubies.map(
        (ruby) =>
            '${ruby.baseText}:'
            '${ruby.rubyNodes.whereType<LyricText>().map((t) => t.text).join()}',
      ),
      ['東:とう', '京:きょう'],
    );
  });

  group('splitting a ruby node keeps its checks', () {
    for (final (source, expected) in [
      ('{今日|[2]きょう}', '{今|[1]きょ}{日|[1]う}'),
      ('{東京|[4]とうきょう}', '{東|[2]とう}{京|[2]きょう}'),
      ('{今日|[2|00:01:00]きょう}', '{今|[1|00:01:00]きょ}{日|[1]う}'),
      ('{今日|[2|00:01:00]きょ[00:02:00]う}', '{今|[1|00:01:00]きょ}{日|[1|00:02:00]う}'),
      ('{今日|きょう}', '{今|きょ}{日|う}'),
    ]) {
      test(source, () {
        final state = LyricsStateService()..loadLrcText(source);
        addTearDown(state.dispose);
        state.setSelection(0, 0);
        state.splitSelectedNode();
        expect(state.rawText, expected);
      });
    }
  });
}
