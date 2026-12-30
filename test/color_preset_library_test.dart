import 'dart:io';

import 'package:charset/charset.dart' show shiftJis;
import 'package:flutter_test/flutter_test.dart';
import 'package:yuukilyrics/models/color_preset_asset.dart';
import 'package:yuukilyrics/services/color_preset_library_service.dart';

const _colors = '#111111 | #222222 | #333333 | #444444 | #555555 | #666666 |';

ColorPresetAsset _preset(String name) {
  final color = ColorPresetValue.solid(0xFF000000);
  return ColorPresetAsset(
    name: name,
    sungTextColor: color,
    sungOutlineColor: color,
    sungDecorationColor: color,
    unsungTextColor: color,
    unsungOutlineColor: color,
    unsungDecorationColor: color,
  );
}

void main() {
  late File file;
  late ColorPresetLibraryService library;

  setUp(() async {
    final directory = await Directory.systemTemp.createTemp('yuuki_presets_');
    addTearDown(() => directory.delete(recursive: true));
    file = File('${directory.path}/color_presets.md');
    library = _Library(file.path);
    addTearDown(library.dispose);
  });

  List<String> names() => [for (final preset in library.presets) preset.name];

  test('reads a file saved as Shift_JIS', () async {
    await file.writeAsBytes(shiftJis.encode('| 歌手 | $_colors\n'));
    await library.load();
    expect(names(), ['歌手']);
  });

  test('never writes over a file that cannot be read', () async {
    final bytes = [...'| '.codeUnits, 0xFF, 0x81, ...' | $_colors'.codeUnits];
    await file.writeAsBytes(bytes);
    await expectLater(library.load(), throwsFormatException);
    await expectLater(library.save(_preset('new')), throwsFormatException);
    await expectLater(library.delete(_preset('x')), throwsFormatException);
    expect(await file.readAsBytes(), bytes);
  });

  test('saving before loading keeps the presets of the file', () async {
    await file.writeAsString('| old | $_colors\n');
    await library.save(_preset('new'));
    await library.load();
    expect(names(), ['old', 'new']);
  });

  test('keeps rows with mistakes until they are replaced', () async {
    final typo = '| typo | ${_colors.replaceFirst('#111111', '#11111')}';
    await file.writeAsString('| ok | $_colors\n$typo\n');
    await library.load();
    await library.save(_preset('new'));
    await library.load();
    expect(names(), ['ok', 'new']);
    expect(await library.readMarkdown(), contains(typo));

    await library.save(_preset('typo'));
    await library.load();
    expect(names(), ['ok', 'new', 'typo']);
    expect(await file.readAsString(), isNot(contains(typo)));
  });

  test('names that differ in case are different presets', () async {
    await library.save(_preset('A'));
    await library.save(_preset('a'));
    await library.load();
    expect(names(), ['A', 'a']);
  });

  test('loads and saves at the same time lose no preset', () async {
    await library.save(_preset('old'));
    final expected = ['old'];
    for (var i = 0; i < 50; i++) {
      expected.add('$i');
      await Future.wait([
        library.load(),
        library.save(_preset('$i')),
        library.load(),
      ]);
      expect(names(), expected);
    }
    await library.load();
    expect(names(), expected);
  });

  test('a failed load does not block later operations', () async {
    await file.writeAsBytes([0xFF, 0x81]);
    await expectLater(library.load(), throwsFormatException);
    await file.writeAsString('| ok | $_colors\n');
    await library.save(_preset('new'));
    expect(names(), ['ok', 'new']);
  });

  test('a save that was cut short does not lose the presets', () async {
    await File('${file.path}.bak.1').writeAsString('| older | $_colors\n');
    await File('${file.path}.bak.20').writeAsString('| newer | $_colors\n');
    await library.load();
    expect(names(), ['newer']);
    expect(await file.exists(), isTrue);
  });
}

class _Library extends ColorPresetLibraryService {
  _Library(this.path);

  final String path;

  @override
  Future<String> getFilePath() async => path;
}
