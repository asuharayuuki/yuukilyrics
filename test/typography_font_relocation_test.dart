import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:yuukilyrics/services/typography_settings_service.dart';

void main() {
  late Directory root;
  late String fontsDirectory;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('font_relocation_');
    fontsDirectory = p.join(root.path, 'fonts');
    await Directory(fontsDirectory).create();
  });

  tearDown(() => root.delete(recursive: true));

  test('keeps a saved path that still exists', () async {
    final font = File(p.join(root.path, 'Elsewhere.ttf'))..writeAsBytesSync([]);
    expect(
      await TypographySettingsService.relocateFontPath(
        font.path,
        fontsDirectory,
      ),
      font.path,
    );
  });

  test('finds a moved library font by its file name', () async {
    final current = File(p.join(fontsDirectory, 'Moved.otf'))
      ..writeAsBytesSync([]);
    final stale = p.join(root.path, 'old-container', 'fonts', 'Moved.otf');
    expect(
      await TypographySettingsService.relocateFontPath(stale, fontsDirectory),
      current.path,
    );
  });

  test('leaves a missing font that is not in the library as it was', () async {
    final stale = p.join(root.path, 'gone', 'Missing.ttf');
    expect(
      await TypographySettingsService.relocateFontPath(stale, fontsDirectory),
      stale,
    );
    expect(
      await TypographySettingsService.relocateFontPath(null, fontsDirectory),
      isNull,
    );
  });
}
