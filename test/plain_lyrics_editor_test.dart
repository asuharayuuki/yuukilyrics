import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yuukilyrics/l10n/generated/app_localizations.dart';
import 'package:yuukilyrics/services/lyrics_state_service.dart';
import 'package:yuukilyrics/widgets/plain_lyrics_editor.dart';

void main() {
  Future<void> pumpEditor(WidgetTester tester, LyricsStateService state) =>
      tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: PlainLyricsEditor(lyricsState: state)),
        ),
      );

  testWidgets('shows only the lyrics and carries edits to the tags', (
    tester,
  ) async {
    final state = LyricsStateService()
      ..loadLrcText('[00:01:00]あ[00:02:00]い[00:03:00]う');
    addTearDown(state.dispose);
    await pumpEditor(tester, state);

    final field = find.byType(TextField);
    expect(tester.widget<TextField>(field).controller!.text, 'あいう');

    await tester.tap(field);
    await tester.pump();
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: 'あい\nう',
        selection: TextSelection.collapsed(offset: 3),
      ),
    );
    await tester.pump();
    expect(state.rawText, '[00:01:00]あ[00:02:00]い[10|00:03:00]\n[00:03:00]う');

    // IME composition: the composing text is applied as it changes.
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: 'あい\nうえ',
        selection: TextSelection.collapsed(offset: 5),
        composing: TextRange(start: 4, end: 5),
      ),
    );
    await tester.pump();
    expect(state.rawText, endsWith('\n[00:03:00]うえ'));
  });

  testWidgets('backspace on a repeated character removes its own tag', (
    tester,
  ) async {
    final state = LyricsStateService()
      ..loadLrcText('え\n[00:01:00]あ[00:02:00]あ');
    addTearDown(state.dispose);
    await pumpEditor(tester, state);
    await tester.tap(find.byType(TextField));
    await tester.pump();
    // A space still being typed on another line must not shift the caret.
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: 'え \nああ',
        selection: TextSelection.collapsed(offset: 2),
      ),
    );
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: 'え \nあ',
        selection: TextSelection.collapsed(offset: 3),
      ),
    );
    await tester.pump();
    expect(state.rawText, 'え\n[00:02:00]あ');
  });

  testWidgets('a space left at the end of the line does not cost any tags', (
    tester,
  ) async {
    final state = LyricsStateService()..loadLrcText('[1]あ[1]い[10]');
    addTearDown(state.dispose);
    await pumpEditor(tester, state);
    await tester.tap(find.byType(TextField));
    await tester.pump();
    for (final (text, caret) in [('あい ', 3), ('あ い ', 2)]) {
      tester.testTextInput.updateEditingValue(
        TextEditingValue(
          text: text,
          selection: TextSelection.collapsed(offset: caret),
        ),
      );
    }
    await tester.pump();
    expect(state.rawText, '[1]あ [1]い[10]');
  });

  testWidgets('follows edits made outside the field', (tester) async {
    final state = LyricsStateService()..loadLrcText('[00:01:00]あ');
    addTearDown(state.dispose);
    await pumpEditor(tester, state);

    state.loadLrcText('[00:01:00]か');
    await tester.pump();
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      'か',
    );
  });
}
