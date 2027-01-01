part of '../ass_export_screen.dart';

// Editing one text of the song information.

const _maxSongInfoMarginX = 1800;
const _maxSongInfoMarginY = 1000;
const _minSongInfoSize = 10;
const _maxSongInfoSize = 200;
const _maxSongInfoOutline = 30;

String _songInfoPositionLabel(
  AppLocalizations l10n,
  SongInfoPosition position,
) => switch (position) {
  SongInfoPosition.topLeft => l10n.positionTopLeft,
  SongInfoPosition.topCenter => l10n.positionTopCenter,
  SongInfoPosition.topRight => l10n.positionTopRight,
  SongInfoPosition.bottomLeft => l10n.positionBottomLeft,
  SongInfoPosition.bottomCenter => l10n.positionBottomCenter,
  SongInfoPosition.bottomRight => l10n.positionBottomRight,
};

class _SongInfoDialog extends StatefulWidget {
  /// Changed by the dialog, which returns it when the changes are applied.
  final SongInfoItem item;
  final bool isNew;

  /// The edited item among the others, in the order of the page.
  final List<SongInfoItem> Function(SongInfoItem edited) arrange;
  final AssExportSettings Function(List<SongInfoItem> items) previewSettings;
  final Future<({FontFaceSelection? font})?> Function(
    FontFaceSelection? current,
  )
  chooseFont;
  final Widget Function(
    String label,
    AssColorValue value,
    ValueChanged<AssColorValue> onChanged,
  )
  buildColorRow;

  const _SongInfoDialog({
    required this.item,
    required this.isNew,
    required this.arrange,
    required this.previewSettings,
    required this.chooseFont,
    required this.buildColorRow,
  });

  @override
  State<_SongInfoDialog> createState() => _SongInfoDialogState();
}

