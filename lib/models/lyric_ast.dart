abstract class LyricNode {
  String toLrcString();
}

class LyricTimeTag extends LyricNode {
  @override
  String toString() => toLrcString();

  int? type;
  String time; // mutable for in-place tagging

  LyricTimeTag({this.type, required this.time});

  bool get isEmpty => time.isEmpty;

  /// Whether [d] is early enough for a tag. RhythmicaLyrics reads two digits
  /// of minutes, so the last time is 99:59:99.
  static bool canHold(Duration d) => d.inMinutes < 100;

  /// Converts duration to mm:ss:xx (hundredths of second) format.
  ///
  /// Durations that do not fit are clamped: a tag such as `00:-1:-50` or
  /// `100:00:00` would not parse back and would silently turn into lyric
  /// text. See [canHold].
  static String formatDuration(Duration d) {
    if (d.isNegative) d = Duration.zero;
    if (!canHold(d)) d = const Duration(minutes: 100, milliseconds: -10);
    final mm = d.inMinutes.toString().padLeft(2, '0');
    final ss = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    final xx = (d.inMilliseconds.remainder(1000) ~/ 10).toString().padLeft(
      2,
      '0',
    );
    return '$mm:$ss:$xx';
  }

  /// Parses mm:ss:xx or mm:ss.xx back to Duration. Returns null if invalid.
  static Duration? parseDuration(String timeStr) {
    final match = RegExp(
      r'^(\d+):([0-5]\d)(?:[:.]([0-9]{1,3}))?$',
    ).firstMatch(timeStr);
    if (match == null) return null;

    final minutes = int.tryParse(match.group(1)!);
    final seconds = int.tryParse(match.group(2)!);
    if (minutes == null || seconds == null) return null;

    final fraction = match.group(3);
    var milliseconds = 0;
    if (fraction != null) {
      milliseconds = switch (fraction.length) {
        1 => int.parse(fraction) * 100,
        2 => int.parse(fraction) * 10,
        _ => int.parse(fraction),
      };
    }
    return Duration(
      minutes: minutes,
      seconds: seconds,
      milliseconds: milliseconds,
    );
  }

  @override
  String toLrcString() {
    if (type != null) {
      if (time.isEmpty) return '[$type]';
      return '[$type|$time]';
    } else {
      if (time.isEmpty) return '[]';
      return '[$time]';
    }
  }
}

class LyricText extends LyricNode {
  @override
  String toString() => toLrcString();

  final String text;

  LyricText(this.text);

  @override
  String toLrcString() => text;
}

class LyricRuby extends LyricNode {
  @override
  String toString() => toLrcString();

  final String baseText;
  final List<LyricNode> rubyNodes; // mutable list for in-place editing
  final bool joinNext;

  LyricRuby({
    required this.baseText,
    required this.rubyNodes,
    this.joinNext = false,
  });

  String rubyContentToLrcString() {
    final contentNodes = rubyNodes
        .where((node) => node is! LyricTimeTag || node.type != 10)
        .toList();

    // Untimed ruby in the editor's canonical shape — a leading typed tag
    // carrying the check count, followed only by untyped, untimed placeholder
    // tags between morae — is written compactly as `[n]reading`. Anything
    // else (a later typed tag, or text before the first tag) carries meaning
    // that collapsing would lose, so it is written verbatim.
    final tags = contentNodes.whereType<LyricTimeTag>().toList();
    final first = contentNodes.firstOrNull;
    final isCanonicalUntimed =
        first is LyricTimeTag &&
        first.type != null &&
        tags.every((tag) => tag.time.isEmpty) &&
        tags.skip(1).every((tag) => tag.type == null);
    if (isCanonicalUntimed) {
      final fullText = contentNodes
          .whereType<LyricText>()
          .map((e) => e.text)
          .join();
      return '[${first.type}]$fullText';
    }

    // RhythmicaLyrics (*YOMIKARA) reads only a leading tag as the cell's
    // own, with its check count, and every later `[mm:ss:xx]` as the time of
    // the next check, in order. Any other bracket inside a reading, such as
    // an untimed `[]` or a second `[1]`, is shown as part of the ruby. So
    // later tags are written as bare times, and untimed ones (placeholders
    // that only mark where a mora starts) are left out. Key-up `[10]` tags
    // are written after the ruby by [endTagsToLrcString].
    final buffer = StringBuffer();
    for (var index = 0; index < rubyNodes.length; index++) {
      final node = rubyNodes[index];
      if (node is! LyricTimeTag) {
        buffer.write(node.toLrcString());
      } else if (index == 0) {
        if (node.type != null || node.time.isNotEmpty) {
          buffer.write(node.toLrcString());
        }
      } else if (node.type != 10 && node.time.isNotEmpty) {
        buffer.write('[${node.time}]');
      }
    }
    return buffer.toString();
  }

  /// Key-up `[10]` tags held inside the ruby, written after its `}`: inside
  /// a reading RhythmicaLyrics would read them as text. A leading `[10]`
  /// (a key-up check on this very character) stays in the ruby.
  String endTagsToLrcString() {
    final buffer = StringBuffer();
    for (var index = 1; index < rubyNodes.length; index++) {
      final node = rubyNodes[index];
      if (node is LyricTimeTag && node.type == 10) {
        buffer.write(node.toLrcString());
      }
    }
    return buffer.toString();
  }

  @override
  String toLrcString() {
    return '{$baseText|${rubyContentToLrcString()}}${endTagsToLrcString()}';
  }
}

class LyricLine {
  @override
  String toString() => toLrcString();

  final List<LyricNode> nodes; // mutable list for in-place editing

  LyricLine({required this.nodes});

  String toLrcString() => _serialize();

  /// Where each of [nodes] starts in [toLrcString]. Units joined with `＋`
  /// are written as one `{…|…}`, so they all start where it does.
  List<int> lrcNodeOffsets() {
    final offsets = <int>[];
    _serialize(offsets);
    return offsets;
  }

  String _serialize([List<int>? offsets]) {
    final buffer = StringBuffer();
    var index = 0;
    while (index < nodes.length) {
      final node = nodes[index];
      offsets?.add(buffer.length);
      // An untyped, untimed `[]` carries nothing, and RhythmicaLyrics reads
      // it as lyric text.
      if (node is LyricTimeTag && node.type == null && node.time.isEmpty) {
        index++;
        continue;
      }
      if (node is! LyricRuby || !node.joinNext) {
        buffer.write(node.toLrcString());
        index++;
        continue;
      }

      final chain = <LyricRuby>[node];
      while (chain.last.joinNext && index + chain.length < nodes.length) {
        final next = nodes[index + chain.length];
        if (next is! LyricRuby) break;
        chain.add(next);
      }

      // A chain that never ends is written node by node.
      if (chain.length == 1 || chain.last.joinNext) {
        buffer.write(node.toLrcString());
        index++;
        continue;
      }

      offsets?.addAll(List.filled(chain.length - 1, buffer.length));
      buffer
        ..write('{')
        ..write(chain.map((ruby) => ruby.baseText).join())
        ..write('|')
        ..write(chain.map((ruby) => ruby.rubyContentToLrcString()).join('＋'))
        ..write('}')
        ..write(chain.map((ruby) => ruby.endTagsToLrcString()).join());
      index += chain.length;
    }
    return buffer.toString();
  }
}

class LyricDocument {
  @override
  String toString() => toLrcString();

  final List<LyricLine> lines;

  LyricDocument({required this.lines});

  String toLrcString() {
    return lines.map((e) => e.toLrcString()).join('\n');
  }
}
