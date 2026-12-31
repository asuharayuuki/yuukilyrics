import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Where mobile exports go so that the user can find them without the app.
///
/// On iOS, the app's Documents folder is shown in the Files app under
/// "On My iPhone > yuukilyrics" (UIFileSharingEnabled and
/// LSSupportsOpeningDocumentsInPlace in Info.plist). Android videos go to
/// the shared Movies folder through the gallery instead (see
/// showExportedVideoDialog).
class MobileExportLocation {
  const MobileExportLocation._();

  /// A file named [fileName] in the iOS Files-app folder. An existing file
  /// is never replaced: ` (1)`, ` (2)`, … is added before the extension.
  static Future<File> uniqueFilesAppFile(String fileName) async {
    final directory = await getApplicationDocumentsDirectory();
    return uniqueFileIn(directory, fileName);
  }

  static Future<File> uniqueFileIn(Directory directory, String fileName) async {
    final safeName = sanitizeFileName(fileName);
    final base = p.basenameWithoutExtension(safeName);
    final extension = p.extension(safeName);
    var candidate = File(p.join(directory.path, safeName));
    for (var suffix = 1; await candidate.exists(); suffix++) {
      candidate = File(p.join(directory.path, '$base ($suffix)$extension'));
    }
    return candidate;
  }

  /// A file for sharing under [fileName] in the temporary folder.
  static Future<File> temporaryFile(String fileName) async {
    final directory = await getTemporaryDirectory();
    return File(p.join(directory.path, sanitizeFileName(fileName)));
  }

  /// Moves [source] to [destination], copying when a rename is not possible
  /// (for example, across volumes).
  static Future<File> move(File source, File destination) async {
    try {
      return await source.rename(destination.path);
    } on FileSystemException {
      final copy = await source.copy(destination.path);
      try {
        await source.delete();
      } catch (_) {}
      return copy;
    }
  }

  /// Replaces path separators and characters that file systems reject, so a
  /// name typed in the export dialog cannot point outside the folder.
  static String sanitizeFileName(String fileName) {
    final cleaned = fileName
        .replaceAll(RegExp(r'[/\\:*?"<>|\x00-\x1F]'), '_')
        .trim();
    if (cleaned.isEmpty || cleaned == '.' || cleaned == '..') {
      return '_$cleaned';
    }
    return cleaned;
  }
}
