import 'dart:io';

import 'package:flutter/material.dart';
import 'package:gal/gal.dart';
import 'package:share_plus/share_plus.dart';

import '../l10n/l10n.dart';

/// Shows the result of a mobile video export with share (and, on Android,
/// gallery) actions that stay available until the user closes the dialog.
///
/// With [saveToGallery], the video at [videoPath] is first copied into the
/// device's shared Movies folder (no album: an album would put it under
/// Pictures), where file managers and other apps can see it and it survives
/// uninstalling this one. The sandbox copy is then removed once the dialog
/// closes. If the gallery save fails (for example, permission denied), the
/// sandbox copy is kept so it can still be shared.
///
/// Otherwise [savedLocation] describes where the video already is.
Future<void> showExportedVideoDialog(
  BuildContext context, {
  required String videoPath,
  required String shareFileName,
  required bool saveToGallery,
  String? savedLocation,
}) async {
  final l10n = context.l10n;
  var savedToGallery = false;
  String message;

  if (saveToGallery) {
    try {
      final hasAccess = // `toAlbum` makes Android 10 ask for the storage permission too;
          // without it Gal assumes access there and the save can fail.
          await Gal.hasAccess(toAlbum: true) ||
          await Gal.requestAccess(toAlbum: true);
      if (!hasAccess) throw const _GalleryAccessDenied();
      await Gal.putVideo(videoPath);
      savedToGallery = true;
      message = l10n.videoSavedToMoviesFolder;
    } on GalException catch (error) {
      debugPrint('Saving video to gallery failed: $error');
      message = l10n.videoGallerySaveFailed(error.type.message);
    } catch (error) {
      debugPrint('Saving video to gallery failed: $error');
      message = l10n.videoGallerySaveFailed(error);
    }
  } else {
    message = l10n.videoSaved(savedLocation ?? videoPath);
  }

  if (!context.mounted) return;
  await showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(l10n.videoExportComplete),
      content: Text(message),
      actions: [
        if (savedToGallery)
          TextButton.icon(
            onPressed: () => Gal.open(),
            icon: const Icon(Icons.photo_library_outlined),
            label: Text(l10n.openGallery),
          ),
        TextButton.icon(
          onPressed: () => SharePlus.instance.share(
            ShareParams(
              files: [XFile(videoPath)],
              subject: l10n.hardsubVideoShareSubject(shareFileName),
            ),
          ),
          icon: const Icon(Icons.share),
          label: Text(l10n.share),
        ),
        FilledButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: Text(l10n.close),
        ),
      ],
    ),
  );

  if (savedToGallery) {
    try {
      await File(videoPath).delete();
    } catch (_) {
      // Leftover exports are removed by the startup temp cleanup.
    }
  }
}

class _GalleryAccessDenied implements Exception {
  const _GalleryAccessDenied();

  @override
  String toString() => GalExceptionType.accessDenied.message;
}
