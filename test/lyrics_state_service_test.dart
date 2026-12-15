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
}
