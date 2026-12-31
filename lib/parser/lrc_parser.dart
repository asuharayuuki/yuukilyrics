import '../models/lyric_ast.dart';
import '../services/morae.dart';
import 'package:characters/characters.dart';

/// Reads RhythmicaLyrics' text-edit notation the way its *YOMIKARA does
/// (@RhythmicaLyrics.hsp), so a file means the same thing in both editors.
///
/// Outside ruby, a `[` starts a tag only in one of these exact shapes:
///  * `[mm:ss]`, `[mm:ss:xx]` or `[mm:ss.xx]` (two digits each; seconds are
///    not range-checked),
///  * `[n|mm:ss:xx]` with a colon before the hundredths,
///  * `[n]`, a check count of one to three digits.
/// At most two time tags may follow each other; RhythmicaLyrics reads a
/// third as text. Anything else in brackets is lyric text.
///
/// Times are normalized to `mm:ss:xx`, as RhythmicaLyrics writes them.
class LrcParser {
  static final _plainTag = RegExp(r'^\[(\d\d):(\d\d)(?:[:.](\d\d))?\]');
  static final _checkedTag = RegExp(r'^\[(\d{1,2})\|(\d\d):(\d\d):(\d\d)\]');
  static final _countTag = RegExp(r'^\[(\d{1,3})\]');

  // Inside a ruby reading.
  static final _rubyHeadTime = RegExp(r'^\[(\d\d):(\d\d):(\d\d)\]');
  static final _rubyHeadChecked = RegExp(r'^\[(\d+)\|(\d\d):(\d\d):(\d\d)\]');
  static final _rubyHeadCount = RegExp(r'^\[(\d+)\]');
  static final _rubyTime = RegExp(r'\[(\d\d):(\d\d):(\d\d)\]');

  static final _readingSyntax = RegExp('[}＋\r\n]');

  /// [reading] without what [_parseRuby] would read as notation: the `}`
  /// that ends it, the `＋` that joins units, and tags. Other brackets, such
  /// as `[]` or a `[1]` that is not at the start, are text there and stay.
  static String plainReading(String reading) {
    var plain = reading.replaceAll(_readingSyntax, '');
    // Taking one out can form another, as in `[[1]1]` or `[1][2]`.
    for (var length = -1; length != plain.length;) {
      length = plain.length;
      plain = plain
          .replaceAll(_rubyTime, '')
          .replaceFirst(_rubyHeadChecked, '')
          .replaceFirst(_rubyHeadCount, '');
    }
    return plain;
  }

  /// Parses a single line of extended LRC string into a LyricLine.
  static LyricLine parseLine(String line) {
    final List<LyricNode> nodes = [];
    int cursor = 0;
    // RhythmicaLyrics' rentag_flg: tags read since the last lyric character.
    var consecutiveTags = 0;

    while (cursor < line.length) {
      if (line[cursor] == '[') {
        final tagResult = _parseTimeTag(line, cursor, consecutiveTags);
        if (tagResult != null) {
          nodes.add(tagResult.node);
          cursor = tagResult.endIndex;
          consecutiveTags++;
          continue;
        }
      } else if (line[cursor] == '{') {
        final rubyResult = _parseRuby(line, cursor);
        if (rubyResult != null) {
          nodes.addAll(rubyResult.node);
          cursor = rubyResult.endIndex;
          // A single tag before a ruby becomes its own empty cell there and
          // the count restarts; after two, it is left as it was.
          if (consecutiveTags == 1) consecutiveTags = 0;
          continue;
        }
      }

      // If not a tag or ruby, or parsing failed, it's text.
      // Find the next '[' or '{' strictly after the current cursor
      int nextBracket = line.indexOf('[', cursor + 1);
      int nextBrace = line.indexOf('{', cursor + 1);

      int nextSpec = -1;
      if (nextBracket != -1 && nextBrace != -1) {
        nextSpec = nextBracket < nextBrace ? nextBracket : nextBrace;
      } else if (nextBracket != -1) {
        nextSpec = nextBracket;
      } else if (nextBrace != -1) {
        nextSpec = nextBrace;
      }

      final end = nextSpec == -1 ? line.length : nextSpec;
      final text = line.substring(cursor, end);
      if (nodes.lastOrNull case LyricText previous) {
        nodes[nodes.length - 1] = LyricText(previous.text + text);
      } else {
        nodes.add(LyricText(text));
      }
      consecutiveTags = 0;
      cursor = end;
    }

    return LyricLine(nodes: nodes);
  }

  static _ParseResult<LyricTimeTag>? _parseTimeTag(
    String line,
    int start,
    int consecutiveTags,
  ) {
    final rest = line.substring(start);
    // Checked in RhythmicaLyrics' order: a time tag, then a checked time
    // tag (both only while fewer than two tags precede), then a count.
    final plain = _plainTag.firstMatch(rest);
    if (plain != null) {
      if (consecutiveTags >= 2) return null;
      return _ParseResult(
        LyricTimeTag(time: _time(plain[1]!, plain[2]!, plain[3] ?? '00')),
        start + plain.end,
      );
    }
    final checked = _checkedTag.firstMatch(rest);
    if (checked != null && consecutiveTags < 2) {
      return _ParseResult(
        LyricTimeTag(
          type: int.parse(checked[1]!),
          time: _time(checked[2]!, checked[3]!, checked[4]!),
        ),
        start + checked.end,
      );
    }
    final count = _countTag.firstMatch(rest);
    if (count != null) {
      return _ParseResult(
        LyricTimeTag(type: int.parse(count[1]!), time: ''),
        start + count.end,
      );
    }
    return null;
  }

