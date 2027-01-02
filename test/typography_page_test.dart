import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yuukilyrics/l10n/generated/app_localizations.dart';
import 'package:yuukilyrics/screens/ass_export_screen.dart';
import 'package:yuukilyrics/services/color_preset_library_service.dart';
import 'package:yuukilyrics/services/font_library_service.dart';
import 'package:yuukilyrics/services/singer_avatar_library_service.dart';

void main() {
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 4; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 300));
    }
  }

  Future<void> pumpPage(WidgetTester tester) async {
    final documents = Directory.systemTemp.createTempSync('typography_');
    addTearDown(() => documents.deleteSync(recursive: true));
    tester.binding.defaultBinaryMessenger
      ..setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (_) async => documents.path,
      )
      // The sample cannot be rendered here.
      ..setMockMethodCallHandler(
        const MethodChannel('flutter.arthenica.com/ffmpeg_kit'),
        (_) async => null,
      )
      ..setMockMethodCallHandler(
        const MethodChannel('flutter.arthenica.com/ffmpeg_kit_event'),
        (_) async => null,
      );
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(400, 3000);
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
        home: AssExportScreen(
          onExport: (_) async {},
          avatarLibrary: avatars,
          fontLibrary: fonts,
          colorPresetLibrary: presets,
          pageState: AssExportPageState(),
        ),
      ),
    );
    await settle(tester);
  }

  final apply = find.widgetWithText(FilledButton, '適用');

  Future<void> open(WidgetTester tester) async {
    await tester.tap(find.text('文字スタイル'));
    for (var i = 0; i < 10 && apply.evaluate().isEmpty; i++) {
      await settle(tester);
    }
    // The page opens once its fonts are ready and takes no input until then.
    await settle(tester);
    expect(apply, findsOneWidget);
    expect(find.byType(AlertDialog), findsNothing);
  }

  testWidgets('the text style has a page of its own', (tester) async {
    await pumpPage(tester);
    final before = find.textContaining('飾り 10 px');
    expect(before, findsOneWidget);

    // Nothing to ask about without a change. The sample's own button is none.
    await open(tester);
    await tester.tap(find.byTooltip('歌手アイコンを表示'));
    await settle(tester);
    await tester.tap(find.byType(BackButton));
    await settle(tester);
    expect(apply, findsNothing);

    await open(tester);
    final decoration = find.byType(Slider).at(2);
    await tester.drag(decoration, const Offset(400, 0));
    await settle(tester);
    expect(find.text('30 px'), findsOneWidget);
    await tester.tap(find.byType(BackButton));
    await settle(tester);
    await tester.tap(find.text('破棄'));
    await settle(tester);
    expect(before, findsOneWidget);

    await open(tester);
    await tester.drag(decoration, const Offset(400, 0));
    await settle(tester);
    await tester.tap(apply);
    await settle(tester);
    expect(find.textContaining('飾り 30 px'), findsOneWidget);

    await open(tester);
    await tester.tap(find.text('デフォルトに戻す'));
    await settle(tester);
    await tester.tap(apply);
    await settle(tester);
    expect(before, findsOneWidget);
    await settle(tester);
  });
}
