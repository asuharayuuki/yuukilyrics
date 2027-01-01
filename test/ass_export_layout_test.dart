import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yuukilyrics/l10n/generated/app_localizations.dart';
import 'package:yuukilyrics/screens/ass_export_screen.dart';
import 'package:yuukilyrics/screens/font_library_screen.dart';
import 'package:yuukilyrics/services/color_preset_library_service.dart';
import 'package:yuukilyrics/services/font_library_service.dart';
import 'package:yuukilyrics/services/singer_avatar_library_service.dart';

void main() {
  Future<void> pumpPage(WidgetTester tester, double width) async {
    final documents = Directory.systemTemp.createTempSync('documents_');
    addTearDown(() => documents.deleteSync(recursive: true));
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => documents.path,
    );
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = Size(width, 2400);
    addTearDown(tester.view.reset);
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
        home: Builder(
          builder: (context) => AssExportScreen(
            onExport: (_) async {},
            onManageFonts: () => Navigator.of(context).push<void>(
              MaterialPageRoute(
                builder: (_) => FontLibraryScreen(library: fonts),
              ),
            ),
            avatarLibrary: avatars,
            fontLibrary: fonts,
            colorPresetLibrary: presets,
            pageState: AssExportPageState(),
          ),
        ),
      ),
    );
    await settle(tester);
  }

  const sections = ['配色', '歌手', '文字', '画面', '表示効果', '曲情報'];
  List<Offset> positions(WidgetTester tester) => [
    for (final title in sections) tester.getTopLeft(find.text(title)),
  ];

  testWidgets('the sections are stacked on a phone', (tester) async {
    await pumpPage(tester, 360);
    final places = positions(tester);
    expect({for (final place in places) place.dx}, hasLength(1));
    for (var index = 1; index < places.length; index++) {
      expect(places[index].dy, greaterThan(places[index - 1].dy));
    }
  });

  testWidgets('the sections stand in two columns in a wide window', (
    tester,
  ) async {
    await pumpPage(tester, 1280);
    final [colors, singers, text, screen, effects, songInfo] = positions(
      tester,
    );
    expect({colors.dx, singers.dx, effects.dx, songInfo.dx}, hasLength(1));
    expect({text.dx, screen.dx}, hasLength(1));
    expect(text.dx, greaterThan(colors.dx));
    expect(text.dy, colors.dy);
  });

  testWidgets('the font library opens from a row of its own', (tester) async {
    await pumpPage(tester, 360);
    await tester.tap(find.text('フォントライブラリ'));
    await settle(tester);
    expect(find.byType(FontLibraryScreen), findsOneWidget);
    await tester.tap(find.byType(BackButton));
    await settle(tester);
    expect(find.byType(FontLibraryScreen), findsNothing);
  });
}

Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 4; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 300));
  }
}
