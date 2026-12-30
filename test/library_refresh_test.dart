import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:yuukilyrics/services/font_library_service.dart';
import 'package:yuukilyrics/services/singer_avatar_library_service.dart';

const _font = 'assets/fonts/KosugiMaru-Regular.ttf';

void main() {
  late Directory root;
  late String current;
  // What a scan sees that listed the folder before the change.
  late String before;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('yuuki_library_');
    addTearDown(() => root.delete(recursive: true));
    current = (await Directory(p.join(root.path, 'current')).create()).path;
    before = (await Directory(p.join(root.path, 'before')).create()).path;
  });

  group('a change made during a scan shows up', () {
    test('after importing a font', () async {
      final library = _Fonts(before);
      addTearDown(library.dispose);
      final gate = Completer<void>();
      library.gate = gate.future;
      final scan = library.refresh();
      library
        ..directory = current
        ..gate = null;

      final import = library.importFont(sourcePath: _font);
      // The scan ends only once the import waits for it.
      final installed = File(p.join(current, p.basename(_font)));
      while (!installed.existsSync()) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      await Future<void>.delayed(const Duration(milliseconds: 100));
      gate.complete();

      final asset = await import;
      await scan;
      expect(library.assets.single.path, asset.path);
    });

    test('after deleting a font', () async {
      await File(_font).copy(p.join(current, 'a.ttf'));
      await File(_font).copy(p.join(before, 'a.ttf'));
      final library = _Fonts(current);
      addTearDown(library.dispose);
      await library.refresh();
      final asset = library.assets.single;

      library.directory = before;
      final scan = library.refresh();
      library.directory = current;
      await library.deleteAsset(asset);
      await scan;
      expect(library.assets, isEmpty);
    });

    test('after deleting a singer icon', () async {
      await File(p.join(current, '歌手.png')).writeAsBytes([1]);
      await File(p.join(before, '歌手.png')).writeAsBytes([1]);
      final library = _Avatars(current);
      addTearDown(library.dispose);
      await library.refresh();
      final asset = library.assets.single;

      library.directory = before;
      final scan = library.refresh();
      library.directory = current;
      await library.deleteAsset(asset);
      await scan;
      expect(library.assets, isEmpty);
    });
  });

  group('a font replaced by one whose name differs in case stays', () {
    Future<void> replace() async {
      await File(_font).copy(p.join(current, 'font.ttf'));
      final source = await File(_font).copy(p.join(root.path, 'Font.ttf'));
      final library = _Fonts(current);
      addTearDown(library.dispose);
      await library.refresh();

      await library.importFont(sourcePath: source.path, replaceExisting: true);
      expect(library.assets, hasLength(1));
      expect(Directory(current).listSync(), hasLength(1));
    }

    test('on this file system', replace);

    test('where case makes no difference', () {
      // Like macOS: both spellings are the one file in the library.
      String stored(String path) => path == p.join(current, 'Font.ttf')
          ? p.join(current, 'font.ttf')
          : path;
      return IOOverrides.runZoned(
        replace,
        createFile: (path) => Zone.root.run(() => File(stored(path))),
        fseIdentical: (a, b) => Zone.root.run(
          () => FileSystemEntity.identical(stored(a), stored(b)),
        ),
      );
    });
  });
}

class _Fonts extends FontLibraryService {
  _Fonts(this.directory);

  String directory;
  Future<void>? gate;

  @override
  Future<String> getLibraryDirectory() async {
    final result = directory;
    await gate;
    return result;
  }
}

class _Avatars extends SingerAvatarLibraryService {
  _Avatars(this.directory);

  String directory;

  @override
  Future<String> getLibraryDirectory() async => directory;
}
