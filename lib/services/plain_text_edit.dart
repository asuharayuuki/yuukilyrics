import '../models/lyric_ast.dart';

/// Lyrics-only text editing: the user edits the lyric text as plain text,
/// and the edit is carried over to the timed document.
///
///  * Deleting characters also deletes the time tags tied to them: the tags
///    that time a run of characters (and a key-up `[10]` closing it) go once
///    every character of that run is deleted. A ruby goes, with its reading
///    and tags, once its whole base text is deleted.
///  * Typed characters are added as text only, with no tags.
///  * A line break adds a key-up `[10]` tag at the end of the upper line,
///    timed like the first character of the lower line. It stays untimed
///    where that has no time yet, and lyrics without tags get none.
///  * Removing a line break joins the two lines as they are.
class PlainTextEdit {
  const PlainTextEdit._();

  /// The lyric text of [document] as shown in lyrics-only editing: plain
  /// text and ruby base text, without tags or readings.
  static String plainTextOf(LyricDocument document) =>
      document.lines.map(plainLineOf).join('\n');

  static String plainLineOf(LyricLine line) {
    final buffer = StringBuffer();
    for (final node in line.nodes) {
      if (node is LyricText) {
        buffer.write(node.text);
      } else if (node is LyricRuby) {
        buffer.write(node.baseText);
      }
    }
    return buffer.toString();
  }

  /// Applies the change from the plain text of [document] to [newText].
  ///
  /// The change is taken as one replaced range, which is what a single
  /// keystroke, paste, IME commit or cut produces. The text alone does not
  /// say which `あ` of `ああ` was deleted, so [caret], the caret in [newText]
  /// after the edit, settles it: the text behind the caret was not edited.
  /// Without it the longest common prefix is kept. Returns null when the
  /// text is unchanged.
  static LyricDocument? apply(
    LyricDocument document,
    String newText, {
    int? caret,
  }) {
    final items = _flatten(document);
    final oldText = _plainOf(items);
    if (oldText == newText) return null;

    final shorter = oldText.length < newText.length
        ? oldText.length
        : newText.length;
    // Ignored when the text behind the caret did change after all, as with
    // an edit that did not come from the caret.
    var suffix = 0;
    if (caret != null && caret >= 0 && caret <= newText.length) {
      final behind = newText.length - caret;
      if (behind <= shorter && oldText.endsWith(newText.substring(caret))) {
        suffix = behind;
      }
    }
    var prefix = 0;
    while (prefix < shorter - suffix &&
        oldText.codeUnitAt(prefix) == newText.codeUnitAt(prefix)) {
      prefix++;
    }
    while (suffix < shorter - prefix &&
        oldText.codeUnitAt(oldText.length - 1 - suffix) ==
            newText.codeUnitAt(newText.length - 1 - suffix)) {
      suffix++;
    }
    // Never split a surrogate pair between the kept and the changed part.
    while (prefix > 0 && _isHighSurrogate(oldText.codeUnitAt(prefix - 1))) {
      prefix--;
    }
    while (suffix > 0 &&
        _isLowSurrogate(oldText.codeUnitAt(oldText.length - suffix))) {
      suffix--;
    }

    final deleteEnd = oldText.length - suffix;
    final inserted = newText.substring(prefix, newText.length - suffix);

    _delete(items, prefix, deleteEnd);
    _insert(items, prefix, inserted);
    return _rebuild(items);
  }

  // ─── Flat model ─────────────────────────────────────────────────────────

  static List<_Item> _flatten(LyricDocument document) {
    final items = <_Item>[];
    for (var lineIndex = 0; lineIndex < document.lines.length; lineIndex++) {
      if (lineIndex > 0) items.add(_Break());
      for (final node in document.lines[lineIndex].nodes) {
        switch (node) {
          case LyricTimeTag():
            items.add(_Tag(node));
          case LyricText():
            for (final unit in node.text.codeUnits) {
              items.add(_Char(String.fromCharCode(unit)));
            }
          case LyricRuby():
            if (node.baseText.isEmpty) {
              items.add(_EmptyRuby(node));
            } else {
              for (final unit in node.baseText.codeUnits) {
                items.add(_Char(String.fromCharCode(unit), ruby: node));
              }
            }
          default:
            throw StateError('Unknown lyric node: $node');
        }
      }
    }
    return items;
  }

  static String _plainOf(List<_Item> items) {
    final buffer = StringBuffer();
    for (final item in items) {
      if (item is _Char) buffer.write(item.unit);
      if (item is _Break) buffer.write('\n');
    }
    return buffer.toString();
  }

  /// Item indices of each plain-text code unit (characters and breaks).
  static List<int> _plainItemIndices(List<_Item> items) => [
    for (var index = 0; index < items.length; index++)
      if (items[index] is _Char || items[index] is _Break) index,
  ];

  // ─── Deleting ───────────────────────────────────────────────────────────

