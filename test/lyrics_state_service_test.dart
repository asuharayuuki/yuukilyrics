import 'package:flutter_test/flutter_test.dart';
import 'package:yuukilyrics/services/lyrics_state_service.dart';

void main() {
  test('tokenization keeps extended characters and graphemes intact', () {
    final service = LyricsStateService();
    addTearDown(service.dispose);

    final tokens = service.tokenizeTextAdvanced('𠮷野👩‍🎤A');

    expect(tokens.map((token) => token.text).join(), '𠮷野👩‍🎤A');
    expect(tokens.first.text, startsWith('𠮷'));
    expect(tokens.any((token) => token.text.contains('�')), isFalse);
  });

  test('invalid selection indices are rejected without throwing', () {
    final service = LyricsStateService()..loadLrcText('歌詞');
    addTearDown(service.dispose);

    service.setSelection(0, 0);
    expect(service.getSelectedNode(), isNotNull);

    service.setSelection(-1, 0);
    expect(service.selectionPath, isNull);
    expect(service.getSelectedNode(), isNull);
  });

  test('timestamp shifting crosses one hour without wrapping minutes', () {
    final service = LyricsStateService()..loadLrcText('[59:59:90]歌詞');
    addTearDown(service.dispose);

    service.shiftAllTimestamps(200);

    expect(service.rawText, '[60:00:10]歌詞');
  });

  // RhythmicaLyrics reads two digits of minutes; `[100:00:00]` is lyric text.
  test('a shift past the last writable time changes nothing', () {
    const source = '[00:01:00]歌{詞|[1|99:59:50]し}';
    final service = LyricsStateService()..loadLrcText(source);
    addTearDown(service.dispose);

    expect(service.shiftAllTimestamps(1000), isFalse);
    expect(service.rawText, source);
    expect(service.shiftAllTimestamps(490), isTrue);
    expect(service.rawText, '[00:01:49]歌{詞|[1|99:59:99]し}');
  });

  test('a press past the last writable time is not recorded', () {
    final service = LyricsStateService()..loadLrcText('[1]歌[1]詞');
    addTearDown(service.dispose);
    service.startTagging();

    const late = Duration(minutes: 100, seconds: 5);
    expect(service.canRecordAt(late), isFalse);
    service.recordTimestamp(late);
    expect(service.rawText, '[1]歌[1]詞');
    expect(service.activeCursor!.nodeIndex, 0);
  });

  group('the tagging cursor follows its syllable across edits', () {
    LyricsStateService taggingAt(String lrc, int taps) {
      final service = LyricsStateService()..loadLrcText(lrc);
      addTearDown(service.dispose);
      service.startTagging();
      for (var i = 0; i < taps; i++) {
        service.recordTimestamp(Duration(seconds: i + 1));
      }
      return service;
    }

    test('a line typed above does not redirect the next tap', () {
      final service = taggingAt('[1]あ\n[1]い', 1);
      expect(service.rawText, '[1|00:00:77]あ\n[1]い');

      service.updateFromRawText('[1]か\n${service.rawText}');
      expect(service.activeCursor?.lineIndex, 2);

      service.recordTimestamp(const Duration(seconds: 5));
      expect(service.rawText, '[1]か\n[1|00:00:77]あ\n[1|00:04:77]い');
    });

    test('text typed before it on the same line keeps it in place', () {
      final service = taggingAt('[1]あ[1]い[1]う', 1);
      service.updateFromRawText('[1|00:00:77]あああ[1]い[1]う');
      service.recordTimestamp(const Duration(seconds: 5));
      expect(service.rawText, '[1|00:00:77]あああ[1|00:04:77]い[1]う');
    });

    test('deleting its syllable moves it to the next one', () {
      final service = taggingAt('[1]あ[1]い[1]う', 1);
      service.updateFromRawText('[1|00:00:77]あ[1]う');
      service.recordTimestamp(const Duration(seconds: 5));
      expect(service.rawText, '[1|00:00:77]あ[1|00:04:77]う');
    });

    test('a check added earlier in the line does not shift it', () {
      final service = taggingAt('あ[1]い', 0);
      expect(service.activeCursor?.nodeIndex, 1);

      service.setSelection(0, 0);
      service.addCursorToSelected();
      expect(service.rawText, '[1]あ[1]い');
      expect(service.activeCursor?.nodeIndex, 2);

      service.recordTimestamp(const Duration(seconds: 5));
      expect(service.rawText, '[1]あ[1|00:04:77]い');
    });

    test('later checks of the same ruby stay in order', () {
      final service = taggingAt('{今日|[2]きょう}[1]は', 1);
      expect(service.activeCursor?.slotIndex, 1);
      service.recordTimestamp(const Duration(seconds: 2));
      expect(service.rawText, '{今日|[2|00:00:77]きょ[00:01:77]う}[1]は');
      expect(service.activeCursor?.nodeIndex, 1);
    });
  });

  test('tagging goes on after checks that cannot hold a time', () {
    for (final (source, expected) in [
      (
        '[2]{夢|[2]ゆめ}[1]か',
        '[2|00:00:77]{夢|[2|00:01:77]ゆ[00:02:77]め}[1|00:03:77]か',
      ),
      ('[2][10]\n[1]か', '[2|00:00:77][10]\n[1|00:01:77]か'),
      ('[1]か[2]\n[1]き', '[1|00:00:77]か[2|00:01:77]\n[1|00:02:77]き'),
    ]) {
      final service = LyricsStateService()..loadLrcText(source);
      addTearDown(service.dispose);
      service.startTagging();
      for (var second = 1; second <= 4; second++) {
        service.recordTimestamp(Duration(seconds: second));
      }
      expect(service.rawText, expected);
      expect(service.activeCursor, isNull);
    }
  });

  test('a key-up check goes right after the selected character', () {
    LyricsStateService toggled(String source, int node, int offset, int size) {
      final service = LyricsStateService()..loadLrcText(source);
      addTearDown(service.dispose);
      service
        ..setSelection(0, node, offset, null, size)
        ..toggleEndTag();
      return service;
    }

    final service = toggled('あいう', 0, 0, 1);
    expect(service.rawText, 'あ[10]いう');
    service.toggleEndTag();
    expect(service.rawText, 'あいう');

    expect(toggled('あいう', 0, 1, 1).rawText, 'あい[10]う');
    expect(toggled('あいう', 0, 2, 1).rawText, 'あいう[10]');
    expect(toggled('[1]Hello world', 1, 0, 5).rawText, '[1]Hello[10] world');
    expect(toggled('𠮷野', 0, 0, 1).rawText, '𠮷[10]野');
  });

  test('no text is lost before a full-width digit', () {
    for (final text in ['「２人', '…１、２', '♪３', '１', '「２', 'あ（５）い']) {
      final service = LyricsStateService()..loadLrcText('あ');
      addTearDown(service.dispose);
      final tokens = service.tokenizeTextAdvanced(text);
      expect(tokens.map((token) => token.text).join(), text);
    }
  });

  test('connecting changes nothing without a character to connect to', () {
    for (final (source, node) in [
      ('あ', 0),
      ('[1]あ', 1),
      ('あ[10]い', 0),
      ('あ[1]', 0),
      ('{夢|[1]ゆめ}', 0),
    ]) {
      final service = LyricsStateService()..loadLrcText(source);
      addTearDown(service.dispose);
      List<String> nodes() => [
        for (final node in service.document!.lines.single.nodes) '$node',
      ];
      final before = nodes();
      service
        ..setSelection(0, node, 0, node - 1, 1)
        ..mergeSelectedWithNext();
      expect(service.rawText, source);
      expect(nodes(), before);
    }

    final service = LyricsStateService()..loadLrcText('あい');
    addTearDown(service.dispose);
    service
      ..setSelection(0, 0, 0, -1, 1)
      ..mergeSelectedWithNext();
    expect(service.rawText, '{あい|＋}');
  });

  test('a later check of a plain tag is timed in order', () {
    final service = LyricsStateService()..loadLrcText('[1]あ[3]い[1]う');
    addTearDown(service.dispose);
    service
      ..setActiveCursorByTap(0, 2, 0)
      ..recordTimestamp(const Duration(seconds: 1))
      ..setActiveCursorByTap(0, 2, 2);
    expect(service.activeCursor!.slotIndex, 1);
    service.recordTimestamp(const Duration(seconds: 2));
    expect(service.rawText, '[1]あ{い|[3|00:00:77][00:01:77]}[1]う');
    expect(service.activeCursor!.slotIndex, 2);
    service.recordTimestamp(const Duration(seconds: 3));
    expect(service.rawText, '[1]あ{い|[3|00:00:77][00:01:77][00:02:77]}[1]う');
  });
}
