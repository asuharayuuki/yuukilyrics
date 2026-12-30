import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../models/color_preset_asset.dart';
import 'atomic_file_writer.dart';
import 'singer_names.dart';
import 'text_file_decoder.dart';

class ColorPresetLibraryService extends ChangeNotifier {
  static const markdownHeader = <String>[
    'プリセット名',
    '歌唱済み文字色',
    '歌唱済み縁取り色',
    '歌唱済み飾り色',
    '未歌唱文字色',
    '未歌唱縁取り色',
    '未歌唱飾り色',
  ];

  final List<ColorPresetAsset> _presets = [];
  final List<ColorPresetAsset> _activePresets = [];
  String? _filePath;

  /// Lines of the file that hold no valid preset, such as a row with a
  /// mistyped color. They are written back, so that they can be corrected.
  final List<String> _unreadLines = [];

  /// Whether [_presets] stands for what the file holds. Writing before that
  /// would replace the presets in the file.
  bool _isLoaded = false;

  /// The last of the operations on the file, which run one after another. A
  /// load during a save would bring back the presets from before it.
  Future<void> _lastOperation = Future.value();

  Future<T> _inOrder<T>(Future<T> Function() operation) {
    final result = _lastOperation.then((_) => operation());
    // A failed operation must not keep later ones from running.
    _lastOperation = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  List<ColorPresetAsset> get presets => List.unmodifiable(_presets);
  List<ColorPresetAsset> get activePresets => List.unmodifiable(_activePresets);
  List<ColorPresetAsset> get exportablePresets {
    final merged = <String, ColorPresetAsset>{};
    for (final preset in _presets) {
      merged[_nameKey(preset.name)] = preset;
    }
    for (final preset in _activePresets) {
      merged[_nameKey(preset.name)] = preset;
    }
    return List.unmodifiable(merged.values);
  }

  void setActivePresets(Iterable<ColorPresetAsset> presets) {
    final next = presets
        .where((preset) => validateName(preset.name) == null)
        .toList(growable: false);
    if (_samePresets(_activePresets, next)) return;
    _activePresets
      ..clear()
      ..addAll(next);
    notifyListeners();
  }

  bool _samePresets(
    List<ColorPresetAsset> current,
    List<ColorPresetAsset> next,
  ) {
    if (current.length != next.length) return false;
    for (var index = 0; index < current.length; index++) {
      if (current[index].toMarkdownFields().join('\u0000') !=
          next[index].toMarkdownFields().join('\u0000')) {
        return false;
      }
    }
    return true;
  }

  Future<String> getFilePath() async {
    if (_filePath != null) return _filePath!;
    final documents = await getApplicationDocumentsDirectory();
    final directory = Directory(p.join(documents.path, 'yuukilyrics'));
    if (!await directory.exists()) await directory.create(recursive: true);
    _filePath = p.join(directory.path, 'color_presets.md');
    return _filePath!;
  }

  /// Reads the file, which the user may have edited by hand. When it cannot
  /// be read this throws, and nothing is written over it.
  Future<void> load() => _inOrder(_load);

  Future<void> _load() async {
    _isLoaded = false;
    final file = File(await getFilePath());
    await AtomicFileWriter.restoreInterrupted(file);
    if (!await file.exists()) {
      _presets.clear();
      _unreadLines.clear();
      _isLoaded = true;
      await _write();
      notifyListeners();
      return;
    }

    final parsed = _parseMarkdown(await _readText(file));
    _presets
      ..clear()
      ..addAll(parsed.presets);
    _unreadLines
      ..clear()
      ..addAll(parsed.unreadLines);
    _isLoaded = true;
    notifyListeners();
  }

  Future<String> _readText(File file) async =>
      TextFileDecoder.decode(await file.readAsBytes()).text;

  Future<String> readMarkdown() => _inOrder(() async {
    await _load();
    if (_presets.isEmpty && _unreadLines.isEmpty) return '';
    return _readText(File(await getFilePath()));
  });

  Future<String> exportMarkdown() => _inOrder(() async {
    await _load();
    return _serialize(exportablePresets);
  });

  Future<int> importMarkdown(String markdown) => _inOrder(() async {
    await _load();
    final parsed = _parseMarkdown(markdown);
    await _saveAll(parsed.presets);
    return parsed.presets.length;
  });

  Future<ColorPresetAsset> save(ColorPresetAsset preset) =>
      _inOrder(() => _save(preset));

  Future<ColorPresetAsset> _save(ColorPresetAsset preset) async {
    final name = preset.name.trim();
    final error = validateName(name);
    if (error != null) throw ArgumentError(error);
    final normalized = preset.renamed(name);
    await _ensureLoaded();
    _put(normalized);
    await _write();
    notifyListeners();
    return normalized;
  }

  Future<void> saveAll(Iterable<ColorPresetAsset> presets) =>
      _inOrder(() => _saveAll(presets));

  Future<void> _saveAll(Iterable<ColorPresetAsset> presets) async {
    await _ensureLoaded();
    for (final preset in presets) {
      final name = preset.name.trim();
      final error = validateName(name);
      if (error != null) throw ArgumentError(error);
      _put(preset.renamed(name));
    }
    await _write();
    notifyListeners();
  }

  /// Renames [preset], and the singer in presets for several of them:
  /// renaming `A` to `C` turns `A/B` into `C/B`.
  Future<void> rename(ColorPresetAsset preset, String newName) =>
      _inOrder(() => _rename(preset, newName));

  Future<void> _rename(ColorPresetAsset preset, String newName) async {
    final name = newName.trim();
    final error = validateName(name);
    if (error != null) throw ArgumentError(error);
    await _ensureLoaded();
    final currentIndex = _indexOfName(preset.name);
    if (currentIndex < 0) throw StateError('Preset not found.');
    final duplicateIndex = _indexOfName(name);
    if (duplicateIndex >= 0 && duplicateIndex != currentIndex) {
      throw StateError('A preset with the same name already exists.');
    }
    final before = [for (final item in _presets) item.name];
    final after = [...before]..[currentIndex] = name;
    final plan = SingerNames.planRenames(before, after);
    for (var index = 0; index < _presets.length; index++) {
      if (plan.names[index] == before[index]) continue;
      // Names are unique here.
      if (index != currentIndex && _indexOfName(plan.names[index]) >= 0) {
        continue;
      }
      _presets[index] = _presets[index].renamed(plan.names[index]);
    }
    await _write();
    notifyListeners();
  }

  Future<void> delete(ColorPresetAsset preset) =>
      _inOrder(() => _delete(preset));

  Future<void> _delete(ColorPresetAsset preset) async {
    await _ensureLoaded();
    _presets.removeWhere(
      (item) => _nameKey(item.name) == _nameKey(preset.name),
    );
    await _write();
    notifyListeners();
  }

  String? validateName(String source) {
    final name = source.trim();
    if (name.isEmpty) return 'empty';
    if (name.contains('|') || name.contains('\n') || name.contains('\r')) {
      return 'invalid';
    }
    return null;
  }

  int _indexOfName(String name) {
    final key = _nameKey(name);
    return _presets.indexWhere((preset) => _nameKey(preset.name) == key);
  }

  // Line markers in the lyrics are case-sensitive, so `A` and `a` are two
  // singers.
  String _nameKey(String name) => name.trim();

  Future<void> _ensureLoaded() async {
    if (!_isLoaded) await _load();
  }

  void _put(ColorPresetAsset preset) {
    final index = _indexOfName(preset.name);
    if (index < 0) {
      _presets.add(preset);
    } else {
      _presets[index] = preset;
    }
    // The preset takes the place of a row that could not be read.
    final key = _nameKey(preset.name);
    _unreadLines.removeWhere((line) {
      final fields = _splitRow(line);
      return fields != null && _nameKey(fields.first) == key;
    });
  }

  Future<void> _write() async {
    final file = File(await getFilePath());
    await AtomicFileWriter.writeString(
      file,
      [_serialize(_presets), for (final line in _unreadLines) '$line\n'].join(),
    );
  }

  List<String>? _splitRow(String source) {
    var row = source.trim();
    if (!row.contains('|')) return null;
    if (row.startsWith('|')) row = row.substring(1);
    if (row.endsWith('|')) row = row.substring(0, row.length - 1);
    return row.split('|').map((field) => field.trim()).toList();
  }

  bool _isHeader(List<String> fields) {
    final first = fields.first.replaceAll(RegExp(r'\s+'), '');
    return first == 'プリセット名' || first == '预设名称' || first == '預設名稱';
  }

  bool _isSeparator(List<String> fields) =>
      fields.every((field) => RegExp(r'^:?-{3,}:?$').hasMatch(field.trim()));

  String _serialize(Iterable<ColorPresetAsset> presets) {
    final buffer = StringBuffer()
      ..writeln('| ${markdownHeader.join(' | ')} |')
      ..writeln('| ${List.filled(markdownHeader.length, '---').join(' | ')} |');
    for (final preset in presets) {
      buffer.writeln('| ${preset.toMarkdownFields().join(' | ')} |');
    }
    return buffer.toString();
  }

  ({List<ColorPresetAsset> presets, List<String> unreadLines}) _parseMarkdown(
    String markdown,
  ) {
    final parsed = <String, ColorPresetAsset>{};
    final unreadLines = <String>[];
    for (final rawLine in markdown.split(RegExp(r'\r?\n'))) {
      if (rawLine.trim().isEmpty) continue;
      final fields = _splitRow(rawLine);
      if (fields == null || fields.length != 7) {
        unreadLines.add(rawLine);
        continue;
      }
      if (_isHeader(fields) || _isSeparator(fields)) continue;

      final name = fields.first.trim();
      final colors = fields
          .skip(1)
          .map(ColorPresetValue.tryParse)
          .toList(growable: false);
      if (validateName(name) != null || colors.any((color) => color == null)) {
        unreadLines.add(rawLine);
        continue;
      }
      parsed[_nameKey(name)] = ColorPresetAsset(
        name: name,
        sungTextColor: colors[0]!,
        sungOutlineColor: colors[1]!,
        sungDecorationColor: colors[2]!,
        unsungTextColor: colors[3]!,
        unsungOutlineColor: colors[4]!,
        unsungDecorationColor: colors[5]!,
      );
    }
    return (
      presets: parsed.values.toList(growable: false),
      unreadLines: unreadLines,
    );
  }
}