  static void _delete(List<_Item> items, int start, int end) {
    if (start >= end) return;
    final plainIndices = _plainItemIndices(items);
    final deleted = <_Item>{
      for (var plain = start; plain < end; plain++) items[plainIndices[plain]],
    };

    for (final group in _groups(items)) {
      if (group.chars.isNotEmpty && group.chars.every(deleted.contains)) {
        deleted.addAll(group.tags);
      }
    }
    items.removeWhere(deleted.contains);
  }

  /// Splits [items] into timing runs. A run starts at the tags that time it
  /// (consecutive tags share the run), or at a ruby, which carries its own
  /// tags, and takes the characters up to the next such start. A key-up
  /// `[10]` belongs to the run it closes; characters after it start a new,
  /// untimed run. Line breaks end every run.
  static List<_Group> _groups(List<_Item> items) {
    final groups = <_Group>[];
    var current = _Group();
    void startNew() {
      groups.add(current);
      current = _Group();
    }

    LyricRuby? currentRuby;
    var closed = false;
    for (final item in items) {
      switch (item) {
        case _Break():
          startNew();
          currentRuby = null;
          closed = false;
        case _Tag(:final tag) when tag.type == 10:
          current.tags.add(item);
          closed = current.chars.isNotEmpty;
        case _Tag() || _EmptyRuby():
          if (current.chars.isNotEmpty) startNew();
          current.tags.add(item);
          currentRuby = null;
          closed = false;
        case _Char(:final ruby):
          if (closed || (ruby != null && ruby != currentRuby)) {
            if (current.chars.isNotEmpty) startNew();
            currentRuby = ruby;
            closed = false;
          }
          current.chars.add(item);
      }
    }
    groups.add(current);
    return groups;
  }

  // ─── Inserting ──────────────────────────────────────────────────────────

  static void _insert(List<_Item> items, int position, String text) {
    var plain = position;
    final parts = text.split('\n');
    for (var index = 0; index < parts.length; index++) {
      if (index > 0) {
        _insertBreak(items, plain);
        plain++;
      }
      _insertText(items, plain, parts[index]);
      plain += parts[index].length;
    }
  }

  /// Adds [text] right after the character before [position], so it joins
  /// that character's timing. At the start of a line it goes before the
  /// first character, after the tags that time it. It extends a ruby base
  /// only when typed inside it.
  ///
  /// Spaces are not sung, so spaces alone go behind a key-up `[10]` that
  /// closes the character: `あ[10] [1]い`.
  static void _insertText(List<_Item> items, int position, String text) {
    if (text.isEmpty) return;
    final plainIndices = _plainItemIndices(items);
    final previous = position > 0 ? items[plainIndices[position - 1]] : null;

    int at;
    LyricRuby? ruby;
    if (previous is _Char) {
      at = plainIndices[position - 1] + 1;
      final next = at < items.length ? items[at] : null;
      if (previous.ruby != null &&
          next is _Char &&
          next.ruby == previous.ruby) {
        ruby = previous.ruby;
      }
      if (text.trim().isEmpty) {
        while (at < items.length && _isEndTag(items[at])) {
          at++;
        }
      }
    } else {
      at = position < plainIndices.length
          ? plainIndices[position]
          : items.length;
    }
    items.insertAll(at, [
      for (final unit in text.codeUnits)
        _Char(String.fromCharCode(unit), ruby: ruby),
    ]);
  }

  /// Breaks the line before [position]. Key-up tags closing the upper line
  /// stay on it; the tags timing the first character of the lower line move
  /// down with it.
  ///
  /// The upper line then gets a key-up `[10]` behind its last character,
  /// unless it already ends with one, timed like the first character of the
  /// lower line. Where that has no time yet, the `[10]` is a check still to
  /// be timed. Lyrics without any tags stay plain text.
  static void _insertBreak(List<_Item> items, int position) {
    final plainIndices = _plainItemIndices(items);
    final previous = position > 0 ? items[plainIndices[position - 1]] : null;

    var at = position > 0 ? plainIndices[position - 1] + 1 : 0;
    if (previous is _Char) {
      while (at < items.length && _isEndTag(items[at])) {
        at++;
      }
    }

    // Spaces before the break are dropped with the end of the line.
    var end = at;
    while (end > 0 && _isSpace(items[end - 1])) {
      end--;
    }
    if (_lineHasChars(items, end) && !_lineEndsWithKeyUp(items, end)) {
      final time = _firstCharTime(items, at) ?? '';
      if (time.isNotEmpty || _lineHasTags(items, end)) {
        items.insert(end, _Tag(LyricTimeTag(type: 10, time: time)));
        at++;
      }
    }
    items.insert(at, _Break());
  }

  static bool _isSpace(_Item item) =>
      item is _Char && item.ruby == null && item.unit.trim().isEmpty;

