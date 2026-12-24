import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:yuukilyrics/l10n/generated/app_localizations.dart';
import 'package:yuukilyrics/models/color_preset_asset.dart';
import 'package:yuukilyrics/parser/lrc_parser.dart';
import 'package:yuukilyrics/screens/ass_export_screen.dart';
import 'package:yuukilyrics/services/ass_exporter.dart';
import 'package:yuukilyrics/services/color_preset_library_service.dart';
import 'package:yuukilyrics/services/font_library_service.dart';
import 'package:yuukilyrics/services/font_service.dart';
import 'package:yuukilyrics/services/lyrics_state_service.dart';
import 'package:yuukilyrics/services/singer_avatar_library_service.dart';
import 'package:yuukilyrics/services/singer_names.dart';

SingerColorInfo _singer(String prefix) => SingerColorInfo(
  prefix: prefix,
  sungTextColor: const AssColorValue.solid(Colors.red),
  sungOutlineColor: const AssColorValue.solid(Colors.white),
  sungDecorationColor: const AssColorValue.solid(Colors.black),
  unsungTextColor: const AssColorValue.solid(Colors.white),
  unsungOutlineColor: const AssColorValue.solid(Colors.black),
  unsungDecorationColor: const AssColorValue.solid(Colors.black),
);

class _Library extends SingerAvatarLibraryService {
  final Directory directory;
  _Library(this.directory);

  @override
  Future<String> getLibraryDirectory() async => directory.path;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('planRenames', () {
    ({List<String> names, Map<String, String> markers}) plan(
      List<String> before,
      List<String> after,
    ) => SingerNames.planRenames(before, after);

    test('a renamed singer is renamed in rows for several singers', () {
      final result = plan(
        ['', 'A', 'B', 'A/B', 'A／D', 'B / A'],
        ['', 'C', 'B', 'A/B', 'A／D', 'B / A'],
      );
      expect(result.names, ['', 'C', 'B', 'C/B', 'C／D', 'B / C']);
      expect(result.markers, {
        'A': 'C',
        'A/B': 'C/B',
        'A／D': 'C／D',
        'B / A': 'B / C',
      });
    });

    test('only whole names are replaced', () {
      expect(plan(['A', 'AB/B'], ['C', 'AB/B']).names, ['C', 'AB/B']);
    });

    test('blank, shared and swapped names are left alone', () {
      expect(plan(['A', 'A/B'], ['', 'A/B']).markers, isEmpty);
      expect(plan(['', 'A/B'], ['A', 'A/B']).markers, isEmpty);
      expect(plan(['A', 'A', 'A/B'], ['C', 'A', 'A/B']).markers, isEmpty);
      expect(plan(['A', 'B', 'A/B'], ['B', 'B', 'A/B']).markers, isEmpty);
      expect(plan(['A', 'B'], ['B', 'A']).markers, isEmpty);
    });

    test('two singers do not become one twice', () {
      final result = plan(['A', 'A/B'], ['B', 'A/B']);
      expect(result.names, ['B', 'A/B']);
      expect(result.markers, {'A': 'B'});
    });

    test('a name for several singers can be renamed as a whole', () {
      final result = plan(['A', 'B', 'A/B'], ['A', 'B', '全員']);
      expect(result.names, ['A', 'B', '全員']);
      expect(result.markers, {'A/B': '全員'});
    });
  });

  test('key ignores case and how voiced kana are stored', () {
    expect(SingerNames.key(' Yuki '), SingerNames.key('yuki'));
    expect(SingerNames.key('カ\u3099ール'), SingerNames.key('ガール'));
    expect(SingerNames.key('ハ\u309Aプ'), SingerNames.key('パプ'));
    expect(SingerNames.key('う\u3099'), 'ゔ');
    expect(SingerNames.key('あ\u3099'), 'あ\u3099');
  });

