import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../services/lyrics_state_service.dart';

/// Lyrics-only text editing: the lyrics are shown and edited as ordinary
/// text, without tags or readings. Each edit is carried over to the timed
/// document by [LyricsStateService.updateFromPlainText].
class PlainLyricsEditor extends StatefulWidget {
  final LyricsStateService lyricsState;

  const PlainLyricsEditor({super.key, required this.lyricsState});

  @override
  State<PlainLyricsEditor> createState() => _PlainLyricsEditorState();
}

class _PlainLyricsEditorState extends State<PlainLyricsEditor> {
  late final TextEditingController _controller;
  late final FocusNode _focusNode;
  bool _applying = false;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.lyricsState.plainText);
    _focusNode = FocusNode();
    widget.lyricsState.addListener(_onStateChanged);
  }

  @override
  void didUpdateWidget(PlainLyricsEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.lyricsState != widget.lyricsState) {
      oldWidget.lyricsState.removeListener(_onStateChanged);
      widget.lyricsState.addListener(_onStateChanged);
      _syncFromState();
    }
  }

  @override
  void dispose() {
    widget.lyricsState.removeListener(_onStateChanged);
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _onChanged(String value) {
    final caret = _controller.selection.extentOffset;
    _applying = true;
    try {
      widget.lyricsState.updateFromPlainText(
        trimLineEndsExceptAt(value, caret),
        // Trimming lines above the caret moves it back.
        caret: caret < 0
            ? null
            : trimLineEndsExceptAt(value.substring(0, caret), caret).length,
      );
    } finally {
      _applying = false;
    }
    _syncFromState();
  }

  void _onStateChanged() {
    if (_applying) return;
    _syncFromState();
  }

  /// Shows the document's lyric text again when the field no longer matches
  /// it, for example after an edit from the toolbar. Spaces at the end of a
  /// line are not kept in the document, so the one being typed is left in
  /// the field until the next character follows it.
  void _syncFromState() {
    final plain = widget.lyricsState.plainText;
    if (trimLineEndsExceptAt(_controller.text, -1) == plain) return;
    final selection = _controller.selection;
    _controller.value = TextEditingValue(
      text: plain,
      selection: selection.isValid
          ? TextSelection(
              baseOffset: selection.baseOffset.clamp(0, plain.length),
              extentOffset: selection.extentOffset.clamp(0, plain.length),
            )
          : TextSelection.collapsed(offset: plain.length),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return TextField(
      controller: _controller,
      focusNode: _focusNode,
      onChanged: _onChanged,
      keyboardType: TextInputType.multiline,
      textInputAction: TextInputAction.newline,
      maxLines: null,
      expands: true,
      textAlignVertical: TextAlignVertical.top,
      style: theme.textTheme.bodyLarge?.copyWith(height: 1.6),
      decoration: InputDecoration(
        border: InputBorder.none,
        hintText: context.l10n.lyricsTextEditHint,
        contentPadding: const EdgeInsets.all(16),
      ),
    );
  }
}

/// Trims whitespace at the end of each line of [text], as the lyrics parser
/// does, except for spaces before [offset] on its line (use -1 for none): one
/// of them may just have been typed. Spaces left behind the caret by an
/// earlier edit are trimmed there too, or they would look like a change to
/// everything between.
String trimLineEndsExceptAt(String text, int offset) {
  final lines = text.split('\n');
  var start = 0;
  for (var index = 0; index < lines.length; index++) {
    final line = lines[index];
    final end = start + line.length;
    var kept = line.trimRight().length;
    if (offset >= start && offset <= end && offset - start > kept) {
      kept = offset - start;
    }
    lines[index] = line.substring(0, kept);
    start = end + 1;
  }
  return lines.join('\n');
}
