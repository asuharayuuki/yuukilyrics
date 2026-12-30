import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:yuukilyrics/services/atomic_file_writer.dart';

void main() {
  test('serializes replacement writes and leaves no staging files', () async {
    final directory = await Directory.systemTemp.createTemp(
      'yuukilyrics_atomic_writer_',
    );
    addTearDown(() => directory.delete(recursive: true));
    final destination = File('${directory.path}/settings.json');
    await destination.writeAsString('original');

    await Future.wait([
      AtomicFileWriter.writeString(destination, 'first'),
      AtomicFileWriter.writeString(destination, 'second'),
      AtomicFileWriter.writeString(destination, 'third'),
    ]);

    expect(await destination.readAsString(), 'third');
    expect(
      await directory
          .list()
          .where(
            (entry) =>
                entry.path.contains('.tmp.') || entry.path.contains('.bak.'),
          )
          .toList(),
      isEmpty,
    );
  });

  group('when the staging file cannot be used', () {
    late File destination;
    setUp(() async {
      final directory = await Directory.systemTemp.createTemp('atomic_');
      addTearDown(() => directory.delete(recursive: true));
      destination = File('${directory.path}/lyrics.txt');
      await destination.writeAsString('original');
    });

    Future<void> write({required int errorCode, required bool canCreate}) =>
        IOOverrides.runZoned(
          () => AtomicFileWriter.writeString(
            destination,
            'new',
            allowDirectFallback: true,
          ),
          createFile: (path) => path.contains('.tmp.')
              ? _FailingFile(path, errorCode, canCreate: canCreate)
              : Zone.root.run(() => File(path)),
        );

    for (final canCreate in [false, true]) {
      test('a full disk leaves the file as it was '
          '(staging file created: $canCreate)', () async {
        await expectLater(
          write(errorCode: 28, canCreate: canCreate),
          throwsA(isA<FileSystemException>()),
        );
        expect(await destination.readAsString(), 'original');
      });
    }

    test('a folder without write access is written to directly', () async {
      await write(errorCode: 1, canCreate: false);
      expect(await destination.readAsString(), 'new');
    });
  });
}

class _FailingFile implements File {
  _FailingFile(this.path, this.errorCode, {required this.canCreate});

  @override
  final String path;
  final int errorCode;
  final bool canCreate;

  Never _fail() =>
      throw FileSystemException('failed', path, OSError('', errorCode));

  @override
  Future<File> create({bool recursive = false, bool exclusive = false}) async =>
      canCreate ? this : _fail();

  @override
  Future<bool> exists() async => false;

  @override
  dynamic noSuchMethod(Invocation invocation) => _fail();
}
