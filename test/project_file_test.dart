import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:yuukilyrics/l10n/generated/app_localizations.dart';
import 'package:yuukilyrics/screens/ass_export_screen.dart';
import 'package:yuukilyrics/services/color_preset_library_service.dart';
import 'package:yuukilyrics/services/font_library_service.dart';
import 'package:yuukilyrics/services/project_file.dart';
import 'package:yuukilyrics/services/singer_avatar_library_service.dart';

/// Every setting differs from the app's defaults.
const _project = '''
---
format: "yuukilyrics-project"
version: 1
fonts:
  main:
    family: "Kosugi Maru"
    style: "Regular"
    postScriptName: "KosugiMaru-Regular"
    fileName: "Own.ttf"
  latin:
    family: "Some Latin"
    style: "Bold"
    fileName: "Latin.otf"
text:
  fontSize: 90
  letterSpacingStep: 3
  decorationWidth: 12
  fontOutlineWidth: 6
  rubyFontSize: 40
  rubyOutlineWidth: 5
  rubyBaseGap: -4
  lineSpacing: 150
  lyricsBottomMargin: 60
  singerAvatarSize: 80
  singerAvatarGap: 7
  bold: false
  blur: 2
colors:
  default:
    name: "no"
    preset: "ciel"
    sung:
      text: "#010203"
      outline: "#111213/#212223"
      decoration: "g(0:#313233,50:#414243,100:#515253)"
    unsung:
      text: "m(0:#616263,25:#717273)"
      outline: "#818283"
      decoration: "#919293"
  singers:
    - name: "A/B: \\"#1\\""
      preset: "none"
      sung:
        text: "#0A0B0C"
        outline: "#1A1B1C"
        decoration: "#2A2B2C"
      unsung:
        text: "#3A3B3C"
        outline: "#4A4B4C"
        decoration: "#5A5B5C"
icons:
  shown: true
  singers:
    "no": "別のアイコン"
    "A": null
screen:
  resolutionHeight: 720
  paging: "emptyLineDelimited"
  twoLineAlignments: ["center", "center"]
  threeLineAlignments: ["right", "center", "left"]
  fourLineAlignments: ["right", "right", "left", "left"]
  horizontalMargin: 45
effects:
  fadeLyricLines: true
  interludeSeconds: 20
  showSingerMarkers: true
songInfo:
  shown: true
  items:
    - text: "曲名\\n\\"歌手\\""
      position: "bottomRight"
      horizontalMargin: 80
      verticalMargin: 70
      start: "00:01:50"
      end: "01:02:03"
      font:
        family: "Title Font"
        style: "Bold"
        fileName: "Title.otf"
      fontSize: 55
      bold: false
      italic: true
      outlineWidth: 2
      decorationWidth: 9
      colors:
        text: "#101112/#202122"
        outline: "#303132"
        decoration: "#404142"
    - text: "39"
      position: "topCenter"
      horizontalMargin: 0
      verticalMargin: 0
      start: null
      end: null
      font: null
      fontSize: 10
      bold: true
      italic: false
      outlineWidth: 0
      decorationWidth: 0
      colors:
        text: "#505152"
        outline: "#606162"
        decoration: "#707172"
---
''';
const _lyrics = '[1|00:05:00]あ[1]い[10|00:07:00]\n\n---\n  "x": - #\t\n\n';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory documents;
  late FontLibraryService fonts;
  late SingerAvatarLibraryService icons;

  setUp(() {
    documents = Directory.systemTemp.createTempSync('project_');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (_) async => documents.path,
        );
    fonts = FontLibraryService();
    icons = SingerAvatarLibraryService();
  });
  tearDown(() async {
    fonts.dispose();
    icons.dispose();
    // The text settings may still be on their way to the disk.
    for (var attempt = 0; documents.existsSync(); attempt++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
      try {
        documents.deleteSync(recursive: true);
      } on FileSystemException {
        if (attempt == 20) rethrow;
      }
    }
  });

  Future<void> addFont() async {
    File(
      'assets/fonts/KosugiMaru-Regular.ttf',
    ).copySync(p.join(await fonts.getLibraryDirectory(), 'Own.ttf'));
    await fonts.refresh();
  }

  Future<void> addIcon(String name) async {
    File(
      p.join(await icons.getLibraryDirectory(), '$name.png'),
    ).writeAsBytesSync(const [0]);
    await icons.refresh();
  }

  String export(AssExportPageState state, [String lyrics = '']) => ProjectFile(
    settings: state.toProject(fonts, icons),
    lyrics: lyrics,
  ).encode();

  AssExportPageState open(String text) =>
      AssExportPageState()
        ..applyProject(ProjectFile.decode(text).settings, fonts);

  group('the file', () {
    test('ends with the lyrics as they are', () {
      final project = ProjectFile.decode('$_project$_lyrics');
      expect(project.lyrics, _lyrics);
      expect(project.encode(), endsWith('\n---\n$_lyrics'));
    });

    test('is read with a byte order mark and Windows line ends', () {
      final text = '\uFEFF${'$_project$_lyrics'.replaceAll('\n', '\r\n')}';
      expect(ProjectFile.decode(text).lyrics, _lyrics);
    });

    test('keeps any text and any singer name', () {
      for (final name in [
        'null', 'no', 'a', '39', '1e3', '~', '---', ' x ', '"\\', '# a: b', //
        '\u0085\u2028\uFEFF\u007F', '😀', '{}', '*a', 'a\nb',
      ]) {
        final text = ProjectFile(
          settings: ProjectSection({
            'singers': <String, Object?>{name: name},
          }),
          lyrics: '',
        ).encode();
        expect(ProjectFile.decode(text).settings.section('singers').values, {
          name: name,
        }, reason: name);
      }
    });

    test('tells what is wrong with it', () {
      Matcher fails(ProjectFileProblem problem) => throwsA(
        isA<ProjectFileException>().having((e) => e.problem, '', problem),
      );
      for (final lyrics in ['', _lyrics, '---\nあ\n---\nい', '---\n---\n']) {
        expect(ProjectFile.isProject(lyrics), isFalse);
        expect(
          () => ProjectFile.decode(lyrics),
          fails(ProjectFileProblem.notAProject),
        );
      }
      expect(
        () => ProjectFile.decode(
          _project.replaceFirst('version: 1', 'version: 2'),
        ),
        fails(ProjectFileProblem.newerVersion),
      );
      expect(
        () => ProjectFile.decode(_project.replaceFirst('bold: false', 'x: [')),
        fails(ProjectFileProblem.damaged),
      );
    });
  });

  group('the settings', () {
    test('all come back, also what is missing here', () async {
      final state = open(_project);
      expect(state.missingFonts, [
        'Kosugi Maru · Regular',
        'Some Latin · Bold',
        'Title Font · Bold',
      ]);
      expect(state.missingIcons(icons), ['別のアイコン']);
      expect(export(state), _project);

      await addFont();
      await addIcon('別のアイコン');
      state.resolveFonts(fonts);
      expect(state.missingFonts, ['Some Latin · Bold', 'Title Font · Bold']);
      expect(state.missingIcons(icons), isEmpty);
      expect(export(state), _project);
    });

    test('nothing of the song before stays', () {
      final untouched = export(AssExportPageState());
      final state = open(_project)
        ..applyProject(ProjectFile.decode(untouched).settings, fonts);
      expect(state.missingFonts, isEmpty);
      expect(state.hasContents, isFalse);
      expect(export(state), untouched);

      state
        ..applyProject(ProjectFile.decode(_project).settings, fonts)
        ..applyProject(const ProjectSection({}), fonts);
      expect(export(state), untouched);
    });

    test('song information alone counts as contents', () {
      final state = open(
        '---\nformat: yuukilyrics-project\nversion: 1\n'
        'songInfo:\n  items:\n    - text: "曲名"\n      fontSize: 9000\n---\n',
      );
      expect(state.hasContents, isTrue);
      final text = export(state);
      expect(text, contains('songInfo:\n  shown: false\n'));
      expect(text, contains('fontSize: 40'));
    });

    test('unusable values give way to the defaults', () {
      final edited = _project
          .replaceFirst('fontSize: 90', 'fontSize: 9000')
          .replaceFirst('blur: 2', 'blur: strong')
          .replaceFirst('horizontalMargin: 45', 'horizontalMargin: -1')
          .replaceFirst('interludeSeconds: 20', 'interludeSeconds: 1')
          .replaceFirst('["center", "center"]', '["center"]')
          .replaceFirst('"#010203"', '"red"');
      final text = export(open(edited));
      for (final expected in [
        'fontSize: 85',
        'blur: 0',
        'horizontalMargin: 100',
        'interludeSeconds: 10',
        'twoLineAlignments: ["left", "right"]',
        'text: "#0000AF"',
      ]) {
        expect(text, contains(expected));
      }
    });

    test('a path in the file is not used', () {
      final state = open(
        _project.replaceFirst(
          'fontSize: 90',
          'customFontPath: "C:/other/font.ttf"\n  fontSize: 90',
        ),
      );
      expect(export(state), _project);
    });

    test(
      'a font deleted from the library is missing until it returns',
      () async {
        await addFont();
        final state = open(_project);
        final file = File(fonts.assets.single.path)..deleteSync();
        await fonts.refresh();
        state.resolveFonts(fonts);
        expect(state.missingFonts.first, 'Kosugi Maru · Regular');
        expect(file.existsSync(), isFalse);

        await addFont();
        state.resolveFonts(fonts);
        expect(state.missingFonts, ['Some Latin · Bold', 'Title Font · Bold']);
      },
    );
  });

  group('the export page', () {
    late AssExportPageState state;
    late List<Map<String, String>> renames;
    AssExportSettings? exported;

    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 6; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 300));
      }
    }

    /// Lets [change] save the text settings, which needs real time.
    Future<void> act(WidgetTester tester, VoidCallback change) =>
        tester.runAsync(() async {
          change();
          await Future<void>.delayed(const Duration(milliseconds: 200));
        });

    Future<void> pumpPage(WidgetTester tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(400, 3000);
      addTearDown(tester.view.reset);
      final presets = ColorPresetLibraryService();
      addTearDown(presets.dispose);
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
            key: ValueKey(state.projectRevision),
            onExport: (settings) async => exported = settings,
            onSingersRenamed: (changes, _) => renames.add(changes),
            avatarLibrary: icons,
            fontLibrary: fonts,
            colorPresetLibrary: presets,
            pageState: state,
          ),
        ),
      );
      await settle(tester);
    }

    setUp(() {
      state = AssExportPageState();
      renames = [];
      exported = null;
    });

    testWidgets('warns about missing fonts and icons, and still exports', (
      tester,
    ) async {
      await act(tester, () => state = open(_project));
      await pumpPage(tester);
      expect(
        find.text('「Kosugi Maru · Regular」が見つかりません（代用：Kosugi Maru）'),
        findsOneWidget,
      );
      expect(
        find.text('「Some Latin · Bold」が見つかりません（代用：かな・漢字と同じフォント）'),
        findsOneWidget,
      );
      expect(find.text('アイコンが見つかりません：別のアイコン'), findsOneWidget);
      expect(
        find.text('「Title Font · Bold」が見つかりません（代用：歌詞と同じフォント）'),
        findsOneWidget,
      );
      expect(find.byIcon(Icons.warning_amber_rounded), findsNWidgets(4));

      await tester.tap(find.byIcon(Icons.download));
      await settle(tester);
      await tester.tap(find.text('ASS 字幕を出力'));
      for (var i = 0; i < 10 && exported == null; i++) {
        await settle(tester);
      }
      expect(exported!.customFontPath, isNull);
      expect(exported!.latinFont, isNull);
      expect(find.byType(AlertDialog), findsNothing);

      // The warning goes once the font is there, without choosing it again.
      await tester.runAsync(addFont);
      await settle(tester);
      expect(find.textContaining('「Kosugi Maru'), findsNothing);
      expect(state.missingFonts, ['Some Latin · Bold', 'Title Font · Bold']);
    });

    testWidgets('choosing a font settles the warning', (tester) async {
      await act(tester, () => state = open(_project));
      await pumpPage(tester);
      await tester.tap(find.text('かな・漢字のフォント'));
      await settle(tester);
      await tester.tap(find.text('Kosugi Maru').last);
      await settle(tester);
      expect(state.missingFonts, ['Some Latin · Bold', 'Title Font · Bold']);
    });

    testWidgets('a project opened over it renames no singers', (tester) async {
      await act(tester, () => state = open(_project));
      await pumpPage(tester);
      expect(find.widgetWithText(TextField, 'no'), findsOneWidget);
      await act(
        tester,
        () => state.applyProject(
          ProjectFile.decode(
            _project.replaceFirst('name: "no"', 'name: "Z"'),
          ).settings,
          fonts,
        ),
      );
      await pumpPage(tester);
      expect(find.widgetWithText(TextField, 'Z'), findsOneWidget);
      expect(find.widgetWithText(TextField, '720'), findsOneWidget);
      expect(renames, isEmpty);
    });
  });
}
