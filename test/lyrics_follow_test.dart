import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yuukilyrics/l10n/generated/app_localizations.dart';
import 'package:yuukilyrics/services/color_preset_library_service.dart';
import 'package:yuukilyrics/services/lyrics_state_service.dart';
import 'package:yuukilyrics/services/media_player_service.dart';
import 'package:yuukilyrics/widgets/lyrics_editor.dart';

void main() {
  late _FakeMediaPlayer player;
  late LyricsStateService lyrics;

  /// Forty lines, one every second, with playback at line 20.
  Future<ScrollController> pumpEditor(WidgetTester tester) async {
    String two(int value) => value.toString().padLeft(2, '0');
    lyrics = LyricsStateService()
      ..loadLrcText(
        [for (var i = 0; i < 40; i++) '[1|00:${two(i)}:00]あ'].join('\n'),
      );
    player = _FakeMediaPlayer();
    final presets = ColorPresetLibraryService();
    addTearDown(lyrics.dispose);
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
          body: LyricsEditor(
            isTextMode: false,
            lyricsState: lyrics,
            mediaPlayer: player,
            colorPresetLibrary: presets,
            pageState: LyricsEditorPageState(),
          ),
        ),
      ),
    );
    player.moveTo(20);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    return tester
        .widget<SingleChildScrollView>(
          find
              .descendant(
                of: find.byType(LyricsEditor),
                matching: find.byType(SingleChildScrollView),
              )
              .first,
        )
        .controller!;
  }

  Future<void> wait(WidgetTester tester, int milliseconds) async {
    await tester.pump(Duration(milliseconds: milliseconds));
    await tester.pump(const Duration(milliseconds: 300));
  }

  testWidgets('returns to the current line 3 seconds after scrolling stops', (
    tester,
  ) async {
    final controller = await pumpEditor(tester);
    final followed = controller.offset;
    expect(followed, greaterThan(0));

    await tester.drag(find.byType(LyricsEditor), const Offset(0, 400));
    await tester.pump();
    final chosen = controller.offset;
    expect(chosen, lessThan(followed - 100));

    // The next lines begin meanwhile, and the lyrics stay where they are.
    player.moveTo(21);
    await wait(tester, 1000);
    player.moveTo(22);
    await wait(tester, 1000);
    expect(controller.offset, chosen);

    await wait(tester, 1500);
    expect(controller.offset, greaterThan(followed));

    // From here on it follows at once again.
    final returned = controller.offset;
    player.moveTo(23);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(controller.offset, greaterThan(returned));
  });

  testWidgets('scrolling again starts the wait over, also with a wheel', (
    tester,
  ) async {
    final controller = await pumpEditor(tester);
    final center = tester.getCenter(find.byType(LyricsEditor));
    Future<void> wheel() async {
      await tester.sendEventToBinding(
        PointerScrollEvent(
          position: center,
          scrollDelta: const Offset(0, -150),
        ),
      );
      await tester.pump();
    }

    await wheel();
    await wait(tester, 2000);
    await wheel();
    final chosen = controller.offset;
    player.moveTo(21);
    await wait(tester, 2000);
    expect(controller.offset, chosen);
    await wait(tester, 1500);
    expect(controller.offset, greaterThan(chosen));
  });

  testWidgets('holding the lyrics keeps them in place', (tester) async {
    final controller = await pumpEditor(tester);
    final gesture = await tester.startGesture(
      tester.getCenter(find.byType(LyricsEditor)),
    );
    await gesture.moveBy(const Offset(0, 30));
    await gesture.moveBy(const Offset(0, 200));
    await tester.pump();
    final chosen = controller.offset;
    player.moveTo(21);
    await wait(tester, 6000);
    expect(controller.offset, chosen);
    await gesture.up();
    await wait(tester, 3500);
    expect(controller.offset, greaterThan(chosen));
  });

  testWidgets('stays put when playback is paused', (tester) async {
    final controller = await pumpEditor(tester);
    player.playing = false;
    await tester.drag(find.byType(LyricsEditor), const Offset(0, 400));
    await tester.pump();
    final chosen = controller.offset;
    await wait(tester, 5000);
    expect(controller.offset, chosen);
  });
}

class _FakeMediaPlayer extends ChangeNotifier implements MediaPlayerService {
  bool playing = true;
  Duration _position = Duration.zero;

  void moveTo(int second) {
    _position = Duration(seconds: second, milliseconds: 100);
    notifyListeners();
  }

  @override
  bool get isPlaying => playing;

  @override
  Duration get position => _position;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