  group('renameMarkers', () {
    test('renames markers and nothing else', () {
      final state = LyricsStateService()
        ..loadLrcText(
          'A[1|00:01:00]あ[10|00:02:00]\n'
          'A/B[1|00:03:00]い[10|00:04:00] B[1|00:04:00]{歌|[1]うた}\n'
          '[1]う',
        );
      addTearDown(state.dispose);
      expect(
        state.renameMarkers({'A': 'C', 'A/B': 'C/B'}, ['A', 'B', 'A/B']).count,
        2,
      );
      expect(
        state.rawText,
        'C[1|00:01:00]あ[10|00:02:00]\n'
        'C/B[1|00:03:00]い[10|00:04:00] B[1|00:04:00]{歌|[1]うた}\n'
        '[1]う',
      );
      final unused = state.renameMarkers({'X': 'Y'}, ['X']);
      expect(unused.count, 0);
      expect(unused.kept, isEmpty);
    });

    test('keeps the tagging cursor on its check', () {
      final state = LyricsStateService()
        ..loadLrcText('A[1]あ[1]い\nA[1]う[1]え')
        ..setActiveCursorByTap(1, 1, 0);
      addTearDown(state.dispose);
      final cursor = state.activeCursor;
      expect(cursor, isNotNull);
      state.renameMarkers({'A': '長い名前'}, ['A']);
      expect(state.activeCursor, cursor);
    });

    test('leaves the words alone when the new name is in the lyrics', () {
      // The row is left over from another song, and `A` is an English word.
      const text = 'Yuki[1]I [1]Am [1]A [1]girl';
      final state = LyricsStateService()..loadLrcText(text);
      addTearDown(state.dispose);
      final result = state.renameMarkers({'A': 'Yuki'}, ['A']);
      expect(result.count, 0);
      expect(result.kept, ['A']);
      expect(state.rawText, text);
    });

    test('a name can be shortened, and other markers may contain it', () {
      final state = LyricsStateService()..loadLrcText('Yukiko[1]あ\nYuri[1]い');
      addTearDown(state.dispose);
      state.renameMarkers({'Yukiko': 'Yu'}, ['Yukiko', 'Yuri']);
      expect(state.rawText, 'Yu[1]あ\nYuri[1]い');
    });

    test('refuses a name that would be read as a tag', () {
      final state = LyricsStateService()..loadLrcText('A[1]あ');
      addTearDown(state.dispose);
      expect(state.renameMarkers({'A': '[1]'}, ['A']).kept, ['A']);
      expect(state.rawText, 'A[1]あ');
    });
  });

