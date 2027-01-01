import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yuukilyrics/l10n/generated/app_localizations.dart';
import 'package:yuukilyrics/services/color_preset_library_service.dart';
import 'package:yuukilyrics/services/lyrics_state_service.dart';
import 'package:yuukilyrics/services/media_player_service.dart';
import 'package:yuukilyrics/widgets/lyrics_editor.dart';
import 'package:yuukilyrics/widgets/timing_layout.dart';

void main() {
  late _FakeMediaPlayer player;
  late LyricsStateService lyrics;
  late LyricsEditorPageState pageState;

  /// Forty lines, one every second, with playback at line 20.
  Future<ScrollController> pumpEditor(
    WidgetTester tester, {
    String Function(int line)? textOf,
  }) async {
    String two(int value) => value.toString().padLeft(2, '0');
    lyrics = LyricsStateService()
      ..loadLrcText(
        [for (var i = 0; i < 40; i++) textOf?.call(i) ?? '[1|00:${two(i)}:00]あ']
            .join('\n'),
      );
    pageState = LyricsEditorPageState();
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
            pageState: pageState,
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

  /// Distance of [line] from the top of the lyrics.
  double topOf(WidgetTester tester, int line) =>
      tester.getTopLeft(find.text('あ').at(line)).dy -
      tester.getTopLeft(find.byType(LyricsEditor)).dy;

  group('dragging the waveform', () {
    testWidgets('shows the line, also paused, after scrolling or tagging', (
      tester,
    ) async {
      await pumpEditor(tester);
      player.playing = false;
      player.seek(const Duration(seconds: 25));
      await wait(tester, 0);
      final top = topOf(tester, 25);
      expect(top, inInclusiveRange(0, 150));

      // Right after scrolling, and within the same line.
      await tester.drag(find.byType(LyricsEditor), const Offset(0, 400));
      await tester.pump();
      expect(topOf(tester, 25), greaterThan(top + 100));
      player.seek(const Duration(seconds: 25, milliseconds: 200));
      await wait(tester, 0);
      expect(topOf(tester, 25), top);

      lyrics.startTagging();
      await wait(tester, 0);
      player.seek(const Duration(seconds: 15));
      await wait(tester, 0);
      expect(topOf(tester, 15), top);
    });

    testWidgets('goes back to before the first line', (tester) async {
      final controller = await pumpEditor(
        tester,
        textOf: (line) => '[1|00:${line + 10}:00]あ',
      );
      expect(controller.offset, greaterThan(0));
      player.seek(const Duration(seconds: 2));
      await wait(tester, 0);
      expect(controller.offset, 0);
    });

    testWidgets('leaves lyrics without times where they are', (tester) async {
      final controller = await pumpEditor(tester, textOf: (_) => '[1]あ');
      controller.jumpTo(300);
      player.seek(const Duration(seconds: 5));
      await wait(tester, 0);
      expect(controller.offset, 300);
    });
  });

  testWidgets('the next cursor position is shown again while tagging', (
    tester,
  ) async {
    await pumpEditor(tester, textOf: (_) => '[1]あ[1]い');
    lyrics.startTagging();
    await wait(tester, 0);
    await tester.drag(find.byType(LyricsEditor), const Offset(0, -900));
    await wait(tester, 0);
    expect(topOf(tester, 0), lessThan(0));
    lyrics.recordTimestamp(const Duration(seconds: 1));
    await tester.pump();
    await wait(tester, 0);
    expect(topOf(tester, 0), greaterThanOrEqualTo(0));
  });

  group('a character that is pressed to go to its time', () {
    for (final isTagging in [false, true]) {
      testWidgets('stays in its place${isTagging ? ' while tagging' : ''}', (
        tester,
      ) async {
        await pumpEditor(tester);
        if (isTagging) {
          lyrics.startTagging();
          await wait(tester, 0);
          player.seek(const Duration(seconds: 20));
          await wait(tester, 0);
        }
        final character = find.text('あ').at(24);
        final place = tester.getRect(character);
        final gesture = await tester.startGesture(place.center);
        await tester.pump(const Duration(milliseconds: 300));
        // The next line begins during the press.
        player.moveTo(21);
        await tester.pump(const Duration(milliseconds: 400));
        await gesture.up();
        await wait(tester, 0);
        expect(player.position, const Duration(seconds: 24));
        expect(lyrics.selectionPath!.first, 24);
        expect(tester.getRect(character), place);

        // The player ends up slightly before that time.
        player._position = const Duration(milliseconds: 23990);
        player.notifyListeners();
        await wait(tester, 5000);
        expect(tester.getRect(character), place);

        // Following goes on with the next line.
        player.moveTo(25);
        await wait(tester, 0);
        expect(tester.getRect(character), isTagging ? place : isNot(place));
      });
    }

    testWidgets('stays in its place on a double click', (tester) async {
      await pumpEditor(tester);
      final character = find.text('あ').at(24);
      final place = tester.getRect(character);
      for (var click = 0; click < 2; click++) {
        await tester.tapAt(place.center, kind: PointerDeviceKind.mouse);
        await tester.pump(const Duration(milliseconds: 100));
      }
      await wait(tester, 0);
      expect(player.position, const Duration(seconds: 24));
      expect(tester.getRect(character), place);
    }, skip: !Platform.isWindows && !Platform.isLinux && !Platform.isMacOS);
  });

  testWidgets('a touch that scrolls does not move the tagging cursor', (
    tester,
  ) async {
    await pumpEditor(tester);
    lyrics.startTagging();
    await wait(tester, 0);
    final cursor = lyrics.activeCursor;
    await tester.drag(find.text('あ').at(5), const Offset(0, -200));
    await wait(tester, 0);
    expect(lyrics.activeCursor, cursor);
    expect(lyrics.selectionPath, isNull);
  });

  testWidgets('opening other lyrics shows their start', (tester) async {
    final controller = await pumpEditor(tester);
    expect(controller.offset, greaterThan(0));
    pageState.scrollToStart();
    expect(controller.offset, 0);
  });

  testWidgets('controls that open do not move the lyrics', (tester) async {
    Future<Rect> pumpLayout(
      double controlsHeight, {
      double height = 700,
    }) async {
      await tester.pumpWidget(
        Center(
          child: SizedBox(
            height: height,
            child: Directionality(
              textDirection: TextDirection.ltr,
              child: TimingLayout(
                fixedHeight: 168,
                waveform: const SizedBox.expand(),
                lyrics: const SizedBox.expand(key: Key('lyrics')),
                controls: [SizedBox(height: controlsHeight)],
              ),
            ),
          ),
        ),
      );
      return tester.getRect(find.byKey(const Key('lyrics')));
    }

    tester.view.physicalSize = const Size(400, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final closed = await pumpLayout(168);
    final open = await pumpLayout(264);
    expect(open.top, closed.top);
    expect(open.height, closed.height - 96);
    // No overflow where there is hardly any room.
    await pumpLayout(264, height: 280);
  });

  /// How much of [character] is filled: from 0, not begun, to 1, sung.
  double filled(String character) {
    final found = find.text(character);
    final elements = found.evaluate();
    if (elements.length == 1) {
      final color = (elements.single.widget as Text).style!.color;
      final sung = Theme.of(elements.single).colorScheme.primary;
      return color == sung ? 1 : 0;
    }
    final wipe = find.ancestor(of: found.last, matching: find.byType(Align));
    return (wipe.evaluate().first.widget as Align).widthFactor!;
  }

  testWidgets('characters without a check are sung with the one before', (
    tester,
  ) async {
    const timed = '[1|00:20:90]て[10|00:21:50]';
    for (final (lyrics, sungAt) in [
      // The ruby is sung on for half a character after its second check.
      ('{焦|[2|00:20:10]あ[00:20:30]せ}っ$timed', 20500),
      ('{焦|[1|00:20:10]あせ}っ$timed', 20500),
      ('[1|00:20:10]焦{っ|ッ}$timed', 20500),
      ('[00:20:10]焦{っ|ッ}$timed', 20500),
    ]) {
      await pumpEditor(
        tester,
        textOf: (line) => line == 20 ? lyrics : '[1|00:00:00]う',
      );
      Future<void> at(int milliseconds) async {
        player.moveTo(0, milliseconds);
        await tester.pump();
      }

      await at(20200);
      expect(filled('焦'), inExclusiveRange(0, 1), reason: lyrics);
      expect(filled('っ'), 0, reason: lyrics);
      await at(sungAt + 20);
      expect(filled('焦'), 1, reason: lyrics);
      expect(filled('っ'), inExclusiveRange(0, 1), reason: lyrics);
      await at(20920);
      expect(filled('っ'), 1, reason: lyrics);
      expect(filled('て'), inExclusiveRange(0, 1), reason: lyrics);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('rubies on nothing can be timed', (tester) async {
    await pumpEditor(
      tester,
      textOf: (line) => line == 20 ? '{|[1|00:20:10]あ}{|い}[1|00:20:90]て' : 'う',
    );
    expect(tester.takeException(), isNull);
    expect(find.text('て'), findsOneWidget);
  });

  testWidgets('a half-width character takes half the time', (tester) async {
    await pumpEditor(
      tester,
      textOf: (line) => line == 20
          ? '{法|[2|00:20:10]ほ[00:20:40]う}?[10|00:21:40]'
          : '[1|00:00:00]う',
    );
    // From the last check on, half a character and `?` share one second.
    player.moveTo(0, 20880);
    await tester.pump();
    expect(filled('法'), inExclusiveRange(0.9, 1));
    expect(filled('?'), 0);
    player.moveTo(0, 21150);
    await tester.pump();
    expect(filled('法'), 1);
    expect(filled('?'), closeTo(0.5, 0.01));
  });

  testWidgets('text after a key-up is not sung', (tester) async {
    await pumpEditor(
      tester,
      textOf: (line) =>
          line == 20 ? '[1|00:20:10]焦[10|00:20:50]っ[1|00:20:90]て' : 'う',
    );
    player.moveTo(0, 20700);
    await tester.pump();
    expect(filled('焦'), 1);
    expect(filled('っ'), 0);
  });
}

class _FakeMediaPlayer extends ChangeNotifier implements MediaPlayerService {
  bool playing = true;
  Duration _position = Duration.zero;

  void moveTo(int second, [int milliseconds = 100]) {
    _position = Duration(seconds: second, milliseconds: milliseconds);
    notifyListeners();
  }

  @override
  bool get isPlaying => playing;

  @override
  Duration get position => _position;

  @override
  int seekCount = 0;

  @override
  Future<void> seek(Duration position) async {
    seekCount++;
    _position = position;
    notifyListeners();
  }

  @override
  Future<void> play() async => playing = true;

  @override
  Future<void> pause() async => playing = false;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