class _SongInfoDialogState extends State<_SongInfoDialog>
    with _AssPreviewState {
  late final SongInfoItem _item = widget.item;
  late final _text = TextEditingController(text: _item.text);
  late final _start = TextEditingController(text: _timeText(_item.start));
  late final _end = TextEditingController(text: _timeText(_item.end));

  /// Whether the field holds something that is not a time.
  bool _isStartInvalid = false;
  bool _isEndInvalid = false;

  static String _timeText(Duration? time) =>
      time == null ? '' : LyricTimeTag.formatDuration(time);

  @override
  void dispose() {
    _text.dispose();
    _start.dispose();
    _end.dispose();
    super.dispose();
  }

  bool get _canApply =>
      _item.text.trim().isNotEmpty &&
      !_isStartInvalid &&
      !_isEndInvalid &&
      _item.hasValidTimes;

  void _update(VoidCallback change) {
    setState(change);
    schedulePreview();
  }

  /// The moments at which the item is on the screen, over sample lyrics.
  @override
  Future<Uint8List> renderPreview() async {
    final edited = _item.copy();
    final settings = widget.previewSettings([
      for (final item in widget.arrange(edited))
        if (identical(item, edited) || item.overlaps(edited))
          item.copy()
            ..start = null
            ..end = null,
    ]);
    final fonts = FontService();
    await fonts.prepareFontForRendering(
      fontFilePath: settings.customFontPath,
      faceIndex: settings.fontFaceIndex,
      latinFont: settings.latinFont,
      otherFonts: settings.songInfoFonts,
    );
    return FfmpegService().renderAssPreview(
      assContent: await AssExporter.generateTypographyPreviewAss(settings),
      fontSandboxDir: await fonts.getSandboxFontsDir(),
      lowerHalfOnly: false,
    );
  }

  /// Reads a time field. Empty means no limit.
  void _readTime(
    String text,
    void Function(Duration? time, bool isInvalid) store,
  ) {
    final time = LyricTimeTag.parseDuration(text.trim());
    final isValid = time != null && LyricTimeTag.canHold(time);
    _update(
      () => store(isValid ? time : null, text.trim().isNotEmpty && !isValid),
    );
  }

  Future<void> _chooseFont() async {
    final choice = await widget.chooseFont(_item.font);
    if (choice == null || !mounted) return;
    _update(() {
      _item.font = choice.font;
      _item.missingFont = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final dialogHeight = min(820.0, MediaQuery.sizeOf(context).height * 0.82);
    return AlertDialog(
      title: Text(widget.isNew ? l10n.addSongInfo : l10n.editSongInfo),
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      contentPadding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 620),
        child: SizedBox(
          width: double.maxFinite,
          height: dialogHeight,
          child: LayoutBuilder(
            builder: (context, constraints) => Column(
              children: [
                // A low window must leave room for the settings.
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: constraints.maxHeight * 0.4,
                  ),
                  child: buildPreviewBox(aspectRatio: 16 / 9),
                ),
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.only(top: 16, bottom: 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        TextField(
                          controller: _text,
                          autofocus: widget.isNew,
                          minLines: 1,
                          maxLines: 4,
                          keyboardType: TextInputType.multiline,
                          decoration: InputDecoration(
                            labelText: l10n.songInfoText,
                            hintText: l10n.songInfoTextHint,
                            border: const OutlineInputBorder(),
                          ),
                          onChanged: (value) =>
                              _update(() => _item.text = value),
                        ),
                        _buildPosition(l10n),
                        _buildTimes(l10n),
                        _buildTextStyle(l10n),
                        _buildColors(l10n),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          onPressed: _canApply ? () => Navigator.pop(context, _item) : null,
          child: Text(l10n.apply),
        ),
      ],
    );
  }

  Widget _buildPosition(AppLocalizations l10n) =>
      _DialogGroup(l10n.songInfoPosition, [
        const SizedBox(height: 4),
        DropdownMenu<SongInfoPosition>(
          initialSelection: _item.position,
          expandedInsets: EdgeInsets.zero,
          requestFocusOnTap: false,
          enableSearch: false,
          dropdownMenuEntries: [
            for (final position in SongInfoPosition.values)
              DropdownMenuEntry(
                value: position,
                label: _songInfoPositionLabel(l10n, position),
              ),
          ],
          onSelected: (value) {
            if (value != null) _update(() => _item.position = value);
          },
        ),
        if (!_item.position.isCentered)
          _buildPixels(
            label: l10n.horizontalMargin,
            value: _item.horizontalMargin,
            max: _maxSongInfoMarginX,
            step: 5,
            onChanged: (value) => _item.horizontalMargin = value,
          ),
        _buildPixels(
          label: l10n.verticalMargin,
          value: _item.verticalMargin,
          max: _maxSongInfoMarginY,
          step: 5,
          onChanged: (value) => _item.verticalMargin = value,
        ),
      ]);

  Widget _buildTimes(AppLocalizations l10n) {
    Widget field({
      required TextEditingController controller,
      required String label,
      required String emptyHint,
      required String? error,
      required ValueChanged<String> onChanged,
    }) => Expanded(
      child: TextField(
        controller: controller,
        keyboardType: TextInputType.datetime,
        decoration: InputDecoration(
          labelText: label,
          hintText: emptyHint,
          floatingLabelBehavior: FloatingLabelBehavior.always,
          errorText: error,
          errorMaxLines: 2,
          border: const OutlineInputBorder(),
        ),
        onChanged: onChanged,
      ),
    );

    return _DialogGroup(l10n.songInfoTime, [
      const SizedBox(height: 8),
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          field(
            controller: _start,
            label: l10n.songInfoStart,
            emptyHint: l10n.songInfoFromStart,
            error: _isStartInvalid ? l10n.songInfoTimeInvalid : null,
            onChanged: (text) => _readTime(text, (time, isInvalid) {
              _item.start = time;
              _isStartInvalid = isInvalid;
            }),
          ),
          const SizedBox(width: 12),
          field(
            controller: _end,
            label: l10n.songInfoEnd,
            emptyHint: l10n.songInfoUntilEnd,
            error: _isEndInvalid
                ? l10n.songInfoTimeInvalid
                : _item.hasValidTimes
                ? null
                : l10n.songInfoEndTooEarly,
            onChanged: (text) => _readTime(text, (time, isInvalid) {
              _item.end = time;
              _isEndInvalid = isInvalid;
            }),
          ),
        ],
      ),
      const SizedBox(height: 8),
      Text(
        l10n.songInfoTimeHelp,
        style: Theme.of(context).textTheme.bodySmall?.copyWith(
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
    ]);
  }

  Widget _buildTextStyle(AppLocalizations l10n) {
    final font = _item.font;
    final missingFont = _item.missingFont;
    final colors = Theme.of(context).colorScheme;
    return _DialogGroup(l10n.textSettings, [
      ListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(l10n.songInfoFont),
        subtitle: missingFont != null
            ? Text(
                l10n.fontMissing(missingFont.label, l10n.sameFontAsLyrics),
                style: TextStyle(color: colors.error),
              )
            : Text(
                font == null
                    ? l10n.sameFontAsLyrics
                    : '${font.displayName} · ${font.styleName}',
              ),
        trailing: const Icon(Icons.chevron_right),
        onTap: _chooseFont,
      ),
      _buildPixels(
        label: l10n.fontSize,
        value: _item.fontSize,
        min: _minSongInfoSize,
        max: _maxSongInfoSize,
        onChanged: (value) => _item.fontSize = value,
      ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(l10n.bold),
        value: _item.isBold,
        onChanged: (value) => _update(() => _item.isBold = value),
      ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(l10n.italic),
        value: _item.isItalic,
        onChanged: (value) => _update(() => _item.isItalic = value),
      ),
      _buildPixels(
        label: l10n.textOutlineWidth,
        value: _item.outlineWidth,
        max: _maxSongInfoOutline,
        onChanged: (value) => _item.outlineWidth = value,
      ),
      _buildPixels(
        label: l10n.decorationWidth,
        value: _item.decorationWidth,
        max: _maxSongInfoOutline,
        onChanged: (value) => _item.decorationWidth = value,
      ),
    ]);
  }

  Widget _buildColors(AppLocalizations l10n) => _DialogGroup(l10n.colors, [
    const SizedBox(height: 4),
    widget.buildColorRow(
      l10n.textColor,
      _item.textColor,
      (value) => _update(() => _item.textColor = value),
    ),
    widget.buildColorRow(
      l10n.outlineColor,
      _item.outlineColor,
      (value) => _update(() => _item.outlineColor = value),
    ),
    widget.buildColorRow(
      l10n.decorationColor,
      _item.decorationColor,
      (value) => _update(() => _item.decorationColor = value),
    ),
  ]);

  Widget _buildPixels({
    required String label,
    required int value,
    int min = 0,
    required int max,
    int step = 1,
    required ValueChanged<int> onChanged,
  }) => _DialogSlider(
    label: label,
    valueLabel: '$value px',
    value: value.toDouble(),
    min: min.toDouble(),
    max: max.toDouble(),
    divisions: (max - min) ~/ step,
    onChanged: (value) => _update(() => onChanged(value.round())),
  );
}
