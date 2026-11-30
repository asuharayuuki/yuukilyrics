// Guards against "Failed to update ui::AXTree, error: N will not be in the
// tree and is not the new root" on desktop.
//
// The desktop AccessibilityBridge feeds each semantics update into
// ui::AXTree, which rejects the whole update when a node in it is not
// reachable from the root through childrenInTraversalOrder. These tests
// record the updates the framework sends and replay them through that rule.
// See lib/widgets/overlay_portal_semantics.dart for the cause.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yuukilyrics/l10n/generated/app_localizations.dart';
import 'package:yuukilyrics/screens/ass_export_screen.dart';
import 'package:yuukilyrics/services/color_preset_library_service.dart';
import 'package:yuukilyrics/services/font_library_service.dart';
import 'package:yuukilyrics/services/singer_avatar_library_service.dart';
import 'package:yuukilyrics/widgets/overlay_portal_semantics.dart';

/// Records `updateNode(id, childrenInTraversalOrder)` calls; [build] hands
/// the finished update to [onUpdate] while the framework state still matches.
class _RecordingUpdateBuilder implements ui.SemanticsUpdateBuilder {
  _RecordingUpdateBuilder(this.onUpdate);

  final void Function(Map<int, List<int>> nodes) onUpdate;
  final Map<int, List<int>> _nodes = {};

  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.memberName == #updateNode) {
      _nodes[invocation.namedArguments[#id] as int] = List<int>.from(
        invocation.namedArguments[#childrenInTraversalOrder] as Iterable<int>,
      );
      return null;
    }
    if (invocation.memberName == #build) {
      onUpdate(_nodes);
      return ui.SemanticsUpdateBuilder().build();
    }
    return null;
  }
}

class _RecordingBinding extends AutomatedTestWidgetsFlutterBinding {
  final _AxTreeModel tree = _AxTreeModel();

  @override
  ui.SemanticsUpdateBuilder createSemanticsUpdateBuilder() =>
      _RecordingUpdateBuilder(tree.apply);
}

/// The part of ui::AXTree's update check that matters here: after an update,
/// every node it contains must be reachable from the root (id 0).
class _AxTreeModel {
  final Map<int, List<int>> _children = {};
  final List<int> orphans = [];

  void reset() {
    _children.clear();
    orphans.clear();
  }

  void apply(Map<int, List<int>> update) {
    _children.addAll(update);
    final reachable = <int>{};
    void walk(int id) {
      if (!reachable.add(id)) return;
      _children[id]?.forEach(walk);
    }

    if (_children.containsKey(0)) walk(0);
    orphans.addAll(update.keys.where((id) => !reachable.contains(id)));
    _children.removeWhere((id, _) => !reachable.contains(id));
  }
}

late final _RecordingBinding _binding;

Widget _app(Widget home) => MaterialApp(
  localizationsDelegates: const [
    AppLocalizations.delegate,
    GlobalMaterialLocalizations.delegate,
    GlobalWidgetsLocalizations.delegate,
    GlobalCupertinoLocalizations.delegate,
  ],
  supportedLocales: AppLocalizations.supportedLocales,
  locale: const Locale('ja'),
  home: home,
);

Widget _slider({required bool isolated}) {
  final slider = Slider(value: 0.5, label: '50', onChanged: (_) {});
  return isolated ? OverlayPortalSemanticsBoundary(child: slider) : slider;
}

/// Two sliders in one card, then a dialog containing a slider.
Future<List<int>> _pumpSliderScenario(
  WidgetTester tester, {
  required bool isolated,
}) async {
  _binding.tree.reset();
  await tester.pumpWidget(
    _app(
      Scaffold(
        body: Builder(
          builder: (context) => Column(
            children: [
              Card(
                child: Column(
                  children: [
                    _slider(isolated: isolated),
                    _slider(isolated: isolated),
                  ],
                ),
              ),
              TextButton(
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (_) =>
                      AlertDialog(content: _slider(isolated: isolated)),
                ),
                child: const Text('open'),
              ),
            ],
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return List.of(_binding.tree.orphans);
}

void main() {
  // Must exist before testWidgets creates the default test binding.
  _binding = _RecordingBinding();

  testWidgets('isolated sliders keep every semantics node attached', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    expect(await _pumpSliderScenario(tester, isolated: true), isEmpty);
    handle.dispose();
  });

  testWidgets(
    'bare sliders still orphan nodes (remove the workaround once this fails)',
    (tester) async {
      final handle = tester.ensureSemantics();
      // Flutter 3.50 drops a second portal identifier folded into one node,
      // and drops a dialog's semantics while it fades in from opacity 0.
      // When this starts failing, the framework has been fixed and
      // OverlayPortalSemanticsBoundary can be removed.
      expect(await _pumpSliderScenario(tester, isolated: false), isNotEmpty);
      handle.dispose();
    },
  );

  testWidgets('ASS export screen and its text style dialog stay attached', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final tmp = Directory.systemTemp.createTempSync('semantics_tree');
    addTearDown(() {
      // Windows may still hold files the font services opened.
      try {
        tmp.deleteSync(recursive: true);
      } on FileSystemException catch (_) {}
    });
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (_) async => tmp.path,
        );
    tester.view.physicalSize = const Size(900, 2200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    _binding.tree.reset();

    await tester.pumpWidget(
      _app(
        AssExportScreen(
          onExport: (_) async {},
          avatarLibrary: _NoopAvatarLibrary(),
          fontLibrary: FontLibraryService(),
          colorPresetLibrary: ColorPresetLibraryService(),
          pageState: AssExportPageState(),
        ),
      ),
    );
    await tester.pump();

    // Dragging shows the value indicator through the slider's OverlayPortal.
    final drag = await tester.startGesture(
      tester.getCenter(find.byType(Slider).last),
    );
    await drag.moveBy(const Offset(60, 0));
    await tester.pump();
    await drag.up();
    await tester.pump(const Duration(seconds: 1));

    // The text style dialog builds eleven sliders while fading in. Opening it
    // prepares fonts on the file system, so let real time pass.
    await tester.tap(find.text('文字スタイル'));
    for (
      var i = 0;
      i < 20 && find.byType(AlertDialog).evaluate().isEmpty;
      i++
    ) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.byType(AlertDialog), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));

    expect(_binding.tree.orphans, isEmpty);
    handle.dispose();
  });
}

class _NoopAvatarLibrary extends SingerAvatarLibraryService {
  @override
  Future<void> refresh() async {}
}
