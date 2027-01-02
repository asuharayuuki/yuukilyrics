import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:yuukilyrics/l10n/generated/app_localizations.dart';
import 'package:yuukilyrics/models/font_library_asset.dart';
import 'package:yuukilyrics/models/song_info_item.dart';
import 'package:yuukilyrics/parser/lrc_parser.dart';
import 'package:yuukilyrics/screens/ass_export_screen.dart';
import 'package:yuukilyrics/services/ass_exporter.dart';
import 'package:yuukilyrics/services/color_preset_library_service.dart';
import 'package:yuukilyrics/services/font_library_service.dart';
import 'package:yuukilyrics/services/font_service.dart';
import 'package:yuukilyrics/services/singer_avatar_library_service.dart';

const _white = AssColorValue.solid(Colors.white);
const _black = AssColorValue.solid(Colors.black);

Future<String> _export(List<SongInfoItem> items, {int height = 1080}) =>
    AssExporter.generateAss(
      LrcParser.parseDocument('[1|00:05:00]あ[1]い[10|00:07:00]'),
      AssExportSettings(
        fontName: FontService.bundledFontFamily,
        isBold: true,
        singerColors: const [],
        showSingerPrefixesInAss: false,
        sungTextColor: _white,
        sungOutlineColor: _black,
        sungDecorationColor: _white,
        unsungTextColor: _white,
        unsungOutlineColor: _black,
        unsungDecorationColor: _white,
        fontSize: 85,
        pagingMode: AssPagingMode.auto2Lines,
        interludeThresholdSeconds: 10,
        horizontalMargin: 100,
        outlineWidth: 10,
        blurLevel: 0,
        resolutionHeight: height,
        songInfo: items,
      ),
    );

List<String> _events(String ass) => [
  for (final line in ass.split('\n'))
    if (line.startsWith('Dialogue:') && line.contains(',SongInfo,')) line,
];

(double, double) _position(String event) {
  final match = RegExp(r'\\pos\(([-\d.]+),([-\d.]+)\)').firstMatch(event)!;
  return (double.parse(match[1]!), double.parse(match[2]!));
}