  /// `{base|reading}` is matched like `^\{.*?\|.*?\}`: the base runs to the
  /// first `|`, the reading to the first `}` after it. The base may hold
  /// braces, so `{あ}い{う|え}` is one ruby on `あ}い{う`.
  static _ParseResult<List<LyricNode>>? _parseRuby(String line, int start) {
    final pipeIndex = line.indexOf('|', start + 1);
    if (pipeIndex == -1) return null;
    final end = line.indexOf('}', pipeIndex + 1);
    if (end == -1) return null;

    final baseText = line.substring(start + 1, pipeIndex);
    final segments = line.substring(pipeIndex + 1, end).split('＋');

    if (segments.length == 1) {
      return _ParseResult([
        LyricRuby(
          baseText: baseText,
          rubyNodes: _parseRubySegment(segments[0]),
        ),
      ], end + 1);
    }

    // With `＋`, every base character is a cell of its own, whatever its
    // width, and takes the readings in order. Characters past the last
    // reading get an empty one; readings past the last character are
    // dropped. Keeping a joined Latin base such as `{AB|[1]え＋[1]び}` as one
    // ruby lost the second check, because only the leading tag of a ruby
    // counts its checks.
    final baseUnits = baseText.isEmpty ? [''] : baseText.characters.toList();
    return _ParseResult([
      for (var i = 0; i < baseUnits.length; i++)
        LyricRuby(
          baseText: baseUnits[i],
          rubyNodes: i < segments.length
              ? _parseRubySegment(segments[i])
              : <LyricNode>[],
          joinNext: i < baseUnits.length - 1,
        ),
    ], end + 1);
  }

  /// Reads one `＋`-separated part of a reading.
  ///
  /// Only a leading `[mm:ss:xx]`, `[n|mm:ss:xx]` or `[n]` is the cell's own
  /// tag (in RhythmicaLyrics the first tag's type stores t_kazu directly).
  /// Every later `[mm:ss:xx]` times the next check, in order, whatever its
  /// position: RhythmicaLyrics collects them and lays them between the morae
  /// of the reading again (mora 1, time 2, mora 2, time 3, ...). Any other
  /// bracket, such as `[]` or a second `[1]`, is part of the reading.
  static List<LyricNode> _parseRubySegment(String segment) {
    final nodes = <LyricNode>[];
    var rest = segment;

    final timeHead = _rubyHeadTime.firstMatch(rest);
    final checkedHead = timeHead == null
        ? _rubyHeadChecked.firstMatch(rest)
        : null;
    final countHead = timeHead == null && checkedHead == null
        ? _rubyHeadCount.firstMatch(rest)
        : null;
    if (timeHead != null) {
      nodes.add(
        LyricTimeTag(time: _time(timeHead[1]!, timeHead[2]!, timeHead[3]!)),
      );
      rest = rest.substring(timeHead.end);
    } else if (checkedHead != null) {
      nodes.add(
        LyricTimeTag(
          type: int.parse(checkedHead[1]!),
          time: _time(checkedHead[2]!, checkedHead[3]!, checkedHead[4]!),
        ),
      );
      rest = rest.substring(checkedHead.end);
    } else if (countHead != null) {
      nodes.add(LyricTimeTag(type: int.parse(countHead[1]!), time: ''));
      rest = rest.substring(countHead.end);
    }

    // Removed one at a time, as RhythmicaLyrics does, so a tag that only
    // forms once an inner one is gone is taken as well.
    final times = <String>[];
    for (
      var match = _rubyTime.firstMatch(rest);
      match != null;
      match = _rubyTime.firstMatch(rest)
    ) {
      times.add(_time(match[1]!, match[2]!, match[3]!));
      rest = rest.replaceRange(match.start, match.end, '');
    }

    final morae = splitMorae(rest);
    final body = <LyricNode>[];
    for (var i = 0; i < morae.length || i < times.length; i++) {
      if (i < morae.length) {
        if (body.lastOrNull case LyricText previous) {
          body[body.length - 1] = LyricText(previous.text + morae[i]);
        } else {
          body.add(LyricText(morae[i]));
        }
      }
      if (i < times.length) body.add(LyricTimeTag(time: times[i]));
    }
    return nodes..addAll(body);
  }

  /// Normalizes two-digit minutes, seconds and hundredths to `mm:ss:xx`,
  /// carrying seconds past 59 over as RhythmicaLyrics' TagToTime does.
  static String _time(String minutes, String seconds, String hundredths) {
    final centiseconds =
        int.parse(minutes) * 6000 +
        int.parse(seconds) * 100 +
        int.parse(hundredths);
    return LyricTimeTag.formatDuration(
      Duration(milliseconds: centiseconds * 10),
    );
  }

  /// Parses a full multiline extended LRC document.
  static LyricDocument parseDocument(String document) {
    List<LyricLine> lines = [];
    for (String line in document.split('\n')) {
      // Remove trailing whitespace (like spaces/tabs at end of line)
      line = line.trimRight();
      lines.add(parseLine(line));
    }
    return LyricDocument(lines: lines);
  }
}

class _ParseResult<T> {
  final T node;
  final int endIndex;
  _ParseResult(this.node, this.endIndex);
}