  static bool _isEndTag(_Item item) => item is _Tag && item.tag.type == 10;

  /// Whether the line ending before item [end] has any lyric character.
  static bool _lineHasChars(List<_Item> items, int end) {
    for (var index = end - 1; index >= 0; index--) {
      final item = items[index];
      if (item is _Break) return false;
      if (item is _Char) return true;
    }
    return false;
  }

  /// Whether the line ending before item [end] has a check or a time.
  static bool _lineHasTags(List<_Item> items, int end) {
    for (var index = end - 1; index >= 0; index--) {
      final item = items[index];
      if (item is _Break) return false;
      if (item is _Tag) return true;
      if (item is _Char &&
          (item.ruby?.rubyNodes.any((node) => node is LyricTimeTag) ?? false)) {
        return true;
      }
    }
    return false;
  }

  static bool _lineEndsWithKeyUp(List<_Item> items, int end) {
    if (end == 0) return false;
    final last = items[end - 1];
    if (_isEndTag(last)) return true;
    // A ruby keeps a key-up tag on its last check inside its reading.
    if (last is _Char && last.ruby != null) {
      return last.ruby!.rubyNodes
          .skip(1)
          .any((node) => node is LyricTimeTag && node.type == 10);
    }
    return false;
  }

  /// The time of the first character from item [start] to the end of its
  /// line: the last timed tag right before it, or a ruby's leading tag.
  /// Spaces before it do not count.
  /// Empty when that character is untimed; null when there is none.
  static String? _firstCharTime(List<_Item> items, int start) {
    String? time;
    for (var index = start; index < items.length; index++) {
      final item = items[index];
      switch (item) {
        case _Break():
          return null;
        case _Tag(:final tag) when tag.type != 10:
          if (tag.time.isNotEmpty) time = tag.time;
        case _EmptyRuby():
          time = null;
        case _Char(:final ruby):
          if (_isSpace(item)) continue;
          if (time == null && ruby != null) {
            final head = ruby.rubyNodes.firstOrNull;
            if (head is LyricTimeTag && head.time.isNotEmpty) time = head.time;
          }
          return time ?? '';
        default:
          break;
      }
    }
    return null;
  }

  // ─── Rebuilding ─────────────────────────────────────────────────────────

  static LyricDocument _rebuild(List<_Item> items) {
    final lines = <LyricLine>[];
    var nodes = <LyricNode>[];
    final placedRubies = <LyricRuby>{};
    final text = StringBuffer();
    final rubyText = StringBuffer();
    LyricRuby? openRuby;

    void flushText() {
      if (text.isNotEmpty) {
        nodes.add(LyricText(text.toString()));
        text.clear();
      }
    }

    void flushRuby() {
      final ruby = openRuby;
      if (ruby == null) return;
      nodes.add(
        LyricRuby(
          baseText: rubyText.toString(),
          rubyNodes: ruby.rubyNodes,
          joinNext: ruby.joinNext,
        ),
      );
      placedRubies.add(ruby);
      rubyText.clear();
      openRuby = null;
    }

    for (final item in items) {
      switch (item) {
        case _Break():
          flushText();
          flushRuby();
          lines.add(LyricLine(nodes: nodes));
          nodes = <LyricNode>[];
        case _Tag(:final tag):
          flushText();
          flushRuby();
          nodes.add(tag);
        case _EmptyRuby(:final ruby):
          flushText();
          flushRuby();
          nodes.add(ruby);
        case _Char(:final unit, :final ruby):
          // A ruby split by an edit keeps its reading on the first part;
          // the rest of its base becomes plain text.
          if (ruby != null &&
              ruby != openRuby &&
              !placedRubies.contains(ruby)) {
            flushText();
            flushRuby();
            openRuby = ruby;
            rubyText.write(unit);
          } else if (ruby != null && ruby == openRuby) {
            rubyText.write(unit);
          } else {
            flushRuby();
            text.write(unit);
          }
      }
    }
    flushText();
    flushRuby();
    lines.add(LyricLine(nodes: nodes));
    return LyricDocument(lines: lines);
  }

  static bool _isHighSurrogate(int unit) => unit >= 0xD800 && unit <= 0xDBFF;
  static bool _isLowSurrogate(int unit) => unit >= 0xDC00 && unit <= 0xDFFF;
}

sealed class _Item {}

class _Tag extends _Item {
  final LyricTimeTag tag;
  _Tag(this.tag);
}

class _Char extends _Item {
  final String unit;
  final LyricRuby? ruby;
  _Char(this.unit, {this.ruby});
}

/// A ruby with an empty base: it has no text to edit, so it is kept like a
/// tag that starts a timing run.
class _EmptyRuby extends _Item {
  final LyricRuby ruby;
  _EmptyRuby(this.ruby);
}

class _Break extends _Item {}

class _Group {
  final tags = <_Item>[];
  final chars = <_Char>[];
}
