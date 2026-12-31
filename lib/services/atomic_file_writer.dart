import 'dart:io';

import 'package:path/path.dart' as p;

/// Replaces files so that a crash or failed write never leaves the
/// destination truncated or missing.
///
/// New contents are written to a sibling staging file, which is then renamed
/// over the destination, so there is a complete file at that path throughout.
/// Writes to the same path are serialized.
class AtomicFileWriter {
  AtomicFileWriter._();

  static final Map<String, Future<void>> _writeTails = {};

  /// Writes [contents] to [destination].
  ///
  /// Set [allowDirectFallback] for paths the user picked in a save dialog:
  /// a sandboxed app (e.g. on macOS) may only write that exact file and
  /// cannot create the staging file next to it. The write then goes straight
  /// to the destination instead of failing. A full disk never leads there: the
  /// existing file would be emptied and then could not be written.
  static Future<void> writeString(
    File destination,
    String contents, {
    bool allowDirectFallback = false,
  }) => _serialized(
    destination,
    () => _writeNow(
      destination,
      (file) => file.writeAsString(contents, flush: true),
      allowDirectFallback: allowDirectFallback,
    ),
  );

  /// Byte counterpart of [writeString].
  static Future<void> writeBytes(
    File destination,
    List<int> bytes, {
    bool allowDirectFallback = false,
  }) => _serialized(
    destination,
    () => _writeNow(
      destination,
      (file) => file.writeAsBytes(bytes, flush: true),
      allowDirectFallback: allowDirectFallback,
    ),
  );

  /// Moves an already-written [staged] file onto [destination]. On failure
  /// the previous destination is kept and [staged] is removed.
  static Future<void> install(File staged, File destination) =>
      _serialized(destination, () async {
        try {
          await _swapIn(staged, destination);
        } finally {
          await _deleteQuietly(staged);
        }
      });

  /// Has [write] fill a new file, which then replaces [destination]. The
  /// previous destination stays as it is until [write] is done, and for good
  /// when that throws. For contents that take long to write.
  ///
  /// The new file has the extension of [destination] and lies next to it.
  /// Where a sandbox allows only [destination] itself, it is made in
  /// [fallbackDirectory] and copied over at the end.
  static Future<void> replaceWith(
    File destination,
    Future<void> Function(File staged) write, {
    required Directory fallbackDirectory,
  }) async {
    final existed = await destination.exists();
    if (existed) {
      // A file that is read-only or locked should fail now, not at the end.
      await (await destination.open(mode: FileMode.append)).close();
    }
    final stamp = DateTime.now().microsecondsSinceEpoch;
    final extension = p.extension(destination.path);
    var staged = File(
      '${p.withoutExtension(destination.path)}.tmp.$stamp$extension',
    );
    var isSibling = true;
    var isReserved = false;
    try {
      try {
        await staged.create();
      } on FileSystemException catch (error) {
        if (_isOutOfSpace(error)) rethrow;
        if (!existed) {
          // Throws where the folder is not writable at all.
          await destination.create();
          isReserved = true;
        }
        isSibling = false;
        staged = File(
          p.join(fallbackDirectory.path, 'yuukilyrics_$stamp$extension'),
        );
      }
      await write(staged);
      if (isSibling) {
        await install(staged, destination);
      } else {
        await _serialized(destination, () => staged.copy(destination.path));
      }
      isReserved = false;
    } finally {
      await _deleteQuietly(staged);
      if (isReserved) await _deleteQuietly(destination);
    }
  }

  static Future<void> _serialized(
    File destination,
    Future<void> Function() write,
  ) {
    final path = destination.absolute.path;
    final previous = _writeTails[path] ?? Future<void>.value();
    late final Future<void> operation;
    operation = () async {
      try {
        await previous;
      } catch (_) {
        // A failed write must not permanently block later saves.
      }
      await write();
    }();
    _writeTails[path] = operation;
    return operation.whenComplete(() {
      if (identical(_writeTails[path], operation)) {
        _writeTails.remove(path);
      }
    });
  }

  static Future<void> _writeNow(
    File destination,
    Future<void> Function(File file) writeContents, {
    required bool allowDirectFallback,
  }) async {
    final stamp = DateTime.now().microsecondsSinceEpoch;
    final temporary = File('${destination.path}.tmp.$stamp');
    try {
      await temporary.create();
    } on FileSystemException catch (error) {
      if (!allowDirectFallback || _isOutOfSpace(error)) rethrow;
      await writeContents(destination);
      return;
    }
    try {
      await writeContents(temporary);
      await _swapIn(temporary, destination);
    } finally {
      await _deleteQuietly(temporary);
    }
  }

  /// ENOSPC, EDQUOT (Linux and Apple) and the Windows codes for a full disk
  /// or quota. None of them means anything likelier on another system.
  static bool _isOutOfSpace(FileSystemException error) =>
      const {28, 122, 69, 39, 112, 1295}.contains(error.osError?.errorCode);

  /// Puts back the newest backup of [destination] if a crash during a write
  /// left only that. Earlier versions, and the fallback in [_swapIn], set the
  /// existing file aside for a moment.
  static Future<void> restoreInterrupted(File destination) =>
      _serialized(destination, () async {
        if (await destination.exists()) return;
        final directory = destination.parent;
        if (!await directory.exists()) return;
        final prefix = '${p.basename(destination.path)}.bak.';
        File? newest;
        var newestStamp = -1;
        await for (final entity in directory.list(followLinks: false)) {
          final name = p.basename(entity.path);
          if (entity is! File || !name.startsWith(prefix)) continue;
          final stamp = int.tryParse(name.substring(prefix.length)) ?? -1;
          if (stamp <= newestStamp) continue;
          newest = entity;
          newestStamp = stamp;
        }
        await newest?.rename(destination.path);
      });

  static Future<void> _swapIn(File replacement, File destination) async {
    try {
      await replacement.rename(destination.path);
      return;
    } on FileSystemException {
      // Windows may refuse to rename over an existing file. Set that one
      // aside there instead.
      if (!Platform.isWindows ||
          !await destination.exists() ||
          !await replacement.exists()) {
        rethrow;
      }
    }
    final stamp = DateTime.now().microsecondsSinceEpoch;
    final backup = File('${destination.path}.bak.$stamp');
    await destination.rename(backup.path);
    try {
      await replacement.rename(destination.path);
    } catch (_) {
      if (!await destination.exists() && await backup.exists()) {
        await backup.rename(destination.path);
      }
      rethrow;
    }
    // A leftover backup is harmless; the new contents are already in place.
    await _deleteQuietly(backup);
  }

  static Future<void> _deleteQuietly(File file) async {
    try {
      if (await file.exists()) await file.delete();
    } catch (_) {}
  }
}
