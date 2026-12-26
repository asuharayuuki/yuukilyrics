import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:yuukilyrics/l10n/generated/app_localizations.dart';
import 'package:yuukilyrics/parser/lrc_parser.dart';
import 'package:yuukilyrics/screens/ass_export_screen.dart';
import 'package:yuukilyrics/screens/singer_avatar_library_screen.dart';
import 'package:yuukilyrics/services/ass_exporter.dart';
import 'package:yuukilyrics/services/color_preset_library_service.dart';
import 'package:yuukilyrics/services/font_library_service.dart';
import 'package:yuukilyrics/services/singer_avatar_library_service.dart';
import 'package:yuukilyrics/services/singer_icon_bindings.dart';

class _Library extends SingerAvatarLibraryService {
  final Directory directory;
  _Library(this.directory);

  @override
  Future<String> getLibraryDirectory() async => directory.path;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  late _Library library;
  String path(String name) => p.join(directory.path, '$name.png');

  setUp(() {
    directory = Directory.systemTemp.createTempSync('icons_');
    // Kept apart from the icons, which the tests count.
    final documents = Directory.systemTemp.createTempSync('documents_');
    addTearDown(() => documents.deleteSync(recursive: true));
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (_) async => documents.path,
        );
    library = _Library(directory);
  });
  tearDown(() {
    library.dispose();
    directory.deleteSync(recursive: true);
  });

  Future<void> addIcons(List<String> names) async {
    for (final name in names) {
      await _writeIcon(path(name));
    }
    await library.refresh();
  }

  group('SingerIconBindings', () {
    test('singers have the icon of their name until one is chosen', () async {
      await addIcons(['A', 'B', 'X']);
      final icons = SingerIconBindings();
      expect(icons.iconOf('a', library)?.path, path('A'));
      expect(icons.isChosen('A', library), isFalse);

      icons
        ..choose('A', library.findBySinger('X'))
        ..choose('B', null)
        ..choose('D', library.findBySinger('X'));
      expect(icons.iconOf('A', library)?.path, path('X'));
      expect(icons.iconOf('B', library), isNull);
      expect(icons.isChosen('B', library), isTrue);
      expect(icons.paths(library), {
        'X': path('X'),
        'a': path('X'),
        'd': path('X'),
      });

      icons.useMatching('A');
      expect(icons.iconOf('A', library)?.path, path('A'));
    });

    test('a chosen icon that was deleted gives way to the matching', () async {
      await addIcons(['A', 'X']);
      final icons = SingerIconBindings()
        ..choose('A', library.findBySinger('X'));
      File(path('X')).deleteSync();
      await library.refresh();
      expect(icons.isChosen('A', library), isFalse);
      expect(icons.paths(library), {'A': path('A')});
    });

    test('a renamed singer keeps the icon, also when renamed back', () async {
      await addIcons(['A', 'B']);
      final icons = SingerIconBindings()
        ..renameSingers({'A': 'C', 'A/B': 'C/B'}, ['C', 'B', 'C/B'], library);
      expect(icons.iconOf('C', library)?.path, path('A'));
      expect(icons.isChosen('B', library), isFalse);

      icons.renameSingers({'C': 'A'}, ['A', 'B'], library);
      expect(icons.isChosen('A', library), isFalse);
      expect(icons.isChosen('C', library), isFalse);
      expect(icons.iconOf('A', library)?.path, path('A'));
    });

    test('a new name with an icon of its own uses that one', () async {
      await addIcons(['A', 'B']);
      final icons = SingerIconBindings()
        ..renameSingers({'A': 'B'}, ['B'], library);
      expect(icons.iconOf('B', library)?.path, path('B'));
    });

    test('choices move along, and singers still in use keep theirs', () async {
      await addIcons(['A', 'B', 'X']);
      final icons = SingerIconBindings()
        ..choose('A', null)
        ..renameSingers({'A': 'B'}, ['B'], library);
      expect(icons.iconOf('B', library), isNull);

      icons
        ..choose('D', library.findBySinger('X'))
        ..renameSingers({'D/E': 'F/E'}, ['D', 'F/E'], library);
      expect(icons.iconOf('D', library)?.path, path('X'));
      expect(icons.iconOf('F', library), isNull);
    });

    test('an icon that is not there yet is used once it is', () async {
      await addIcons(['A']);
      final icons = SingerIconBindings()..chooseByName('A', 'X');
      expect(icons.missingIconOf('A', library), 'X');
      expect(icons.iconOf('A', library)?.path, path('A'));

      icons.renameSingers({'A': 'C'}, ['C'], library);
      expect(icons.missingIconOf('C', library), 'X');
      await addIcons(['X']);
      expect(icons.missingIconOf('C', library), isNull);
      expect(icons.iconOf('C', library)?.path, path('X'));
    });
  });

  testWidgets('the named default colors bring their icon without a marker', (
    tester,
  ) async {
    await tester.runAsync(() => addIcons(['A', 'B']));
    final fonts = FontLibraryService();
    final presets = ColorPresetLibraryService();
    addTearDown(fonts.dispose);
    addTearDown(presets.dispose);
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
          avatarLibrary: library,
          fontLibrary: fonts,
          colorPresetLibrary: presets,
          pageState: AssExportPageState(),
        ),
      ),
    );
    Future<AssExportSettings> export() async {
      exported = null;
      for (final target in [
        find.byIcon(Icons.download),
        find.text('ASS 字幕を出力'),
      ]) {
        await tester.tap(target);
        for (var i = 0; i < 10; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
          await tester.pump(const Duration(milliseconds: 100));
        }
      }
      return exported!;
    }

    Future<Set<String>> icons(String lyrics, AssExportSettings settings) async {
      final ass = await tester.runAsync(
        () =>
            AssExporter.generateAss(LrcParser.parseDocument(lyrics), settings),
      );
      return _iconPositions(ass!);
    }

    const line = '[1|00:05:00]あ[1]い[10|00:07:00]';
    expect(await icons(line, await export()), isEmpty);

    await tester.enterText(
      find.byWidgetPredicate(
        (widget) =>
            widget is TextField && widget.decoration?.hintText == 'デフォルト配色',
      ),
      'A',
    );
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(find.text('表示する（1人中1人）'), findsOneWidget);
    final settings = await export();
    final withoutMarker = await icons(line, settings);
    expect(withoutMarker, hasLength(1));
    expect(await icons('A$line', settings), withoutMarker);
  });

  testWidgets('the menu shows, changes and hides the icons', (tester) async {
    await tester.runAsync(() => addIcons(['A', '別のアイコン']));
    final fonts = FontLibraryService();
    final presets = ColorPresetLibraryService();
    addTearDown(fonts.dispose);
    addTearDown(presets.dispose);
    final pageState = AssExportPageState();
    AssExportSettings? exported;
    Future<void> pumpPage() => tester.pumpWidget(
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
          document: LrcParser.parseDocument('A[1]あ'),
          avatarLibrary: library,
          fontLibrary: fonts,
          colorPresetLibrary: presets,
          pageState: pageState,
        ),
      ),
    );
    Future<void> settle() async {
      for (var i = 0; i < 4; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 300));
      }
    }

    Future<Map<String, String>> export() async {
      exported = null;
      await tester.tap(find.byIcon(Icons.download));
      await settle();
      await tester.tap(find.text('ASS 字幕を出力'));
      for (var i = 0; i < 10 && exported == null; i++) {
        await settle();
      }
      return exported!.singerAvatarPaths;
    }

    Future<void> openMenu() async {
      await tester.ensureVisible(find.text('歌手アイコン'));
      await tester.tap(find.text('歌手アイコン'));
      await settle();
    }

    await pumpPage();
    for (final name in ['A', 'A/B']) {
      await tester.tap(find.text('歌手を追加'));
      await tester.pump();
      await tester.enterText(
        find
            .byWidgetPredicate(
              (widget) =>
                  widget is TextField && widget.decoration?.hintText == '行頭文字',
            )
            .last,
        name,
      );
    }
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(find.text('表示する（2人中1人）'), findsOneWidget);

    // The icon files are managed on a page of their own.
    await tester.ensureVisible(find.text('歌手アイコンライブラリ'));
    expect(find.text('2 件登録済み'), findsOneWidget);
    await tester.tap(find.text('歌手アイコンライブラリ'));
    await settle();
    expect(find.byType(SingerAvatarLibraryScreen), findsOneWidget);
    expect(find.text('別のアイコン'), findsOneWidget);
    await tester.tap(find.byType(BackButton));
    await settle();
    expect(find.byType(SingerAvatarLibraryScreen), findsNothing);

    await openMenu();
    expect(find.text('「A」（名前が一致）'), findsOneWidget);
    expect(find.text('同じ名前のアイコンがありません'), findsOneWidget);
    await tester.tap(find.widgetWithText(ListTile, 'B'));
    await settle();
    await tester.tap(find.text('別のアイコン'));
    await settle();
    expect(find.text('「別のアイコン」（手動で選択）'), findsOneWidget);
    // The system's back button leads from the icons to the singers first.
    await tester.tap(find.widgetWithText(ListTile, 'B'));
    await settle();
    expect(find.text('「B」のアイコン'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await settle();
    expect(find.text('歌手アイコンを表示'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await settle();
    expect(find.text('歌手アイコンを表示'), findsNothing);
    expect(find.text('表示する（2人中2人）'), findsOneWidget);
    expect(await export(), containsPair('b', path('別のアイコン')));

    // The choice outlives the page, but not its state.
    await tester.pumpWidget(const SizedBox());
    await pumpPage();
    expect(find.text('表示する（2人中2人）'), findsOneWidget);

    await openMenu();
    await tester.tap(find.text('歌手アイコンを表示'));
    await settle();
    await tester.binding.handlePopRoute();
    await settle();
    expect(find.text('表示しない'), findsOneWidget);
    expect(await export(), isEmpty);
    expect(directory.listSync(), hasLength(2));
  });
}

/// The icons of a subtitle line, as their positions.
Set<String> _iconPositions(String ass) => {
  for (final match in RegExp(
    r',SingerAvatar,,.*?\\pos\(([^)]*)\)',
  ).allMatches(ass))
    match[1]!,
};

Future<void> _writeIcon(String path) async {
  final recorder = ui.PictureRecorder();
  Canvas(
    recorder,
  ).drawCircle(const Offset(16, 16), 16, Paint()..color = Colors.red);
  final image = await recorder.endRecording().toImage(32, 32);
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  await File(path).writeAsBytes(bytes!.buffer.asUint8List());
}
