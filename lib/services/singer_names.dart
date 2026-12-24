/// Names of singers as they are used for color rows, line markers in the
/// lyrics and icons. A name such as `A/B` stands for several singers.
class SingerNames {
  const SingerNames._();

  /// `/`, also as typed with a Japanese keyboard.
  static final _separator = RegExp('[/／]');

  /// The single singers of [name].
  static List<String> parts(String name) => name
      .split(_separator)
      .map((part) => part.trim())
      .where((part) => part.isNotEmpty)
      .toList(growable: false);

  /// Two names with the same key belong to the same singer: upper and lower
  /// case do not count, nor does the way a voiced kana is stored. File names
  /// from a Mac hold `ガ` as `カ` followed by a voicing mark.
  static String key(String name) => _composeKana(name.trim()).toLowerCase();

  /// [name] with every singer in [renames] renamed. Separators and spaces
  /// stay as they are.
  static String replaceParts(String name, Map<String, String> renames) =>
      name.splitMapJoin(
        _separator,
        onNonMatch: (part) {
          final singer = part.trim();
          final renamed = renames[singer];
          if (singer.isEmpty || renamed == null) return part;
          return part.replaceFirst(singer, renamed);
        },
      );

  /// Works out what follows from the names of the color rows changing from
  /// [before] to [after], which hold the same rows in the same order.
  ///
  /// `names` are the names the rows should have: renaming `A` to `C` turns
  /// the row `A/B` into `C/B`. `markers` maps every renamed marker to its new
  /// text. A change is left out when a name is blank, when the old name is
  /// still used by another row, or when the new one already belongs to one;
  /// the lyrics of two singers could not be told apart afterwards.
  static ({List<String> names, Map<String, String> markers}) planRenames(
    List<String> before,
    List<String> after,
  ) {
    final oldNames = [for (final name in before) name.trim()];
    final names = [...after];
    final markers = <String, String>{};
    bool isTaken(String name, int row) {
      for (var other = 0; other < names.length; other++) {
        if (other == row) continue;
        if (names[other].trim() == name || oldNames[other] == name) return true;
      }
      return false;
    }

    for (var row = 0; row < names.length; row++) {
      final from = oldNames[row];
      final to = after[row].trim();
      if (from == to || from.isEmpty || to.isEmpty) continue;
      if (isTaken(from, row) || isTaken(to, row)) continue;
      markers[from] = to;
    }

    final singers = {
      for (final MapEntry(key: from, value: to) in markers.entries)
        if (parts(from).length == 1) from: to,
    };
    if (singers.isEmpty) return (names: names, markers: markers);
    for (var row = 0; row < names.length; row++) {
      final from = oldNames[row];
      if (from != after[row].trim() || parts(from).length < 2) continue;
      final to = replaceParts(from, singers);
      if (to == from || isTaken(from, row) || isTaken(to, row)) continue;
      // Renaming `A` to `B` must not turn `A/B` into `B/B`.
      if (parts(to).toSet().length < parts(from).toSet().length) continue;
      names[row] = to;
      markers[from] = to;
    }
    return (names: names, markers: markers);
  }

  static final _voicingMark = RegExp('(.)([\u3099\u309A])', unicode: true);
  static const _voiceable = 'かきくけこさしすせそたちつてとはひふへほ';
  static const _semiVoiceable = 'はひふへほ';
  static const _katakanaOffset = 0x60;

  static String _composeKana(String text) =>
      text.replaceAllMapped(_voicingMark, (match) {
        final base = match[1]!;
        final code = base.runes.first;
        if (base == 'う' || base == 'ウ') {
          return match[2] == '\u3099' ? (base == 'う' ? 'ゔ' : 'ヴ') : match[0]!;
        }
        final isKatakana = code >= 0x30A1 && code <= 0x30F6;
        final hiragana = isKatakana
            ? String.fromCharCode(code - _katakanaOffset)
            : base;
        if (match[2] == '\u3099' && _voiceable.contains(hiragana)) {
          return String.fromCharCode(code + 1);
        }
        if (match[2] == '\u309A' && _semiVoiceable.contains(hiragana)) {
          return String.fromCharCode(code + 2);
        }
        return match[0]!;
      });
}
