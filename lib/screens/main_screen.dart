import '../utils/constants.dart';
import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:path/path.dart' as p;
import '../services/atomic_file_writer.dart';
import '../services/ffmpeg_service.dart';
import '../services/font_service.dart';
import '../services/mobile_export_location.dart';
import '../services/project_file.dart';
import '../services/text_file_decoder.dart';
import '../widgets/timeline_waveform.dart';
import '../widgets/lyrics_editor.dart';
import '../widgets/plain_lyrics_editor.dart';
import '../widgets/timing_layout.dart';
import '../widgets/toolbar_area.dart';
import '../widgets/tagging_button.dart';
import '../widgets/exported_video_dialog.dart';
import '../widgets/update_check_dialog.dart';
import '../services/media_player_service.dart';
import '../services/waveform_extractor.dart';
import '../services/waveform_extractor_router.dart';
import '../services/lyrics_state_service.dart';
import 'package:share_plus/share_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'dart:async';
import 'dart:io';
import 'dart:convert';
import 'dart:typed_data';
import 'ass_export_screen.dart';
import 'font_library_screen.dart';
import '../services/ass_exporter.dart';
import '../services/font_library_service.dart';
import '../services/singer_avatar_library_service.dart';
import '../services/color_preset_library_service.dart';
import '../services/escape_pod_service.dart';
import '../services/update_check_service.dart';
import 'package:url_launcher/url_launcher.dart';
import '../l10n/l10n.dart';

class MainScreen extends StatefulWidget {
  const MainScreen({super.key});

  @override
  State<MainScreen> createState() => _MainScreenState();
}

class _MainScreenState extends State<MainScreen> {
  bool _isTextMode = false;
  bool _isPlainTextMode = false;
  late final MediaPlayerService _mediaPlayer;
  late final LyricsStateService _lyricsState;
  late final SingerAvatarLibraryService _avatarLibrary;
  late final FontLibraryService _fontLibrary;
  late final ColorPresetLibraryService _colorPresetLibrary;
  final AssExportPageState _assExportPageState = AssExportPageState();
  final TimelineWaveformPageState _timelinePageState =
      TimelineWaveformPageState();
  final LyricsEditorPageState _lyricsEditorPageState = LyricsEditorPageState();
  final ToolbarAreaPageState _toolbarPageState = ToolbarAreaPageState();
  final PageStorageBucket _pageStorageBucket = PageStorageBucket();
  WaveformData? _waveformData;
  bool _isLoadingMedia = false;
  bool _isDraggingFiles = false;
  String? _mediaFilePath;
  Uint8List? _mediaSecurityScopedBookmark;
  int _mediaLoadGeneration = 0;

  int _selectedPageIndex = 0;
  Future<AppRelease?>? _pendingUpdateCheck;
  bool _updateDialogOpen = false;

