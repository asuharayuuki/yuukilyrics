import 'dart:convert';

import 'package:yaml/yaml.dart';

import 'text_file_decoder.dart';

enum ProjectFileProblem { notAProject, newerVersion, damaged }

class ProjectFileException implements Exception {
  final ProjectFileProblem problem;

  const ProjectFileException(this.problem);

  @override
  String toString() => 'ProjectFileException: ${problem.name}';
}

/// A song as one text file: the export settings as YAML between two `---`
/// lines, followed by the timed lyrics exactly as a lyrics file holds them.
///
/// Media, icons and fonts are not part of it; the settings only name them.
class ProjectFile {
  static const extension = 'yuuki';
  static const _formatName = 'yuukilyrics-project';
  static const _formatVersion = 1;

  /// Only the first two `---` lines count, so the lyrics may hold more.
  static final _layout = RegExp(
    r'^---[ \t]*\n(.*?\n)---[ \t]*(?:\n|$)',
    dotAll: true,
  );
  static final _formatLine = RegExp(
    '^format:[ \\t]*["\']?$_formatName\\b',
    multiLine: true,
  );

  final ProjectSection settings;
  final String lyrics;

  const ProjectFile({required this.settings, required this.lyrics});

  /// Whether [text] is meant to be a project, even one that cannot be read.
  static bool isProject(String text) {
    final header = _layout.firstMatch(_normalize(text))?.group(1);
    return header != null && _formatLine.hasMatch(header);
  }

  /// Throws a [ProjectFileException] when [text] is not a readable project.
  static ProjectFile decode(String text) {
    if (!isProject(text)) {
      throw const ProjectFileException(ProjectFileProblem.notAProject);
    }
    final source = _normalize(text);
    final match = _layout.firstMatch(source)!;
    final Object? header;
    try {
      header = _plain(loadYaml(match.group(1)!));
    } on FormatException {
      throw const ProjectFileException(ProjectFileProblem.damaged);
    }
    if (header is! Map<String, Object?>) {
      throw const ProjectFileException(ProjectFileProblem.damaged);
    }
    final version = header['version'];
    if (version is! int || version < 1) {
      throw const ProjectFileException(ProjectFileProblem.damaged);
    }
    if (version > _formatVersion) {
      throw const ProjectFileException(ProjectFileProblem.newerVersion);
    }
    return ProjectFile(
      settings: ProjectSection(header),
      lyrics: source.substring(match.end),
    );
  }

  String encode() {
    final buffer = StringBuffer('---\n');
    _writeMap(buffer, {
      'format': _formatName,
      'version': _formatVersion,
      ...settings.values,
    }, '');
    buffer
      ..write('---\n')
      ..write(lyrics);
    return buffer.toString();
  }

  static String _normalize(String text) => TextFileDecoder.stripBom(
    text,
  ).replaceAll('\r\n', '\n').replaceAll('\r', '\n');

  static Object? _plain(Object? node) => switch (node) {
    final Map<Object?, Object?> map => <String, Object?>{
      for (final MapEntry(:key, :value) in map.entries) '$key': _plain(value),
    },
    final List<Object?> list => [for (final item in list) _plain(item)],
    _ => node,
  };

  static void _writeMap(
    StringBuffer buffer,
    Map<String, Object?> map,
    String indent, {
    String? firstIndent,
  }) {
    var lineIndent = firstIndent ?? indent;
    for (final MapEntry(:key, :value) in map.entries) {
      buffer.write('$lineIndent${_key(key)}:');
      lineIndent = indent;
      switch (value) {
        case final Map<String, Object?> child when child.isNotEmpty:
          buffer.write('\n');
          _writeMap(buffer, child, '$indent  ');
        case final List<Map<String, Object?>> items when items.isNotEmpty:
          buffer.write('\n');
          for (final item in items) {
            _writeMap(buffer, item, '$indent    ', firstIndent: '$indent  - ');
          }
        default:
          buffer.write(' ${_scalar(value)}\n');
      }
    }
  }

  /// Names of singers are keys too. Words such as `no` are not text to every
  /// program that reads YAML.
  static final _plainKey = RegExp(
    r'^(?!(?:y|n|yes|no|on|off|true|false|null)$)[a-z][A-Za-z0-9]*$',
  );

  static String _key(String key) =>
      _plainKey.hasMatch(key) ? key : _quoted(key);

  /// Text is always quoted, so nothing in it can be taken for YAML.
  static String _scalar(Object? value) => switch (value) {
    final String text => _quoted(text),
    final double number when number == number.roundToDouble() =>
      '${number.toInt()}',
    final List<Object?> list => '[${list.map(_scalar).join(', ')}]',
    final Map<Object?, Object?> _ => '{}',
    _ => '$value',
  };

  /// YAML reads JSON strings, but not every character JSON leaves unescaped.
  static String _quoted(String text) => jsonEncode(text).replaceAllMapped(
    RegExp('[\u007F-\u009F\u2028\u2029\uFEFF\uFFFE\uFFFF]'),
    (match) =>
        '\\u${match[0]!.codeUnitAt(0).toRadixString(16).padLeft(4, '0')}',
  );
}

/// Part of the settings in a project. The file can be edited by hand, so
/// whatever is missing or unusable gives way to a fallback.
class ProjectSection {
  final Map<String, Object?> values;

  const ProjectSection(this.values);

  ProjectSection section(String key) =>
      maybeSection(key) ?? const ProjectSection({});

  ProjectSection? maybeSection(String key) => switch (values[key]) {
    final Map<String, Object?> map => ProjectSection(map),
    _ => null,
  };

  List<ProjectSection> sections(String key) => switch (values[key]) {
    final List<Object?> list => [
      for (final item in list)
        if (item is Map<String, Object?>) ProjectSection(item),
    ],
    _ => const [],
  };

  /// A name such as `39` is a number to YAML unless it is quoted.
  String? text(String key) => switch (values[key]) {
    final String text when text.trim().isNotEmpty => text,
    final num number => '$number',
    _ => null,
  };

  bool boolean(String key, bool fallback) => switch (values[key]) {
    final bool value => value,
    _ => fallback,
  };

  int? integer(String key, int min, int max) => switch (values[key]) {
    final num value
        when value >= min && value <= max && value == value.roundToDouble() =>
      value.toInt(),
    _ => null,
  };

  T choice<T extends Enum>(String key, List<T> options, T fallback) =>
      options.asNameMap()[values[key]] ?? fallback;

  /// As many choices as [fallback] has, or [fallback] itself.
  List<T> choices<T extends Enum>(
    String key,
    List<T> options,
    List<T> fallback,
  ) {
    final list = values[key];
    if (list is! List<Object?> || list.length != fallback.length) {
      return fallback;
    }
    final names = options.asNameMap();
    final result = [for (final item in list) ?names[item]];
    return result.length == fallback.length
        ? List.unmodifiable(result)
        : fallback;
  }
}
