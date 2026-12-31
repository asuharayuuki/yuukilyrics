import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:yuukilyrics/services/mobile_export_location.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'a shared file stays in the temporary folder whatever its name',
    () async {
      final folder = await Directory.systemTemp.createTemp('share');
      addTearDown(() => folder.delete(recursive: true));
      const channel = MethodChannel('plugins.flutter.io/path_provider');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            ..setMockMethodCallHandler(channel, (_) async => folder.path);
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

      for (final (name, expected) in [
        ('AC/DC.txt', 'AC_DC.txt'),
        ('../out.ass', '.._out.ass'),
        ('普通の名前.txt', '普通の名前.txt'),
      ]) {
        final file = await MobileExportLocation.temporaryFile(name);
        expect(p.basename(file.path), expected);
        expect(p.equals(file.parent.path, folder.path), isTrue);
        await file.writeAsString('歌詞');
      }
    },
  );
}
