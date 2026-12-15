import 'package:flutter_test/flutter_test.dart';
import 'package:yuukilyrics/models/lyric_ast.dart';
import 'package:yuukilyrics/parser/lrc_parser.dart';
import 'package:yuukilyrics/services/lyrics_state_service.dart';

/// Records one timestamp per slot (1 s, 2 s, ...) and returns the final raw
/// text. The default -230 ms offset makes 1 s read as 00:00:77.
String _tagAll(LyricsStateService state) {
  state.startTagging();
  for (var i = 0; state.activeCursor != null && i < 16; i++) {
    state.recordTimestamp(Duration(seconds: i + 1));
  }
  return state.rawText;
}

void main() {
  // RhythmicaLyrics' *YOMIKARA gives every base character of `{base|...}`
  // its own cell and hands out the ＋-separated readings in order.
  group('joined ruby splits per character, as in RhythmicaLyrics', () {
    test('a Latin base keeps one check per joined unit', () {
      final line = LrcParser.parseLine('{AB|[1]え＋[1]び}');
      expect(line.nodes, hasLength(2));
      expect(line.nodes.whereType<LyricRuby>().map((r) => r.baseText), [
        'A',
        'B',
      ]);
      expect(line.toLrcString(), '{AB|[1]え＋[1]び}');

      final state = LyricsStateService()..loadLrcText('{AB|[1]え＋[1]び}');
      addTearDown(state.dispose);
      expect(_tagAll(state), '{AB|[1|00:00:77]え＋[1|00:01:77]び}');
    });

    test('merging two Latin rubies keeps both checks', () {
      final state = LyricsStateService()..loadLrcText('{A|[1]え}{B|[1]び}');
      addTearDown(state.dispose);
      state.setSelection(0, 0);
      state.mergeSelectedWithNext();
      expect(state.rawText, '{AB|[1]え＋[1]び}');
      expect(_tagAll(state), '{AB|[1|00:00:77]え＋[1|00:01:77]び}');
    });

    test('characters past the last reading get an empty one', () {
      final line = LrcParser.parseLine('{Love|[1]ら＋[1]ぶ}');
      expect(line.nodes.whereType<LyricRuby>().map((r) => r.baseText), [
        'L',
        'o',
        'v',
        'e',
      ]);
      // The form RhythmicaLyrics' *MADOZUMI writes for these cells.
      expect(line.toLrcString(), '{Love|[1]ら＋[1]ぶ＋＋}');
    });

    test('readings past the last character are dropped', () {
      expect(LrcParser.parseLine('{A|え＋び}').nodes, hasLength(1));
      expect(LrcParser.parseLine('{A|え＋び}').toLrcString(), '{A|え}');
      expect(
        LrcParser.parseLine('{AB|[1]え＋[1]び＋[1]ぶ}').toLrcString(),
        '{AB|[1]え＋[1]び}',
      );
    });
  });

  group('extra checks belong to one character', () {
    test('a spaced word does not pull the space into the ruby base', () {
      final state = LyricsStateService()..loadLrcText('[3]Hello world');
      addTearDown(state.dispose);
      state.startTagging();
      state.recordTimestamp(const Duration(seconds: 1));
      state.recordTimestamp(const Duration(seconds: 2));
      expect(state.rawText, '{H|[3|00:00:77][00:01:77]}ello world');
      state.recordTimestamp(const Duration(seconds: 3));
      expect(state.rawText, '{H|[3|00:00:77][00:01:77][00:02:77]}ello world');
    });

    test('joining a ruby with the following text takes one character', () {
      final state = LyricsStateService()..loadLrcText('{A|え}Bc d');
      addTearDown(state.dispose);
      state.setSelection(0, 0);
      state.mergeSelectedWithNext();
      expect(state.rawText, '{AB|え＋}c d');
    });
  });

  // tagkana and the regular expressions of *YOMIKARA decide what is a tag.
  group('time tags are read in RhythmicaLyrics shapes only', () {
    void expectText(String source) {
      final line = LrcParser.parseLine(source);
      expect(line.nodes, everyElement(isA<LyricText>()), reason: source);
      expect(line.toLrcString(), source);
    }

    test('a checked tag needs mm:ss:xx with colons', () {
      expectText('[1|00:01.50]あ');
      expectText('[1|00:01]あ');
    });

    test('other shapes are lyric text', () {
      for (final source in [
        '[0:01:00]あ',
        '[100:00:00]あ',
        '[00:01:500]あ',
        '[00:01.5]あ',
        '[]あ',
        '[1234]あ',
        '[100|00:01:00]あ',
      ]) {
        expectText(source);
      }
    });

    test('plain tags may use a dot or omit hundredths and are normalized', () {
      expect(LrcParser.parseLine('[00:01.50]あ').toLrcString(), '[00:01:50]あ');
      expect(LrcParser.parseLine('[00:01]あ').toLrcString(), '[00:01:00]あ');
      // Seconds are not range-checked; 75 s carries into a minute.
      expect(LrcParser.parseLine('[00:75:00]あ').toLrcString(), '[01:15:00]あ');
      expect(
        LrcParser.parseLine('[10|00:01:00]　[123]あ').toLrcString(),
        '[10|00:01:00]　[123]あ',
      );
    });

    test('adding a check to a dotted LRC tag writes a readable tag', () {
      final state = LyricsStateService()..loadLrcText('[00:01.50]あ');
      addTearDown(state.dispose);
      state.setSelection(0, 1, 0, 0);
      state.addCursorToSelected();
      expect(state.rawText, '[1|00:01:50]あ');
    });

    test('inside a ruby only mm:ss:xx is a time', () {
      final head = LrcParser.parseLine('{今|[00:01]いま}');
      expect(head.toLrcString(), '{今|[00:01]いま}');
      expect(
        (head.nodes.single as LyricRuby).rubyNodes,
        everyElement(isA<LyricText>()),
      );
      final later = LrcParser.parseLine('{今|[1|00:01:00]い[00:01.50]ま}');
      expect(
        (later.nodes.single as LyricRuby).rubyNodes.whereType<LyricTimeTag>(),
        hasLength(1),
      );
    });
  });

  group('a third time tag in a row is text', () {
    test('two tags, then text', () {
      final line = LrcParser.parseLine('[00:01:00][00:02:00][00:03:00]あ');
      expect(line.nodes.whereType<LyricTimeTag>(), hasLength(2));
      expect((line.nodes.last as LyricText).text, '[00:03:00]あ');
    });

    test('check counts are always read', () {
      final line = LrcParser.parseLine('[00:01:00][00:02:00][1]あ');
      expect(line.nodes.whereType<LyricTimeTag>(), hasLength(3));
    });

    test('a ruby after one tag restarts the count, after two it does not', () {
      expect(
        LrcParser.parseLine(
          '[00:01:00]{今|いま}[00:02:00][00:03:00]あ',
        ).nodes.whereType<LyricTimeTag>(),
        hasLength(3),
      );
      expect(
        LrcParser.parseLine(
          '[00:01:00][00:02:00]{今|いま}[00:03:00]あ',
        ).nodes.whereType<LyricTimeTag>(),
        hasLength(2),
      );
    });
  });

  group('ruby braces match like ^\\{.*?\\|.*?\\}', () {
    test('the base runs to the first pipe, even across braces', () {
      final line = LrcParser.parseLine('{あ}い{う|え}');
      expect(line.nodes.single, isA<LyricRuby>());
      expect((line.nodes.single as LyricRuby).baseText, 'あ}い{う');
      expect(line.toLrcString(), '{あ}い{う|え}');
    });

    test('without a closing brace after the pipe it is text', () {
      final line = LrcParser.parseLine('{あ|い');
      expect(line.nodes.single, isA<LyricText>());
    });
  });

  group('ruby readings hold only tags RhythmicaLyrics reads', () {
    test('later times are laid between the morae in order', () {
      expect(
        LrcParser.parseLine('{今日|[2|00:01:00]きょう[00:01:50]}').toLrcString(),
        '{今日|[2|00:01:00]きょ[00:01:50]う}',
      );
    });

    test('a later typed tag is written as a bare time', () {
      final ruby = LyricRuby(
        baseText: '漢字',
        rubyNodes: [
          LyricTimeTag(type: 2, time: '00:01:00'),
          LyricText('か'),
          LyricTimeTag(type: 1, time: '00:01:50'),
          LyricText('ん'),
        ],
      );
      expect(ruby.toLrcString(), '{漢字|[2|00:01:00]か[00:01:50]ん}');
    });

    test('a key-up check goes after the ruby', () {
      final ruby = LyricRuby(
        baseText: '今',
        rubyNodes: [
          LyricTimeTag(type: 1, time: '00:01:00'),
          LyricText('いま'),
          LyricTimeTag(type: 10, time: '00:01:50'),
        ],
      );
      expect(ruby.toLrcString(), '{今|[1|00:01:00]いま}[10|00:01:50]');
    });

    test('a [] in a reading is reading text', () {
      final ruby =
          LrcParser.parseLine('{漢字|[3]か[]んじ}').nodes.single as LyricRuby;
      expect(ruby.rubyNodes.whereType<LyricTimeTag>(), hasLength(1));
      expect(ruby.toLrcString(), '{漢字|[3]か[]んじ}');
    });
  });
}
