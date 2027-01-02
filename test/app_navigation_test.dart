import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yuukilyrics/l10n/generated/app_localizations.dart';
import 'package:yuukilyrics/widgets/app_navigation.dart';

void main() {
  late List<String> opened;

  Future<void> pump(WidgetTester tester, Size size) async {
    opened = [];
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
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
        home: AppNavigation(
          selectedPage: 0,
          onPageSelected: (page) => opened.add('$page'),
          onAbout: () => opened.add('about'),
          builder: (context, drawer) => Scaffold(
            drawer: drawer,
            appBar: AppBar(title: const Text('page')),
            body: const TextField(),
          ),
        ),
      ),
    );
  }

  testWidgets('a large screen has a navigation rail and no menu button', (
    tester,
  ) async {
    await pump(tester, const Size(1280, 720));
    final width = tester.getSize(find.byType(NavigationRail)).width;
    // 80, or more for the wide letters of the test font.
    expect(width, inInclusiveRange(80, 100));
    expect(tester.getTopLeft(find.byType(Scaffold)).dx, width);
    expect(tester.getSize(find.byType(Scaffold)).width, 1280 - width);
    expect(find.byType(DrawerButton), findsNothing);

    await tester.tap(find.text('ASS 出力'));
    await tester.tap(find.text('タイムタグ'));
    await tester.tap(find.byTooltip('アプリ情報'));
    expect(opened, ['1', '0', 'about']);
  });

  testWidgets('other screens keep the drawer', (tester) async {
    // Upright, and on its side.
    for (final size in const [Size(400, 860), Size(900, 400)]) {
      await pump(tester, size);
      expect(tester.getSize(find.byType(Scaffold)), size);
      expect(find.byType(NavigationRail), findsNothing);
      for (final label in ['ASS 出力', 'アプリ情報']) {
        await tester.tap(find.byType(DrawerButton));
        await tester.pumpAndSettle();
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
        expect(find.byType(NavigationDrawer), findsNothing);
      }
      expect(opened, ['1', 'about']);
    }
  });

  testWidgets('resizing the window keeps the state of the page', (
    tester,
  ) async {
    await pump(tester, const Size(1280, 720));
    await tester.enterText(find.byType(TextField), '歌詞');
    for (final width in [600.0, 1280.0]) {
      tester.view.physicalSize = Size(width, 720);
      await tester.pump();
      expect(find.text('歌詞'), findsOneWidget);
    }
  });
}
