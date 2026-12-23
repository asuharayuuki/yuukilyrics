import 'package:flutter_test/flutter_test.dart';
import 'package:yuukilyrics/parser/lrc_parser.dart';
import 'package:yuukilyrics/services/lyrics_state_service.dart';
import 'package:yuukilyrics/services/plain_text_edit.dart';
import 'package:yuukilyrics/widgets/plain_lyrics_editor.dart';

/// Applies [newText] as a lyrics-only edit of [raw] and returns the raw text.
String edit(String raw, String newText) {
  final document = LrcParser.parseDocument(raw);
  final next = PlainTextEdit.apply(document, newText);
  return (next ?? document).toLrcString();
}

void main() {
  group('plainTextOf', () {
    test('shows lyric text and ruby bases without tags or readings', () {
      final document = LrcParser.parseDocument(
        '[00:01:00]あ[00:02:00]{漢|[2|00:03:00]かん[00:03:50]}[10|00:04:00]\n'
        '[00:05:00]い',
      );
      expect(PlainTextEdit.plainTextOf(document), 'あ漢\nい');
    });
  });

  group('deleting', () {
    test('removes the tag of a deleted character', () {
      expect(
        edit('[00:01:00]あ[00:02:00]い[00:03:00]う', 'あう'),
        '[00:01:00]あ[00:03:00]う',
      );
    });

    test('removes a key-up tag with the character it closes', () {
      expect(edit('[00:01:00]あ[00:02:00]い[10|00:03:00]', 'あ'), '[00:01:00]あ');
    });

    test('keeps the tag while part of the run it times remains', () {
      expect(
        edit('[00:01:00]hello[00:02:00]world', 'elloworld'),
        '[00:01:00]ello[00:02:00]world',
      );
    });

    test('removes a ruby with its reading and tags with its whole base', () {
      expect(
        edit('[00:01:00]あ{漢|[1|00:02:00]かん}[10|00:03:00]', 'あ'),
        '[00:01:00]あ',
      );
    });

    test('shortens a ruby base when only part of it is deleted', () {
      expect(
        edit('{漢字|[2|00:02:00]か[00:02:50]ん}', '漢'),
        '{漢|[2|00:02:00]か[00:02:50]ん}',
      );
    });

    test('deletes a range across tags', () {
      expect(
        edit('[00:01:00]あ[00:02:00]い[00:03:00]う[00:04:00]え', 'あえ'),
        '[00:01:00]あ[00:04:00]え',
      );
    });
  });

  group('repeated characters', () {
    String editAt(String raw, String newText, int caret) => PlainTextEdit.apply(
      LrcParser.parseDocument(raw),
      newText,
      caret: caret,
    )!.toLrcString();

    test('the caret tells which one was deleted', () {
      const raw = '[00:01:00]あ[00:02:00]あ[00:03:00]い';
      expect(editAt(raw, 'あい', 0), '[00:02:00]あ[00:03:00]い');
      expect(editAt(raw, 'あい', 1), '[00:01:00]あ[00:03:00]い');
    });

    test('the caret tells where one was added', () {
      const raw = '[00:01:00]あ[10|00:02:00][00:03:00]あ';
      expect(editAt(raw, 'あああ', 2), '[00:01:00]ああ[10|00:02:00][00:03:00]あ');
      expect(editAt(raw, 'あああ', 3), '[00:01:00]あ[10|00:02:00][00:03:00]ああ');
    });

    test('a key-up tag goes with the untimed text it closes', () {
      const raw = '[00:01:00]あ[10|00:02:00]い[10|00:03:00][00:04:00]う';
      expect(edit(raw, 'あう'), '[00:01:00]あ[10|00:02:00][00:04:00]う');
    });
  });

  group('adding', () {
    test('adds characters only, joining the run before them', () {
      expect(edit('[00:01:00]あ[00:02:00]い', 'あかい'), '[00:01:00]あか[00:02:00]い');
    });

    test('adds before a key-up tag at the end of a line', () {
      expect(
        edit('[00:01:00]あ[10|00:02:00]', 'あい'),
        '[00:01:00]あい[10|00:02:00]',
      );
    });

    test('adds at the start of a line after the tag timing it', () {
      expect(edit('[00:01:00]あ', 'かあ'), '[00:01:00]かあ');
    });

    test('extends a ruby base when typed inside it', () {
      expect(
        edit('{漢字|[2|00:02:00]か[00:02:50]ん}', '漢語字'),
        '{漢語字|[2|00:02:00]か[00:02:50]ん}',
      );
    });

    test('types into an empty document', () {
      expect(edit('', 'あいう'), 'あいう');
    });

    test('replaces a character as a delete and an add', () {
      expect(
        edit('[00:01:00]あ[00:02:00]い[00:03:00]う', 'あえう'),
        '[00:01:00]あえ[00:03:00]う',
      );
    });
  });

  group('line breaks', () {
    test('adds a key-up tag timed like the first lower character', () {
      expect(
        edit('[00:01:00]あ[00:02:00]い[00:03:00]う', 'あい\nう'),
        '[00:01:00]あ[00:02:00]い[10|00:03:00]\n[00:03:00]う',
      );
    });

    test('takes the time of a ruby that starts the lower line', () {
      expect(
        edit('[00:01:00]あ{漢|[1|00:02:00]かん}', 'あ\n漢'),
        '[00:01:00]あ[10|00:02:00]\n{漢|[1|00:02:00]かん}',
      );
    });

    test('keeps an existing key-up tag on the upper line', () {
      expect(
        edit('[00:01:00]あ[10|00:01:50][00:02:00]い', 'あ\nい'),
        '[00:01:00]あ[10|00:01:50]\n[00:02:00]い',
      );
    });

    test('adds no tag when the lower line is untimed', () {
      expect(edit('あいう', 'あ\nいう'), 'あ\nいう');
    });

    test('adds no tag for a break at the start of a line', () {
      expect(edit('[00:01:00]あ', '\nあ'), '\n[00:01:00]あ');
    });

    test('adds an untimed key-up tag to checks that are not timed yet', () {
      expect(edit('[1]あ[1]い[10]', 'あ\nい'), '[1]あ[10]\n[1]い[10]');
      expect(edit('[1]の{幻|[4]まぼろし}[10]', 'の\n幻'), '[1]の[10]\n{幻|[4]まぼろし}[10]');
      expect(edit('{声|[2]こえ}、[1]が', '声、\nが'), '{声|[2]こえ}、[10]\n[1]が');
      expect(edit('[1]あ', 'あ\n'), '[1]あ[10]\n');
    });

    test('a break next to a space leaves one key-up tag', () {
      const raw = '[1]あ[10] [1]い[10]';
      expect(edit(raw, 'あ\nい'), '[1]あ[10]\n[1]い[10]');
      expect(edit(raw, 'あ \nい'), '[1]あ[10] \n[1]い[10]');
      expect(edit(raw, 'あ\n い'), '[1]あ[10]\n [1]い[10]');
      expect(
        edit('[00:01:00]あ [00:02:00]い', 'あ \nい'),
        '[00:01:00]あ[10|00:02:00] \n[00:02:00]い',
      );
      expect(
        edit('[00:01:00]あ [00:02:00]い', 'あ\n い'),
        '[00:01:00]あ[10|00:02:00]\n [00:02:00]い',
      );
    });

    test('splits inside a timing run', () {
      expect(edit('[00:01:00]hello', 'hel\nlo'), '[00:01:00]hel[10]\nlo');
    });
  });

  group('joining lines', () {
    test('joins the lines as they are', () {
      expect(
        edit('[00:01:00]あ[10|00:02:00]\n[00:03:00]い', 'あい'),
        '[00:01:00]あ[10|00:02:00][00:03:00]い',
      );
    });

    test('a space typed between them goes behind the key-up tag', () {
      const raw = '{街|[2]まち}[10]\n[1]ア[10]';
      expect(edit(raw, '街 ア'), '{街|[2]まち}[10] [1]ア[10]');
      expect(edit(raw, '街　ア'), '{街|[2]まち}[10]　[1]ア[10]');
      expect(edit(edit(raw, '街ア'), '街 ア'), '{街|[2]まち}[10] [1]ア[10]');
    });

    test('a break and its join round-trip to the key-up tag', () {
      const raw = '[00:01:00]あ[00:02:00]い';
      final split = edit(raw, 'あ\nい');
      expect(split, '[00:01:00]あ[10|00:02:00]\n[00:02:00]い');
      expect(edit(split, 'あい'), '[00:01:00]あ[10|00:02:00][00:02:00]い');
    });
  });

  group('LyricsStateService.updateFromPlainText', () {
    test('updates the raw text and keeps the tagging slots in sync', () {
      final state = LyricsStateService()
        ..loadLrcText('[00:01:00]あ[00:02:00]い[00:03:00]う');
      expect(state.plainText, 'あいう');
      expect(state.updateFromPlainText('あう'), isTrue);
      expect(state.rawText, '[00:01:00]あ[00:03:00]う');
      expect(state.plainText, 'あう');
      expect(state.updateFromPlainText('あう'), isFalse);
      state.dispose();
    });

    test('a trailing space waits for the next character', () {
      final state = LyricsStateService()..loadLrcText('[00:01:00]hello');
      state.updateFromPlainText(trimLineEndsExceptAt('hello ', 6));
      expect(state.plainText, 'hello');
      state.updateFromPlainText(trimLineEndsExceptAt('hello w', 7));
      expect(state.rawText, '[00:01:00]hello w');
      state.dispose();
    });
  });

  test('trimLineEndsExceptAt keeps only spaces before the caret', () {
    expect(trimLineEndsExceptAt('a \nb \nc ', 5), 'a\nb \nc');
    expect(trimLineEndsExceptAt('a \nb  \nc ', 5), 'a\nb \nc');
    expect(trimLineEndsExceptAt('a \nb \nc ', 4), 'a\nb\nc');
    expect(trimLineEndsExceptAt('a \nb ', -1), 'a\nb');
  });
}
