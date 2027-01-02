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

class _SongInfoPage extends StatefulWidget {
  /// Changed by the page, which returns it when the changes are applied.
  final SongInfoItem item;
  final bool isNew;

  /// The edited item among the others, in the order of the page.
  final List<SongInfoItem> Function(SongInfoItem edited) arrange;
  final AssExportSettings Function(List<SongInfoItem> items) previewSettings;
  final Future<({FontFaceSelection? font})?> Function(
    FontFaceSelection? current,
  )
  chooseFont;
  final Future<AssColorValue?> Function(AssColorValue current, String title)
  chooseColor;

  const _SongInfoPage({
    required this.item,
    required this.isNew,
    required this.arrange,
    required this.previewSettings,
    required this.chooseFont,
    required this.chooseColor,
  });

  @override
  State<_SongInfoPage> createState() => _SongInfoPageState();
}

class _SongInfoPageState extends State<_SongInfoPage>
    with _AssPreviewState, _SettingRows {
  late final SongInfoItem _item = widget.item;
  late final _text = TextEditingController(text: _item.text);
  late final _start = TextEditingController(text: _timeText(_item.start));
  late final _end = TextEditingController(text: _timeText(_item.end));

  /// Whether the field holds something that is not a time.
  bool _isStartInvalid = false;
  bool _isEndInvalid = false;

  bool _isChanged = false;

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
    setState(() {
      change();
      _isChanged = true;
    });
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

  Future<void> _chooseColor(
    String label,
    AssColorValue current,
    ValueChanged<AssColorValue> onChanged,
  ) async {
    final color = await widget.chooseColor(
      current,
      context.l10n.chooseItem(label),
    );
    if (color != null && mounted) _update(() => onChanged(color));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return _SampledSettingsPage(
      title: widget.isNew ? l10n.addSongInfo : l10n.editSongInfo,
      isChanged: _isChanged,
      onApply: _canApply ? () => Navigator.pop(context, _item) : null,
      sample: buildPreviewBox(aspectRatio: 16 / 9),
      settings: _buildColumn([
        _buildText(l10n),
        _buildPosition(l10n),
        _buildTimes(l10n),
        _buildTextStyle(l10n),
        _buildColors(l10n),
      ]),
    );
  }

  Widget _buildText(AppLocalizations l10n) => _buildSection(
    title: l10n.songInfoText,
    contentPadding: const EdgeInsets.all(16),
    children: [
      TextField(
        controller: _text,
        autofocus: widget.isNew,
        minLines: 1,
        maxLines: 4,
        keyboardType: TextInputType.multiline,
        decoration: InputDecoration(
          hintText: l10n.songInfoTextHint,
        ).applyDefaults(_fieldDecorationTheme),
        onChanged: (value) => _update(() => _item.text = value),
      ),
    ],
  );

  Widget _buildPosition(AppLocalizations l10n) => _buildSection(
    title: l10n.screenSettings,
    children: [
      _buildSettingTile(
        icon: Icons.picture_in_picture_alt_outlined,
        title: l10n.songInfoPosition,
        below: DropdownMenu<SongInfoPosition>(
          initialSelection: _item.position,
          expandedInsets: EdgeInsets.zero,
          requestFocusOnTap: false,
          enableSearch: false,
          inputDecorationTheme: _fieldDecorationTheme,
          dropdownMenuEntries: [
            for (final position in SongInfoPosition.values)
              DropdownMenuEntry(
                value: position,
                label: _songInfoPositionLabel(l10n, position),
              ),
          ],
          onSelected: (value) {
            if (value != null && value != _item.position) {
              _update(() => _item.position = value);
            }
          },
        ),
      ),
      if (!_item.position.isCentered) ...[
        _buildDivider(),
        _buildPixels(
          icon: Icons.width_normal_outlined,
          title: l10n.horizontalMargin,
          value: _item.horizontalMargin,
          max: _maxSongInfoMarginX,
          step: 5,
          onChanged: (value) => _item.horizontalMargin = value,
        ),
      ],
      _buildDivider(),
      _buildPixels(
        icon: Icons.height,
        title: l10n.verticalMargin,
        value: _item.verticalMargin,
        max: _maxSongInfoMarginY,
        step: 5,
        onChanged: (value) => _item.verticalMargin = value,
      ),
    ],
  );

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
        ).applyDefaults(_fieldDecorationTheme),
        onChanged: onChanged,
      ),
    );

    final theme = Theme.of(context);
    return _buildSection(
      title: l10n.songInfoTime,
      contentPadding: const EdgeInsets.fromLTRB(16, 20, 16, 16),
      children: [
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
        const SizedBox(height: 12),
        Text(
          l10n.songInfoTimeHelp,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }

  Widget _buildTextStyle(AppLocalizations l10n) {
    final font = _item.font;
    final missingFont = _item.missingFont;
    return _buildSection(
      title: l10n.textSettings,
      children: [
        _buildSettingTile(
          icon: Icons.font_download_outlined,
          title: l10n.songInfoFont,
          subtitle: font == null
              ? l10n.sameFontAsLyrics
              : '${font.displayName} · ${font.styleName}',
          warning: missingFont == null
              ? null
              : l10n.fontMissing(missingFont.label, l10n.sameFontAsLyrics),
          onTap: _chooseFont,
        ),
        _buildDivider(),
        _buildPixels(
          icon: Icons.format_size,
          title: l10n.fontSize,
          value: _item.fontSize,
          min: _minSongInfoSize,
          max: _maxSongInfoSize,
          onChanged: (value) => _item.fontSize = value,
        ),
        _buildDivider(),
        _buildSwitchSetting(
          icon: Icons.format_bold,
          title: l10n.bold,
          value: _item.isBold,
          onChanged: (value) => _update(() => _item.isBold = value),
        ),
        _buildDivider(),
        _buildSwitchSetting(
          icon: Icons.format_italic,
          title: l10n.italic,
          value: _item.isItalic,
          onChanged: (value) => _update(() => _item.isItalic = value),
        ),
        _buildDivider(),
        _buildPixels(
          icon: Icons.border_color_outlined,
          title: l10n.textOutlineWidth,
          value: _item.outlineWidth,
          max: _maxSongInfoOutline,
          onChanged: (value) => _item.outlineWidth = value,
        ),
        _buildDivider(),
        _buildPixels(
          icon: Icons.blur_on,
          title: l10n.decorationWidth,
          value: _item.decorationWidth,
          max: _maxSongInfoOutline,
          onChanged: (value) => _item.decorationWidth = value,
        ),
      ],
    );
  }

  Widget _buildColors(AppLocalizations l10n) {
    Widget row(
      IconData icon,
      String label,
      AssColorValue value,
      ValueChanged<AssColorValue> onChanged,
    ) => _buildSettingTile(
      icon: icon,
      title: label,
      trailing: ColorPreviewCircle(value: _previewColorValue(value)),
      onTap: () => _chooseColor(label, value, onChanged),
    );

    return _buildSection(
      title: l10n.colors,
      children: [
        row(
          Icons.format_color_text,
          l10n.textColor,
          _item.textColor,
          (value) => _item.textColor = value,
        ),
        _buildDivider(),
        row(
          Icons.border_color_outlined,
          l10n.outlineColor,
          _item.outlineColor,
          (value) => _item.outlineColor = value,
        ),
        _buildDivider(),
        row(
          Icons.blur_on,
          l10n.decorationColor,
          _item.decorationColor,
          (value) => _item.decorationColor = value,
        ),
      ],
    );
  }

  Widget _buildPixels({
    required IconData icon,
    required String title,
    required int value,
    int min = 0,
    required int max,
    int step = 1,
    required ValueChanged<int> onChanged,
  }) => _buildSliderSetting(
    icon: icon,
    title: title,
    valueLabel: '$value px',
    value: value.toDouble(),
    min: min.toDouble(),
    max: max.toDouble(),
    divisions: (max - min) ~/ step,
    onChanged: (value) => _update(() => onChanged(value.round())),
  );
}