String _textOf(String event) =>
    event.split(',,0,0,0,,').last.replaceAll(RegExp(r'(?<!\\)\{[^}]*\}'), '');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('the subtitles', () {
    test('stay as they were without items to show', () async {
      final without = await _export(const []);
      expect(without, isNot(contains('SongInfo')));
      expect(
        await _export([
          SongInfoItem(text: ' \n '),
          SongInfoItem(
            text: '曲名',
            start: const Duration(seconds: 5),
            end: const Duration(seconds: 5),
          ),
        ]),
        without,
      );
    });

    test('show an item for the whole video unless it has times', () async {
      final [always, intro] = _events(
        await _export([
          SongInfoItem(text: '曲名'),
          SongInfoItem(
            text: '作詞',
            start: const Duration(seconds: 2),
            end: const Duration(seconds: 8),
          ),
        ]),
      );
      expect(always, startsWith('Dialogue: 1,0:00:00.00,9:59:59.00,'));
      expect(always, isNot(contains(r'\fad')));
      expect(intro, startsWith('Dialogue: 1,0:00:02.00,0:00:08.00,'));
      expect(intro, contains(r'\fad(500,500)'));
    });

    test('place an item at any edge and scale it with the screen', () async {
      for (final (height, scale) in [(1080, 1.0), (2160, 2.0)]) {
        final events = _events(
          await _export([
            for (final position in SongInfoPosition.values)
              SongInfoItem(
                text: '曲名',
                position: position,
                horizontalMargin: 100,
                verticalMargin: 50,
                outlineWidth: 4,
              ),
          ], height: height),
        );
        expect(events, hasLength(6));
        final tags = {
          for (final event in events)
            RegExp(r'\\an(\d)').firstMatch(event)![1]: <double>[],
        };
        for (final event in events) {
          final (x, y) = _position(event);
          tags[RegExp(r'\\an(\d)').firstMatch(event)![1]]!.add(y);
          expect(x, switch (RegExp(r'\\an(\d)').firstMatch(event)![1]) {
            '4' => 104 * scale,
            '5' => 960 * scale,
            _ => 1816 * scale,
          });
        }
        expect(tags.keys, {'4', '5', '6'});
        for (final [top, bottom] in tags.values) {
          // Half of a 40 px letter and its outline from the margin.
          expect(top, closeTo(74 * scale, 6 * scale));
          expect(bottom, closeTo(1006 * scale, 6 * scale));
        }
      }
    });

    test('keep items apart that are shown together', () async {
      Future<Map<String, double>> tops(List<SongInfoItem> items) async => {
        for (final event in _events(await _export(items)))
          _textOf(event): _position(event).$2,
      };
      SongInfoItem item(
        String text, {
        SongInfoPosition position = SongInfoPosition.topLeft,
        int? start,
        int? end,
        int margin = 30,
      }) => SongInfoItem(
        text: text,
        position: position,
        verticalMargin: margin,
        start: start == null ? null : Duration(seconds: start),
        end: end == null ? null : Duration(seconds: end),
      );

      final together = await tops([
        item('曲名'),
        item('作詞', end: 10),
        item('作曲', start: 10),
        item('右', position: SongInfoPosition.topRight),
        item('遠く', margin: 300),
      ]);
      expect(together['作詞'], greaterThan(together['曲名']! + 48));
      // They take turns at the same place.
      expect(together['作曲'], together['作詞']);
      expect(together['右'], together['曲名']);
      expect(together['遠く'], closeTo(together['曲名']! + 270, 0.1));

      final bottom = await tops([
        item('上の行', position: SongInfoPosition.bottomLeft),
        item('下の行', position: SongInfoPosition.bottomLeft),
      ]);
      expect(bottom['上の行'], lessThan(bottom['下の行']! - 48));

      final lines = await tops([item('一\n二'), item('三')]);
      expect(lines['二'], greaterThan(lines['一']! + 48));
      expect(lines['三'], greaterThan(lines['二']! + 48));
    });

    test('use the look of each item', () async {
      final events = _events(
        await _export([
          SongInfoItem(
            text: '曲名',
            fontSize: 60,
            isBold: false,
            isItalic: true,
            textColor: const AssColorValue.solid(Color(0xFF112233)),
            outlineColor: const AssColorValue.solid(Color(0xFF445566)),
            decorationColor: const AssColorValue.solid(Color(0xFF778899)),
            outlineWidth: 3,
            decorationWidth: 8,
          ),
        ]),
      );
      final [decoration, text] = events;
      expect(decoration, startsWith('Dialogue: 0,'));
      expect(decoration, contains(r'\1c&H00998877&\3c&H00998877&\bord7.0'));
      expect(text, startsWith('Dialogue: 1,'));
      expect(text, contains(r'\1c&H00332211&\3c&H00665544&\bord3.0\blur0.0'));
      expect(text, contains(r'\b0\i1'));
    });

    test('draw a gradient in bands', () async {
      final events = _events(
        await _export([
          SongInfoItem(
            text: '曲名',
            textColor: const AssColorValue.gradient(
              color0: Color(0xFFFF0000),
              color100: Color(0xFF0000FF),
            ),
          ),
        ]),
      );
      expect(events.length, greaterThan(20));
      expect(events, everyElement(contains(r'\clip(0,')));
    });

    test('keep characters that mean something in ASS', () async {
      final [event] = _events(
        await _export([SongInfoItem(text: r'{\an5}A\NB')]),
      );
      expect(event, endsWith('\\{\\\u2060an5\\}A\\\u2060NB'));
    });
  });

  testWidgets('fonts of the items are prepared next to the lyrics font', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final documents = Directory.systemTemp.createTempSync('song_info_');
      addTearDown(() => documents.deleteSync(recursive: true));
      _mockDocuments(documents);
      final own = File(p.join(documents.path, 'Own.ttf'));
      File('assets/fonts/KosugiMaru-Regular.ttf').copySync(own.path);
      final font = FontFaceSelection(
        path: own.path,
        faceIndex: 0,
        displayName: 'Own',
        styleName: 'Regular',
      );
      final fonts = FontService();
      await fonts.prepareFontForRendering(otherFonts: [font, font]);
      final files = Directory(await fonts.getSandboxFontsDir()).listSync();
      expect(files, hasLength(2));
    });
  });

  group('the export page', () {
    late AssExportPageState state;
    AssExportSettings? exported;

    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 4; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 300));
      }
    }

    Future<void> pumpPage(WidgetTester tester) async {
      final documents = Directory.systemTemp.createTempSync('song_info_');
      addTearDown(() => documents.deleteSync(recursive: true));
      _mockDocuments(documents);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(400, 3000);
      addTearDown(tester.view.reset);
      state = AssExportPageState();
      exported = null;
      final avatars = SingerAvatarLibraryService();
      final fonts = FontLibraryService();
      final presets = ColorPresetLibraryService();
      addTearDown(avatars.dispose);
      addTearDown(fonts.dispose);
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
            onExport: (settings) async => exported = settings,
            avatarLibrary: avatars,
            fontLibrary: fonts,
            colorPresetLibrary: presets,
            pageState: state,
          ),
        ),
      );
      await settle(tester);
    }

    Future<List<SongInfoItem>> export(WidgetTester tester) async {
      await tester.tap(find.byTooltip('出力'));
      await settle(tester);
      exported = null;
      await tester.tap(find.text('ASS 字幕を出力'));
      for (var i = 0; i < 10 && exported == null; i++) {
        await settle(tester);
      }
      return exported!.songInfo;
    }

    Finder field(String label) => find.widgetWithText(TextField, label);

    final textField = find.widgetWithText(TextField, '例：曲名、アーティスト名');

    FilledButton applyButton(WidgetTester tester) =>
        tester.widget(find.widgetWithText(FilledButton, '適用'));

    testWidgets('shows nothing until it is turned on', (tester) async {
      await pumpPage(tester);
      expect(find.text('項目を追加'), findsNothing);
      expect(await export(tester), isEmpty);
    });

    testWidgets('the sample is beside the settings on a wide screen', (
      tester,
    ) async {
      await pumpPage(tester);
      await tester.tap(find.text('曲情報を表示'));
      await settle(tester);
      await tester.tap(find.text('項目を追加'));
      await settle(tester);
      await tester.enterText(textField, '曲名');
      await settle(tester);
      final sample = find.byType(AspectRatio);
      expect(
        tester.getBottomLeft(sample).dy,
        lessThan(tester.getTopLeft(textField).dy),
      );

      tester.view.physicalSize = const Size(1280, 720);
      await settle(tester);
      expect(
        tester.getTopRight(sample).dx,
        lessThan(tester.getTopLeft(textField).dx),
      );
      expect(find.text('曲名'), findsOneWidget);

      // The sample must be done with the folder before it is deleted.
      await tester.tap(find.text('適用'));
      await settle(tester);
      await settle(tester);
    });

    testWidgets('adds, edits, hides and removes items', (tester) async {
      await pumpPage(tester);
      await tester.tap(find.text('曲情報を表示'));
      await settle(tester);

      await tester.tap(find.text('項目を追加'));
      await settle(tester);
      // A page of its own, with the way back in its bar.
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.byType(BackButton), findsOneWidget);
      expect(applyButton(tester).onPressed, isNull);
      await tester.enterText(textField, '曲名');
      await tester.enterText(field('終了'), '12');
      await settle(tester);
      expect(find.text('00:12:50 の形式で入力してください'), findsOneWidget);
      expect(applyButton(tester).onPressed, isNull);
      await tester.enterText(field('終了'), '00:12:50');
      await tester.enterText(field('開始'), '00:20:00');
      await settle(tester);
      expect(find.text('開始より後にしてください'), findsOneWidget);
      expect(applyButton(tester).onPressed, isNull);
      await tester.enterText(field('開始'), '');
      await settle(tester);
      await tester.ensureVisible(find.text('斜体'));
      await tester.pump();
      await tester.tap(find.text('斜体'));
      await tester.tap(find.text('適用'));
      await settle(tester);
      expect(find.text('左上 · 最初 〜 00:12:50'), findsOneWidget);

      // A second item looks like the first.
      await tester.tap(find.text('項目を追加'));
      await settle(tester);
      await tester.enterText(textField, '歌手名');
      await settle(tester);
      await tester.tap(find.text('適用'));
      await settle(tester);

      var items = await export(tester);
      expect([for (final item in items) item.text], ['曲名', '歌手名']);
      expect([for (final item in items) item.isItalic], [true, true]);
      expect(items.last.end, const Duration(milliseconds: 12500));

      // Going back loses changes, but not without asking.
      await tester.tap(find.text('曲名'));
      await settle(tester);
      await tester.tap(find.byType(BackButton));
      await settle(tester);
      expect(textField, findsNothing);
      await tester.tap(find.text('曲名'));
      await settle(tester);
      await tester.enterText(textField, '別の曲');
      await settle(tester);
      await tester.tap(find.byType(BackButton));
      await settle(tester);
      await tester.tap(find.text('編集を続ける'));
      await settle(tester);
      expect(find.text('別の曲'), findsOneWidget);
      await tester.tap(find.byType(BackButton));
      await settle(tester);
      await tester.tap(find.text('破棄'));
      await settle(tester);
      expect(textField, findsNothing);
      expect(find.text('曲名'), findsOneWidget);

      await tester.tap(find.byTooltip('削除').last);
      await settle(tester);
      items = await export(tester);
      expect(items.single.text, '曲名');

      await tester.tap(find.text('曲情報を表示'));
      await settle(tester);
      expect(await export(tester), isEmpty);
    });
  });
}

void _mockDocuments(Directory documents) {
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
    ..setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => documents.path,
    )
    // The sample in the dialog cannot be rendered here.
    ..setMockMethodCallHandler(
      const MethodChannel('flutter.arthenica.com/ffmpeg_kit'),
      (_) async => null,
    )
    ..setMockMethodCallHandler(
      const MethodChannel('flutter.arthenica.com/ffmpeg_kit_event'),
      (_) async => null,
    );
}