  test('renaming a saved preset renames it in presets for several', () async {
    final directory = await Directory.systemTemp.createTemp('presets_');
    addTearDown(() => directory.delete(recursive: true));
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (_) async => directory.path,
        );
    final library = _Presets(p.join(directory.path, 'presets.md'));
    addTearDown(library.dispose);
    final white = ColorPresetValue.solid(0xFFFFFFFF);
    ColorPresetAsset preset(String name) => ColorPresetAsset(
      name: name,
      sungTextColor: white,
      sungOutlineColor: white,
      sungDecorationColor: white,
      unsungTextColor: white,
      unsungOutlineColor: white,
      unsungDecorationColor: white,
    );
    await library.saveAll([preset('A'), preset('B'), preset('A/B')]);
    await library.rename(library.presets.first, 'C');
    expect(library.presets.map((item) => item.name), ['C', 'B', 'C/B']);
  });

  testWidgets('icons are found regardless of case and kana form', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final directory = await Directory.systemTemp.createTemp('icons_');
      addTearDown(() => directory.delete(recursive: true));
      final icon = await _writeIcon(directory, 'icon');
      for (final (marker, iconName) in [
        ('ガール', 'カ\u3099ール'),
        ('Yuki', 'yuki'),
        ('A／B', 'B'),
      ]) {
        final ass = await AssExporter.generateAss(
          LrcParser.parseDocument('$marker[1|00:01:00]あ[10|00:02:00]'),
          AssExportSettings(
            fontName: FontService.bundledFontFamily,
            isBold: false,
            singerColors: [_singer(marker)],
            showSingerPrefixesInAss: false,
            sungTextColor: const AssColorValue.solid(Colors.white),
            sungOutlineColor: const AssColorValue.solid(Colors.black),
            sungDecorationColor: const AssColorValue.solid(Colors.black),
            unsungTextColor: const AssColorValue.solid(Colors.white),
            unsungOutlineColor: const AssColorValue.solid(Colors.black),
            unsungDecorationColor: const AssColorValue.solid(Colors.black),
            fontSize: 85,
            pagingMode: AssPagingMode.auto2Lines,
            interludeThresholdSeconds: 10,
            horizontalMargin: 100,
            outlineWidth: 10,
            blurLevel: 0,
            resolutionHeight: 1080,
            singerAvatarPaths: {iconName: icon.path},
          ),
        );
        expect(ass, contains(',SingerAvatar,,'), reason: marker);
      }
    });
  });

  testWidgets('renaming a row renames A/B and the lyrics and keeps the icon', (
    tester,
  ) async {
    late Directory directory;
    await tester.runAsync(() async {
      directory = await Directory.systemTemp.createTemp('rename_');
      await _writeIcon(directory, 'A');
    });
    addTearDown(() => directory.deleteSync(recursive: true));
    final icons = _Library(directory);
    await tester.runAsync(icons.refresh);
    final fonts = FontLibraryService();
    final presets = ColorPresetLibraryService();
    final lyrics = LyricsStateService()..loadLrcText('A[1]あ\nA/B[1]い\nB[1]う');
    addTearDown(icons.dispose);
    addTearDown(fonts.dispose);
    addTearDown(presets.dispose);
    addTearDown(lyrics.dispose);
    AssExportSettings? exported;

    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ja'),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: AssExportScreen(
          onExport: (settings) async => exported = settings,
          document: lyrics.document,
          avatarLibrary: icons,
          fontLibrary: fonts,
          colorPresetLibrary: presets,
          pageState: AssExportPageState(),
          onSingersRenamed: lyrics.renameMarkers,
        ),
      ),
    );
    await tester.pump();
    for (final name in ['A', 'B', 'A/B']) {
      await tester.tap(find.text('歌手を追加'));
      await tester.pump();
      await tester.enterText(_nameFields().last, name);
    }
    // Switching to another window in the middle of a name is not its end.
    final windowed = _nameFields().at(1);
    await tester.enterText(windowed, 'Half');
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    await tester.enterText(windowed, 'A');

    // Naming new rows is not a rename.
    expect(lyrics.rawText, 'A[1]あ\nA/B[1]い\nB[1]う');

    final first = _nameFields().at(1);
    await tester.enterText(first, '');
    await tester.enterText(first, 'C');
    expect(lyrics.rawText, 'A[1]あ\nA/B[1]い\nB[1]う');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();

    expect(lyrics.rawText, 'C[1]あ\nC/B[1]い\nB[1]う');
    expect(
      tester
          .widgetList<TextField>(_nameFields())
          .map((f) => f.controller!.text),
      ['', 'C', 'B', 'C/B'],
    );
    expect(presets.activePresets.map((item) => item.name), ['C', 'B', 'C/B']);

    await tester.tap(find.byIcon(Icons.download));
    await tester.pumpAndSettle();
    await tester.tap(find.text('ASS 字幕を出力'));
    for (var i = 0; i < 30 && exported == null; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();
    }
    // The singer keeps the icon, whose file is neither renamed nor copied.
    final icon = p.join(directory.path, 'A.png');
    expect(exported!.singerAvatarPaths, {'A': icon, 'c': icon});
    expect(directory.listSync().map((file) => file.path), [icon]);
    expect(exported!.singerColors.map((s) => s.prefix), ['C', 'B', 'C/B']);
  });
}

Finder _nameFields() => find.byWidgetPredicate(
  (widget) =>
      widget is TextField &&
      (widget.decoration?.hintText == 'デフォルト配色' ||
          widget.decoration?.hintText == '行頭文字'),
);

Future<File> _writeIcon(Directory directory, String name) async {
  final recorder = ui.PictureRecorder();
  Canvas(
    recorder,
  ).drawCircle(const Offset(16, 16), 16, Paint()..color = Colors.red);
  final image = await recorder.endRecording().toImage(32, 32);
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  return File(
    p.join(directory.path, '$name.png'),
  ).writeAsBytes(bytes!.buffer.asUint8List());
}

class _Presets extends ColorPresetLibraryService {
  final String path;
  _Presets(this.path);

  @override
  Future<String> getFilePath() async => path;
}