  @override
  void initState() {
    super.initState();
    _mediaPlayer = MediaPlayerService();
    _lyricsState = LyricsStateService();
    _avatarLibrary = SingerAvatarLibraryService();
    _fontLibrary = FontLibraryService();
    _colorPresetLibrary = ColorPresetLibraryService();
    _avatarLibrary.refresh();
    _fontLibrary.refresh();
    unawaited(_loadColorPresets());
    _loadTypographySettings();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_checkForUpdatesOnStartup());
    });
  }

  Future<void> _loadColorPresets() async {
    try {
      await _colorPresetLibrary.load();
    } catch (error) {
      // Opening the saved presets, or saving one, tries again and reports it.
      debugPrint('Failed to load the color presets: $error');
    }
  }

  Future<void> _loadTypographySettings() async {
    final changed = await _assExportPageState.loadTypographySettings();
    if (changed && mounted) setState(() {});
  }

  @override
  void dispose() {
    final bookmark = _mediaSecurityScopedBookmark;
    if (bookmark != null) {
      unawaited(
        DesktopDrop.instance.stopAccessingSecurityScopedResource(
          bookmark: bookmark,
        ),
      );
    }
    _mediaPlayer.dispose();
    _lyricsState.dispose();
    _avatarLibrary.dispose();
    _fontLibrary.dispose();
    _colorPresetLibrary.dispose();
    super.dispose();
  }

  void _toggleMode() {
    setState(() {
      _isTextMode = !_isTextMode;
      if (_isTextMode) _isPlainTextMode = false;
    });
  }

  void _togglePlainTextMode() {
    setState(() {
      _isPlainTextMode = !_isPlainTextMode;
      if (_isPlainTextMode) {
        _isTextMode = false;
        // The reading editor of a selected character only takes up room here.
        _lyricsState.clearSelection();
      }
    });
  }

  Future<void> _openMedia() async {
    FilePickerResult? result = await FilePicker.pickFiles(
      type: (Platform.isIOS || Platform.isMacOS || Platform.isAndroid)
          ? FileType.any
          : FileType.custom,
      allowedExtensions:
          (Platform.isIOS || Platform.isMacOS || Platform.isAndroid)
          ? null
          : kSupportedMediaExtensions,
    );

    if (result == null || result.files.single.path == null || !mounted) return;
    await _loadMediaPath(result.files.single.path!);
  }

  Future<void> _loadMediaPath(
    String path, {
    Uint8List? securityScopedBookmark,
  }) async {
    var scopedAccessStarted = false;
    final generation = ++_mediaLoadGeneration;
    setState(() => _isLoadingMedia = true);

    try {
      if (Platform.isMacOS && securityScopedBookmark != null) {
        scopedAccessStarted = await DesktopDrop.instance
            .startAccessingSecurityScopedResource(
              bookmark: securityScopedBookmark,
            );
      }
      if (!mounted || generation != _mediaLoadGeneration) return;

      await _mediaPlayer.openMedia(path);
      if (!mounted || generation != _mediaLoadGeneration) return;

      final previousBookmark = _mediaSecurityScopedBookmark;

      setState(() {
        _mediaFilePath = path;
        _waveformData = null;
        _mediaSecurityScopedBookmark = scopedAccessStarted
            ? securityScopedBookmark
            : null;
      });

      if (previousBookmark != null) {
        unawaited(
          DesktopDrop.instance.stopAccessingSecurityScopedResource(
            bookmark: previousBookmark,
          ),
        );
      }
      scopedAccessStarted = false;

      WaveformData? waveData;
      try {
        waveData = await WaveformExtractorRouter.extractWaveform(path);
      } catch (error) {
        if (mounted && generation == _mediaLoadGeneration) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(context.l10n.waveformAnalysisFailed(error)),
              backgroundColor: Colors.redAccent,
              duration: const Duration(seconds: 5),
            ),
          );
        }
      }

      if (!mounted || generation != _mediaLoadGeneration) return;
      setState(() => _waveformData = waveData ?? WaveformData.empty());
    } catch (error) {
      if (mounted && generation == _mediaLoadGeneration) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(context.l10n.mediaOpenFailed(error)),
            backgroundColor: Colors.redAccent,
            duration: const Duration(seconds: 5),
          ),
        );
      }
    } finally {
      if (scopedAccessStarted && securityScopedBookmark != null) {
        unawaited(
          DesktopDrop.instance.stopAccessingSecurityScopedResource(
            bookmark: securityScopedBookmark,
          ),
        );
      }
      if (mounted && generation == _mediaLoadGeneration) {
        setState(() => _isLoadingMedia = false);
      }
    }
  }

  /// Renames singer markers in the lyrics after their color rows, and says so:
  /// the lyrics are on another page, and the names may be part of the words.
  void _renameMarkersInLyrics(
    Map<String, String> renames,
    List<String> markers,
  ) {
    if (!mounted) return;
    final before = _lyricsState.rawText;
    final (:count, :kept) = _lyricsState.renameMarkers(renames, markers);
    if (count == 0 && kept.isEmpty) return;
    // The export page holds on to the lyrics it was given.
    setState(() {});
    final after = _lyricsState.rawText;
    final l10n = context.l10n;
    final messenger = ScaffoldMessenger.of(context);
    messenger.showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 8),
        persist: false,
        content: Text(
          [
            if (count > 0) l10n.markersRenamed(count),
            if (kept.isNotEmpty) l10n.markersKept(kept.join(', ')),
          ].join('\n'),
        ),
        action: count == 0
            ? null
            : SnackBarAction(
                label: l10n.undo,
                onPressed: () {
                  // Not over anything edited or opened since.
                  if (!mounted || _lyricsState.rawText != after) return;
                  _lyricsState.loadLrcText(before);
                  setState(() {});
                },
              ),
      ),
    );
  }

  Future<void> _openLrc() async {
    FilePickerResult? result = await FilePicker.pickFiles(
      type: (Platform.isIOS || Platform.isMacOS || Platform.isAndroid)
          ? FileType.any
          : FileType.custom,
      allowedExtensions:
          (Platform.isIOS || Platform.isMacOS || Platform.isAndroid)
          ? null
          : kSupportedLyricsExtensions,
    );

    if (result != null && result.files.single.path != null) {
      await _loadLyricsPath(result.files.single.path!);
    }
  }

  Future<void> _importProject() async {
    final anyFile = Platform.isIOS || Platform.isMacOS || Platform.isAndroid;
    final result = await FilePicker.pickFiles(
      type: anyFile ? FileType.any : FileType.custom,
      allowedExtensions: anyFile ? null : [ProjectFile.extension, 'txt'],
    );
    final path = result?.files.single.path;
    if (path != null) await _loadLyricsPath(path, mustBeProject: true);
  }

  /// Opens a lyrics file or a project, which is told by its contents.
  Future<void> _loadLyricsPath(
    String path, {
    Uint8List? securityScopedBookmark,
    bool mustBeProject = false,
  }) async {
    var scopedAccessStarted = false;
    try {
      if (Platform.isMacOS && securityScopedBookmark != null) {
        scopedAccessStarted = await DesktopDrop.instance
            .startAccessingSecurityScopedResource(
              bookmark: securityScopedBookmark,
            );
      }
      final text = TextFileDecoder.decode(await File(path).readAsBytes()).text;
      if (!mounted) return;
      if (mustBeProject ||
          p.extension(path).toLowerCase() == '.${ProjectFile.extension}' ||
          ProjectFile.isProject(text)) {
        await _openProject(text);
        return;
      }
      if (_lyricsState.rawText.trim().isNotEmpty &&
          !await _confirmReplacing(context.l10n.replaceWithLyricsBody)) {
        return;
      }
      if (!mounted) return;
      _lyricsState.loadLrcText(text);
      _lyricsEditorPageState.scrollToStart();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(context.l10n.lyricsOpenFailed(error)),
            backgroundColor: Colors.redAccent,
          ),
        );
      }
    } finally {
      if (scopedAccessStarted && securityScopedBookmark != null) {
        unawaited(
          DesktopDrop.instance.stopAccessingSecurityScopedResource(
            bookmark: securityScopedBookmark,
          ),
        );
      }
    }
  }

  Future<void> _openProject(String text) async {
    final l10n = context.l10n;
    final messenger = ScaffoldMessenger.of(context);
    try {
      final project = ProjectFile.decode(text);
      final hasContents =
          _lyricsState.rawText.trim().isNotEmpty ||
          _assExportPageState.hasSingers;
      if (hasContents &&
          !await _confirmReplacing(l10n.replaceWithProjectBody)) {
        return;
      }
      await _refreshLibraries();
      if (!mounted) return;
      _lyricsState.loadLrcText(project.lyrics);
      setState(
        () => _assExportPageState.applyProject(project.settings, _fontLibrary),
      );
      _colorPresetLibrary.setActivePresets(
        _assExportPageState.activeColorPresets,
      );
      _lyricsEditorPageState.scrollToStart();
      final missing = _missingAssets();
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            missing.isEmpty
                ? l10n.projectImported
                : l10n.projectImportedWithMissing(missing.join(', ')),
          ),
        ),
      );
    } catch (error) {
      final reason = switch (error) {
        ProjectFileException(:final problem) => switch (problem) {
          ProjectFileProblem.notAProject => l10n.notAProject,
          ProjectFileProblem.newerVersion => l10n.projectIsNewer,
          ProjectFileProblem.damaged => l10n.projectIsDamaged,
        },
        _ => '$error',
      };
      messenger.showSnackBar(
        SnackBar(
          content: Text(l10n.projectImportFailed(reason)),
          backgroundColor: Colors.redAccent,
        ),
      );
    }
  }

  Future<bool> _confirmReplacing(String body) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.l10n.replaceContentsTitle),
        content: Text(body),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(context.l10n.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(context.l10n.replaceAction),
          ),
        ],
      ),
    );
    return confirmed ?? false;
  }

  /// Brings the libraries up to date, as files may have been added or removed
  /// outside the app. One that cannot be read stays as it was.
  Future<void> _refreshLibraries() async {
    try {
      await Future.wait([_fontLibrary.refresh(), _avatarLibrary.refresh()]);
    } catch (error) {
      debugPrint('Failed to refresh the libraries: $error');
    }
  }

  /// What the project names but the libraries lack.
  List<String> _missingAssets() => [
    for (final font in _assExportPageState.missingFonts)
      context.l10n.missingFontItem(font),
    for (final icon in _assExportPageState.missingIcons(_avatarLibrary))
      context.l10n.missingIconItem(icon),
  ];

  Future<void> _exportProject() async {
    final l10n = context.l10n;
    try {
      await _refreshLibraries();
      if (!mounted) return;
      _assExportPageState.resolveFonts(_fontLibrary);
      final text = ProjectFile(
        settings: _assExportPageState.toProject(_fontLibrary, _avatarLibrary),
        lyrics: _lyricsState.rawText,
      ).encode();
      final mediaPath = _mediaFilePath;
      final saved = await _saveTextFile(
        name: mediaPath == null
            ? 'project'
            : p.basenameWithoutExtension(mediaPath),
        extension: '.${ProjectFile.extension}',
        contents: text,
        dialogTitle: l10n.chooseProjectSaveLocation,
        shareSubject: l10n.projectShareSubject,
      );
      if (saved == null || !mounted) return;
      final missing = _missingAssets();
      if (missing.isNotEmpty) {
        await _showMissingAssets(missing);
      } else if (saved.location case final location?) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(l10n.projectExported(location))));
      }
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(l10n.projectExportFailed(error)),
          backgroundColor: Colors.redAccent,
        ),
      );
    }
  }

  Future<void> _showMissingAssets(List<String> missing) => showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      icon: Icon(
        Icons.error_outline,
        color: Theme.of(context).colorScheme.error,
      ),
      title: Text(context.l10n.projectMissingTitle),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(context.l10n.projectMissingBody),
            const SizedBox(height: 16),
            for (final item in missing) Text('・$item'),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(context.l10n.close),
        ),
      ],
    ),
  );

  Future<void> _handleDroppedFiles(DropDoneDetails details) async {
    if (_isDraggingFiles && mounted) {
      setState(() => _isDraggingFiles = false);
    }

    DropItem? mediaFile;
    DropItem? lyricsFile;
    for (final item in details.files) {
      if (item is DropItemDirectory) continue;
      final extension = p
          .extension(item.path)
          .toLowerCase()
          .replaceFirst('.', '');
      if (mediaFile == null && kSupportedMediaExtensions.contains(extension)) {
        mediaFile = item;
      } else if (lyricsFile == null &&
          (extension == ProjectFile.extension ||
              kSupportedLyricsExtensions.contains(extension))) {
        lyricsFile = item;
      }
    }

    if (mediaFile == null && lyricsFile == null) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(context.l10n.unsupportedDroppedFiles)),
        );
      }
      return;
    }

    if (lyricsFile != null) {
      await _loadLyricsPath(
        lyricsFile.path,
        securityScopedBookmark: lyricsFile.extraAppleBookmark,
      );
    }
    if (mediaFile != null && mounted) {
      await _loadMediaPath(
        mediaFile.path,
        securityScopedBookmark: mediaFile.extraAppleBookmark,
      );
    }
  }

  Future<Map<String, String>?> _showMobileExportDialog(
    String defaultFilename,
    String extension,
  ) async {
    final TextEditingController filenameController = TextEditingController(
      text: defaultFilename,
    );
    return showDialog<Map<String, String>>(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: Text(context.l10n.exportFile),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: filenameController,
                decoration: InputDecoration(labelText: context.l10n.fileName),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(context.l10n.cancel),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, {
                'action': 'share',
                'filename': filenameController.text,
              }),
              child: Text(context.l10n.share),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, {
                'action': 'export',
                'filename': filenameController.text,
              }),
              child: Text(context.l10n.saveToDevice),
            ),
          ],
        );
      },
    );
  }

  /// Writes [contents] into the folder the iOS Files app shows under
  /// "On My iPhone > yuukilyrics", without replacing an existing file.
  Future<File> _saveToFilesApp(String fileName, String contents) async {
    final file = await MobileExportLocation.uniqueFilesAppFile(fileName);
    await AtomicFileWriter.writeString(
      file,
      contents,
      allowDirectFallback: true,
    );
    return file;
  }

  /// How a file saved by [_saveToFilesApp] is found in the Files app.
  String _filesAppLocation(File file) =>
      context.l10n.filesAppLocation(p.basename(file.path));

  /// Lets the user save or share [contents] as `name` + [extension]. Returns
  /// null when they cancelled, and no location for a shared file.
  Future<({String? location})?> _saveTextFile({
    required String name,
    required String extension,
    required String contents,
    required String dialogTitle,
    required String Function(Object fileName) shareSubject,
  }) async {
    if (Platform.isAndroid || Platform.isIOS) {
      final result = await _showMobileExportDialog(name, extension);
      if (result == null) return null;
      name = result['filename'] ?? name;

      if (result['action'] == 'share') {
        final fileName = '$name$extension';
        final directory = await getTemporaryDirectory();
        final file = File(p.join(directory.path, fileName));
        await file.writeAsString(contents);
        await SharePlus.instance.share(
          ShareParams(
            files: [XFile(file.path)],
            subject: shareSubject(fileName),
          ),
        );
        // The receiving app may still be reading the file.
        Future.delayed(const Duration(minutes: 1), () {
          try {
            file.deleteSync();
          } catch (_) {}
        });
        return (location: null);
      }
    }

    if (Platform.isIOS) {
      final file = await _saveToFilesApp('$name$extension', contents);
      return mounted ? (location: _filesAppLocation(file)) : null;
    }

    final path = await FilePicker.saveFile(
      dialogTitle: dialogTitle,
      fileName: '$name$extension',
      bytes: Platform.isAndroid
          ? Uint8List.fromList(utf8.encode(contents))
          : null,
    );
    if (path == null) return null;
    if (!Platform.isAndroid) {
      await AtomicFileWriter.writeString(
        File(path),
        contents,
        allowDirectFallback: true,
      );
    }
    return (location: path);
  }

  Future<void> _exportLrc() async {
    final l10n = context.l10n;
    final lrcText = _lyricsState.rawText;
    if (lrcText.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.l10n.emptyLyricsCannotExport)),
      );
      return;
    }

    // Extract filename from media path (or fallback to 'lyrics')
    String filename = 'lyrics';
    if (_mediaFilePath != null) {
      filename = _mediaFilePath!.split(RegExp(r'[/\\]')).last;
      // Remove extension
      final lastDotIdx = filename.lastIndexOf('.');
      if (lastDotIdx != -1) {
        filename = filename.substring(0, lastDotIdx);
      }
    }

    try {
      if (Platform.isAndroid || Platform.isIOS) {
        final result = await _showMobileExportDialog(filename, '.txt');
        if (result == null) return;
        filename = result['filename'] ?? filename;
        final action = result['action'];

        if (action == 'share') {
          final tempDir = await getTemporaryDirectory();
          final tempFile = File('${tempDir.path}/$filename.txt');
          await tempFile.writeAsString(lrcText);

          await SharePlus.instance.share(
            ShareParams(
              files: [XFile(tempFile.path)],
              subject: l10n.timedLyricsShareSubject('$filename.txt'),
            ),
          );
          // Delay clean up temp file after share to prevent race conditions on mobile
          Future.delayed(const Duration(minutes: 1), () {
            try {
              tempFile.deleteSync();
            } catch (_) {}
          });
          return;
        }
      }

      if (Platform.isIOS) {
        final savedFile = await _saveToFilesApp('$filename.txt', lrcText);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                context.l10n.lyricsFileSaved(_filesAppLocation(savedFile)),
              ),
            ),
          );
        }
        return;
      }

      Uint8List? fileBytes;
      if (Platform.isAndroid) {
        fileBytes = Uint8List.fromList(utf8.encode(lrcText));
      }

      final String? outputPath = await FilePicker.saveFile(
        dialogTitle: l10n.chooseLyricsSaveLocation,
        fileName: '$filename.txt',
        bytes: fileBytes,
      );

      if (outputPath != null) {
        if (!Platform.isAndroid && !Platform.isIOS) {
          await AtomicFileWriter.writeString(
            File(outputPath),
            lrcText,
            allowDirectFallback: true,
          );
        }

        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(context.l10n.lyricsFileSaved(outputPath))),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(context.l10n.lyricsExportFailed(e))),
        );
      }
    }
  }

  Future<void> _onExport(AssExportSettings settings) async {
    final l10n = context.l10n;
    String filename = 'karaoke';
    if (_mediaFilePath != null) {
      filename = _mediaFilePath!.split(RegExp(r'[/\\]')).last;
      final lastDotIdx = filename.lastIndexOf('.');
      if (lastDotIdx != -1) {
        filename = filename.substring(0, lastDotIdx);
      }
    }

    try {
      final assContent = await AssExporter.generateAss(
        _lyricsState.document!,
        settings,
      );

      if (Platform.isAndroid || Platform.isIOS) {
        final result = await _showMobileExportDialog(filename, '.ass');
        if (result == null) return;
        filename = result['filename'] ?? filename;
        final action = result['action'];

        if (action == 'share') {
          final tempDir = await getTemporaryDirectory();
          final tempFile = File('${tempDir.path}/$filename.ass');
          await tempFile.writeAsString(assContent);

          await SharePlus.instance.share(
            ShareParams(
              files: [XFile(tempFile.path)],
              subject: l10n.assShareSubject('$filename.ass'),
            ),
          );
          // Delay clean up temp file after share to prevent race conditions on mobile
          Future.delayed(const Duration(minutes: 1), () {
            try {
              tempFile.deleteSync();
            } catch (_) {}
          });
          return;
        }
      }

      if (Platform.isIOS) {
        final savedFile = await _saveToFilesApp('$filename.ass', assContent);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                context.l10n.assSaved(_filesAppLocation(savedFile)),
              ),
            ),
          );
        }
        return;
      }

      Uint8List? fileBytes;
      if (Platform.isAndroid) {
        fileBytes = Uint8List.fromList(utf8.encode(assContent));
      }

      final String? outputPath = await FilePicker.saveFile(
        dialogTitle: l10n.chooseAssSaveLocation,
        fileName: '$filename.ass',
        bytes: fileBytes,
      );

      if (outputPath != null) {
        if (!Platform.isAndroid && !Platform.isIOS) {
          await AtomicFileWriter.writeString(
            File(outputPath),
            assContent,
            allowDirectFallback: true,
          );
        }

        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(context.l10n.assSaved(outputPath))),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(context.l10n.assExportFailed(e))),
        );
      }
    }
  }

  Future<void> _onExportVideo(AssExportSettings settings) async {
    if (_mediaFilePath == null) return;
    final l10n = context.l10n;

    String filename = 'karaoke';
    filename = _mediaFilePath!.split(RegExp(r'[/\\]')).last;
    final lastDotIdx = filename.lastIndexOf('.');
    if (lastDotIdx != -1) {
      filename = filename.substring(0, lastDotIdx);
    }
    filename += '_hardsub';

    String? outputPath;
    try {
      if (Platform.isAndroid || Platform.isIOS) {
        // Encode inside the app sandbox first. Android then copies the result
        // into the shared gallery; both platforms offer sharing afterwards.
        final tempDir = await getTemporaryDirectory();
        outputPath = '${tempDir.path}/$filename.mp4';
      } else {
        outputPath = await FilePicker.saveFile(
          dialogTitle: l10n.chooseVideoSaveLocation,
          fileName: '$filename.mp4',
          type: FileType.video,
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.outputPreparationFailed(e))),
        );
      }
      return;
    }

    if (outputPath == null || !mounted) return;
    // Only remove a partial output on cancel/failure if this export created
    // it; never delete a file the user already had at that path.
    final outputFile = File(outputPath);
    final outputExistedBefore = await outputFile.exists();
    if (!mounted) return;

    ValueNotifier<double> progressNotifier = ValueNotifier(0.0);
    ValueNotifier<String> codecNotifier = ValueNotifier(l10n.detectingEncoder);
    bool isCancelled = false;
    final ffmpegService = FfmpegService();
    final fontService = FontService();

    showDialog(
      context: context,
      barrierDismissible: false,
      // Back would close only the dialog: the encode would go on, and closing
      // "the dialog" at its end would then remove the page itself.
      builder: (ctx) => PopScope(
        canPop: false,
        child: AlertDialog(
          title: Text(l10n.encodingVideo),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(l10n.burningSubtitles),
              const SizedBox(height: 8),
              ValueListenableBuilder<String>(
                valueListenable: codecNotifier,
                builder: (context, codec, child) {
                  return Text(
                    l10n.encoderName(codec),
                    style: const TextStyle(fontSize: 12, color: Colors.grey),
                  );
                },
              ),
              const SizedBox(height: 16),
              ValueListenableBuilder<double>(
                valueListenable: progressNotifier,
                builder: (context, value, child) {
                  return Column(
                    children: [
                      LinearProgressIndicator(value: value),
                      const SizedBox(height: 8),
                      Text('${(value * 100).toStringAsFixed(1)}%'),
                    ],
                  );
                },
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () {
                isCancelled = true;
                ffmpegService.cancelExport();
                Navigator.of(ctx).pop();
              },
              child: Text(l10n.cancel),
            ),
          ],
        ),
      ),
    );

    File? tempAssFile;
    try {
      // Generate ASS
      final assContent = await AssExporter.generateAss(
        _lyricsState.document!,
        settings,
      );
      final tempDir = await getTemporaryDirectory();
      tempAssFile = File('${tempDir.path}/temp_export.ass');
      await tempAssFile.writeAsString(assContent);

      // Sandbox Font
      try {
        await fontService.prepareFontForRendering(
          fontFilePath: settings.customFontPath,
          faceIndex: settings.fontFaceIndex,
          latinFont: settings.latinFont,
        );
      } catch (e) {
        debugPrint('Failed to prepare selected font: $e');
        rethrow;
      }
      final sandboxDir = await fontService.getSandboxFontsDir();

      // The user may have cancelled while the ASS file and fonts were being
      // prepared, before FFmpeg had anything to stop.
      if (isCancelled) throw CancelledException();

      await ffmpegService.exportVideo(
        videoPath: _mediaFilePath!,
        assPath: tempAssFile.path,
        fontSandboxDir: sandboxDir,
        outputPath: outputPath,
        useHwAccel: true,
        onEncoderDetected: (codec) {
          if (!isCancelled) codecNotifier.value = codec;
        },
        onProgress: (p) {
          if (!isCancelled) progressNotifier.value = p;
        },
      );

      if (!isCancelled && mounted) {
        Navigator.of(context).pop(); // close dialog

        if (Platform.isAndroid || Platform.isIOS) {
          var videoPath = outputPath;
          String? savedLocation;
          if (Platform.isIOS) {
            // Keep the video where the Files app can see it.
            final destination = await MobileExportLocation.uniqueFilesAppFile(
              '$filename.mp4',
            );
            videoPath = (await MobileExportLocation.move(
              outputFile,
              destination,
            )).path;
            if (!mounted) return;
            savedLocation = _filesAppLocation(File(videoPath));
          }
          await showExportedVideoDialog(
            context,
            videoPath: videoPath,
            shareFileName: '$filename.mp4',
            saveToGallery: Platform.isAndroid,
            savedLocation: savedLocation,
          );
        } else {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text(l10n.videoSaved(outputPath))));
        }
      }
    } catch (e) {
      if (!outputExistedBefore) {
        try {
          if (await outputFile.exists()) await outputFile.delete();
        } catch (_) {}
      }
      // The cancel button already closed the progress dialog, and a
      // user-requested stop is not an encoding failure.
      if (isCancelled || e is CancelledException) return;
      if (mounted) {
        if (Navigator.canPop(context)) Navigator.of(context).pop();
        showDialog(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(l10n.encodingFailed),
            content: SingleChildScrollView(child: SelectableText(e.toString())),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: Text(l10n.close),
              ),
            ],
          ),
        );
      }
    } finally {
      // Clean up temporary ASS file
      try {
        await tempAssFile?.delete();
      } catch (_) {}
    }
  }

  void _showFilesBottomSheet() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ListTile(
                  leading: const Icon(Icons.audio_file),
                  title: Text(ctx.l10n.openMediaFile),
                  subtitle: Text(ctx.l10n.openMediaFileDescription),
                  enabled: !_isLoadingMedia,
                  onTap: () {
                    Navigator.pop(ctx);
                    if (!_isLoadingMedia) _openMedia();
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.description),
                  title: Text(ctx.l10n.openLyricsFile),
                  subtitle: Text(ctx.l10n.openLyricsFileDescription),
                  onTap: () {
                    Navigator.pop(ctx);
                    _openLrc();
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.folder_open),
                  title: Text(ctx.l10n.importProject),
                  subtitle: Text(ctx.l10n.importProjectDescription),
                  onTap: () {
                    Navigator.pop(ctx);
                    _importProject();
                  },
                ),
                const Divider(),
                ListTile(
                  leading: const Icon(Icons.note),
                  title: Text(ctx.l10n.exportTimedLyrics),
                  subtitle: Text(ctx.l10n.exportTimedLyricsDescription),
                  onTap: () {
                    Navigator.pop(ctx);
                    _exportLrc();
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.save_outlined),
                  title: Text(ctx.l10n.exportProject),
                  subtitle: Text(ctx.l10n.exportProjectDescription),
                  onTap: () {
                    Navigator.pop(ctx);
                    _exportProject();
                  },
                ),
                const SizedBox(height: 8),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<AppRelease?> _checkForUpdates(String version) {
    return _pendingUpdateCheck ??= UpdateCheckService.check(version)
        .whenComplete(() {
          _pendingUpdateCheck = null;
        });
  }

  Future<void> _checkForUpdatesOnStartup() async {
    try {
      final packageInfo = await PackageInfo.fromPlatform();
      if (!mounted) return;
      final check = _checkForUpdates(packageInfo.version);
      final release = await check;
      if (mounted && release?.isUpdate == true) {
        await _showUpdateCheckDialog(packageInfo.version, () => check);
      }
    } catch (_) {
      // Startup checks should not interrupt editing on network errors.
    }
  }

  Future<void> _showUpdateCheckDialog(
    String version,
    Future<AppRelease?> Function() check,
  ) async {
    if (_updateDialogOpen) return;
    _updateDialogOpen = true;
    try {
      late final releaseCheck = check();
      await showDialog<void>(
        context: context,
        builder: (_) => UpdateCheckDialog(
          installedVersion: version,
          releaseCheck: releaseCheck,
        ),
      );
    } finally {
      _updateDialogOpen = false;
    }
  }

  /// Opens [url] in the browser. `canLaunchUrl` is not asked first: Android
  /// answers no for links the app has not declared, though they would open.
  Future<void> _openLink(Uri url) async {
    try {
      await launchUrl(url, mode: LaunchMode.externalApplication);
    } catch (error) {
      debugPrint('Could not open $url: $error');
    }
  }

  Future<void> _showAboutDialog(BuildContext context) async {
    final packageInfo = await PackageInfo.fromPlatform();
    if (!context.mounted) return;

    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          scrollable: true,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 16),
              const Text(
                'yuukilyrics',
                style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 6),
              Text(
                context.l10n.versionAndBuild(
                  packageInfo.version,
                  packageInfo.buildNumber,
                ),
                style: TextStyle(
                  fontSize: 13,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                '© 2026 asuharayuuki\nLicensed under the GNU General Public License v3.0',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12, color: Colors.white70),
              ),
              const SizedBox(height: 24),
              TextButton.icon(
                onPressed: () => _showUpdateCheckDialog(
                  packageInfo.version,
                  () => _checkForUpdates(packageInfo.version),
                ),
                icon: const Icon(Icons.system_update_alt),
                label: Text(context.l10n.checkForUpdates),
              ),
              TextButton.icon(
                onPressed: () async {
                  final url = Uri.parse('https://space.bilibili.com/53133362');
                  await _openLink(url);
                },
                icon: const Icon(Icons.live_tv),
                label: const Text('bilibili'),
              ),
              TextButton.icon(
                onPressed: () async {
                  final url = Uri.parse(
                    'https://github.com/asuharayuuki/yuukilyrics',
                  );
                  await _openLink(url);
                },
                icon: const Icon(Icons.code),
                label: const Text('GitHub'),
              ),
              TextButton.icon(
                onPressed: () {
                  showLicensePage(context: context);
                },
                icon: const Icon(Icons.description),
                label: Text(context.l10n.license),
              ),
              TextButton.icon(
                onPressed: () {
                  Navigator.pop(context);
                  _showEscapePodDialog();
                },
                icon: const Icon(Icons.rocket_launch_outlined),
                label: Text(context.l10n.escapePod),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(context.l10n.close),
            ),
          ],
        );
      },
    );
  }

  EscapePodService get _escapePodService => EscapePodService(
    fontLibrary: _fontLibrary,
    avatarLibrary: _avatarLibrary,
    colorPresetLibrary: _colorPresetLibrary,
  );

  void _showEscapePodDialog() {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Row(
          children: [
            const Icon(Icons.rocket_launch_outlined),
            const SizedBox(width: 12),
            Text(dialogContext.l10n.escapePod),
          ],
        ),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(dialogContext.l10n.escapePodDescription),
              const SizedBox(height: 16),
              ListTile(
                leading: const Icon(Icons.archive_outlined),
                title: Text(dialogContext.l10n.exportEscapePod),
                subtitle: Text(dialogContext.l10n.exportEscapePodDescription),
                onTap: () {
                  Navigator.pop(dialogContext);
                  _exportEscapePod();
                },
              ),
              ListTile(
                leading: const Icon(Icons.unarchive_outlined),
                title: Text(dialogContext.l10n.importEscapePod),
                subtitle: Text(dialogContext.l10n.importEscapePodDescription),
                onTap: () {
                  Navigator.pop(dialogContext);
                  _importEscapePod();
                },
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(dialogContext.l10n.close),
          ),
        ],
      ),
    );
  }

  Future<void> _exportEscapePod() async {
    final l10n = context.l10n;
    _showEscapePodProgress(l10n.preparingEscapePod);
    EscapePodExportResult result;
    try {
      result = await _escapePodService.exportArchive();
    } catch (error) {
      _closeEscapePodProgress();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.escapePodExportFailed(error))),
      );
      return;
    }
    _closeEscapePodProgress();
    if (!mounted) return;

    final now = DateTime.now();
    final date =
        '${now.year.toString().padLeft(4, '0')}'
        '${now.month.toString().padLeft(2, '0')}'
        '${now.day.toString().padLeft(2, '0')}';
    try {
      final outputPath = await FilePicker.saveFile(
        dialogTitle: l10n.chooseEscapePodSaveLocation,
        fileName: 'yuukilyrics_escape_pod_$date.zip',
        type: FileType.custom,
        allowedExtensions: const ['zip'],
        bytes: Platform.isAndroid || Platform.isIOS ? result.bytes : null,
      );
      if (outputPath == null) return;
      if (!Platform.isAndroid && !Platform.isIOS) {
        await AtomicFileWriter.writeBytes(
          File(outputPath),
          result.bytes,
          allowDirectFallback: true,
        );
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            l10n.escapePodExported(
              result.fontCount,
              result.avatarCount,
              result.colorPresetCount,
            ),
          ),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.escapePodExportFailed(error))),
      );
    }
  }

  Future<void> _importEscapePod() async {
    final l10n = context.l10n;
    try {
      final picked = await FilePicker.pickFiles(
        dialogTitle: l10n.chooseEscapePodFile,
        type: FileType.custom,
        allowedExtensions: const ['zip'],
        withData: Platform.isAndroid || Platform.isIOS,
      );
      if (picked == null || picked.files.isEmpty) return;
      final pickedFile = picked.files.single;
      final bytes =
          pickedFile.bytes ??
          (pickedFile.path == null
              ? null
              : await File(pickedFile.path!).readAsBytes());
      if (bytes == null) {
        throw const FileSystemException('Unable to read the selected ZIP.');
      }

      if (!mounted) return;
      _showEscapePodProgress(l10n.importingEscapePod);
      EscapePodImportResult result;
      try {
        result = await _escapePodService.importArchive(bytes);
      } finally {
        _closeEscapePodProgress();
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            l10n.escapePodImported(
              result.fontCount,
              result.avatarCount,
              result.colorPresetCount,
              result.skippedEntries.length,
            ),
          ),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.escapePodImportFailed(error))),
      );
    }
  }

  void _showEscapePodProgress(String message) {
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => PopScope(
        canPop: false,
        child: AlertDialog(
          content: Row(
            children: [
              const CircularProgressIndicator(),
              const SizedBox(width: 20),
              Expanded(child: Text(message)),
            ],
          ),
        ),
      ),
    );
  }

  void _closeEscapePodProgress() {
    if (mounted) Navigator.of(context, rootNavigator: true).pop();
  }

  Widget _buildDrawer(BuildContext context) {
    return NavigationDrawer(
      selectedIndex: _selectedPageIndex,
      onDestinationSelected: (int index) async {
        if (index == 2) {
          Navigator.pop(context); // close drawer
          _showAboutDialog(context);
        } else {
          if (_selectedPageIndex == 0 && index != 0 && _mediaPlayer.isPlaying) {
            await _mediaPlayer.pause();
            if (!mounted || !context.mounted) return;
          }
          setState(() {
            _selectedPageIndex = index;
          });
          Navigator.pop(context); // close drawer
        }
      },
      children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(28, 24, 28, 16),
          child: Text(
            'yuukilyrics',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
          ),
        ),
        NavigationDrawerDestination(
          icon: const Icon(Icons.timer),
          label: Text(context.l10n.timingEditor),
        ),
        NavigationDrawerDestination(
          icon: const Icon(Icons.movie_creation),
          label: Text(context.l10n.assExport),
        ),
        const Divider(),
        NavigationDrawerDestination(
          icon: const Icon(Icons.info_outline),
          label: Text(context.l10n.aboutApp),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    // Keep inactive pages out of the Windows accessibility tree. Retaining
    // them in an IndexedStack can produce invalid AXTree reparent updates.
    final content = PageStorage(
      bucket: _pageStorageBucket,
      child: switch (_selectedPageIndex) {
        0 => _buildTimingScreen(context),
        1 => AssExportScreen(
          // A project replaces what the page has read into its fields.
          key: ValueKey(_assExportPageState.projectRevision),
          drawer: _buildDrawer(context),
          mediaFilePath: _mediaFilePath,
          document: _lyricsState.document,
          avatarLibrary: _avatarLibrary,
          onSingersRenamed: _renameMarkersInLyrics,
          fontLibrary: _fontLibrary,
          colorPresetLibrary: _colorPresetLibrary,
          pageState: _assExportPageState,
          onManageFonts: _openFontLibrary,
          onExport: _onExport,
          onExportVideo: _onExportVideo,
        ),
        _ => _buildTimingScreen(context),
      },
    );

    if (!Platform.isWindows && !Platform.isLinux && !Platform.isMacOS) {
      return content;
    }

    final colorScheme = Theme.of(context).colorScheme;
    return DropTarget(
      enable: ModalRoute.of(context)?.isCurrent ?? true,
      onDragEntered: (_) {
        if (!_isDraggingFiles) setState(() => _isDraggingFiles = true);
      },
      onDragExited: (_) {
        if (_isDraggingFiles) setState(() => _isDraggingFiles = false);
      },
      onDragDone: _handleDroppedFiles,
      child: Stack(
        children: [
          content,
          if (_isDraggingFiles)
            Positioned.fill(
              child: IgnorePointer(
                child: ColoredBox(
                  color: colorScheme.scrim.withValues(alpha: 0.58),
                  child: Center(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 32,
                        vertical: 24,
                      ),
                      decoration: BoxDecoration(
                        color: colorScheme.surfaceContainerHigh,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: colorScheme.primary),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.file_download_outlined,
                            size: 48,
                            color: colorScheme.primary,
                          ),
                          const SizedBox(height: 12),
                          Text(
                            context.l10n.dropMediaOrLyricsHere,
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  void _openFontLibrary() {
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (context) => FontLibraryScreen(library: _fontLibrary),
      ),
    );
  }

  Widget _buildTimingScreen(BuildContext context) {
    // Read above the Scaffold, which hides the keyboard inset from its body.
    final keyboardVisible = MediaQuery.viewInsetsOf(context).bottom > 0;
    return Scaffold(
      drawer: _buildDrawer(context),
      appBar: AppBar(
        title: const Text(
          'yuukilyrics',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        centerTitle: false,
        actions: [
          if (_isLoadingMedia)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 16.0),
              child: SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          IconButton(
            tooltip: context.l10n.file,
            icon: const Icon(Icons.file_open),
            onPressed: _showFilesBottomSheet,
          ),
          const SizedBox(width: 8),
          IconButton(
            tooltip: context.l10n.toggleTextEditMode,
            icon: Icon(_isTextMode ? Icons.code : Icons.edit_note),
            onPressed: _toggleMode,
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: TimingLayout(
        // The main tagging button is hidden while the on-screen keyboard is up
        // so the text being edited keeps the room.
        fixedHeight:
            ToolbarArea.collapsedHeight +
            16 +
            (keyboardVisible ? 0 : TaggingButton.height + 16),
        waveform: Container(
          margin: const EdgeInsets.all(12.0),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surface,
            borderRadius: BorderRadius.circular(16),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withAlpha(51),
                blurRadius: 10,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          clipBehavior: Clip.antiAlias,
          child: TimelineWaveform(
            mediaPlayer: _mediaPlayer,
            waveformData: _waveformData,
            lyricsState: _lyricsState,
            pageState: _timelinePageState,
          ),
        ),
        lyrics: Container(
          margin: const EdgeInsets.symmetric(horizontal: 12.0),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: Theme.of(context).colorScheme.surfaceContainerHighest,
            ),
          ),
          child: _isPlainTextMode
              ? PlainLyricsEditor(lyricsState: _lyricsState)
              : LyricsEditor(
                  isTextMode: _isTextMode,
                  lyricsState: _lyricsState,
                  mediaPlayer: _mediaPlayer,
                  colorPresetLibrary: _colorPresetLibrary,
                  pageState: _lyricsEditorPageState,
                ),
        ),
        controls: [
          Padding(
            padding: const EdgeInsets.symmetric(
              vertical: 8.0,
              horizontal: 12.0,
            ),
            child: ToolbarArea(
              mediaPlayer: _mediaPlayer,
              lyricsState: _lyricsState,
              colorPresetLibrary: _colorPresetLibrary,
              pageState: _toolbarPageState,
              isPlainTextMode: _isPlainTextMode,
              onTogglePlainTextMode: _togglePlainTextMode,
            ),
          ),

          if (!keyboardVisible)
            Padding(
              padding: const EdgeInsets.fromLTRB(12.0, 0, 12.0, 16.0),
              child: TaggingButton(
                lyricsState: _lyricsState,
                mediaPlayer: _mediaPlayer,
              ),
            ),
        ],
      ),
    );
  }
}
