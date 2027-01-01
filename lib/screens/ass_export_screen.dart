export '../models/ass_export_settings.dart';

import '../utils/constants.dart';
import 'package:flutter/material.dart';
import 'dart:async';

import '../models/lyric_ast.dart';
import '../models/font_library_asset.dart';
import '../models/ass_export_settings.dart';
import '../models/color_preset_asset.dart';
import '../models/project_font.dart';
import '../models/song_info_item.dart';
import '../services/ass_exporter.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'dart:io';
import 'dart:typed_data';
import '../widgets/ass_color_gradient.dart';
import 'ass_preview_screen.dart';
import 'singer_avatar_library_screen.dart';

import '../services/font_service.dart';
import '../services/font_library_service.dart';
import '../services/open_type_font.dart';
import '../services/color_preset_library_service.dart';
import '../services/project_file.dart';
import '../services/n3_color_import_service.dart';
import 'package:file_picker/file_picker.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:flutter/services.dart'
    show
        Clipboard,
        ClipboardData,
        FilteringTextInputFormatter,
        LengthLimitingTextInputFormatter;
import '../services/ffmpeg_service.dart';
import '../models/singer_avatar_asset.dart';
import '../services/singer_avatar_library_service.dart';
import '../services/singer_icon_bindings.dart';
import '../services/singer_names.dart';
import '../services/typography_settings_service.dart';
import '../services/wide_frame.dart';
import 'dart:math';
import '../l10n/l10n.dart';
import '../widgets/font_face_preview_text.dart';
import '../widgets/dual_color_preview.dart';
import '../widgets/saved_color_presets_dialog.dart';
import '../widgets/overlay_portal_semantics.dart';

part 'ass_export/page_state.dart';
part 'ass_export/singer_color_import.dart';
part 'ass_export/singer_icon_sheet.dart';
part 'ass_export/line_alignment_dialog.dart';
part 'ass_export/ass_preview_pane.dart';
part 'ass_export/typography_dialog.dart';
part 'ass_export/song_info_dialog.dart';
part 'ass_export/color_picker_dialog.dart';

class _FontLibraryChoice {
  final FontLibraryAsset? asset;
  final int? faceIndex;
  final bool useBuiltIn;
  final bool openManager;

  const _FontLibraryChoice.asset(this.asset, this.faceIndex)
    : useBuiltIn = false,
      openManager = false;

  const _FontLibraryChoice.builtIn()
    : asset = null,
      faceIndex = null,
      useBuiltIn = true,
      openManager = false;

  const _FontLibraryChoice.manage()
    : asset = null,
      faceIndex = null,
      useBuiltIn = false,
      openManager = true;

  const _FontLibraryChoice.usePrimary()
    : asset = null,
      faceIndex = null,
      useBuiltIn = false,
      openManager = false;

  /// Null for [_FontLibraryChoice.usePrimary].
  FontFaceSelection? get selection => useBuiltIn
      ? _bundledFontSelection
      : switch (asset) {
          final asset? => _fontSelection(
            asset,
            asset.faces.firstWhere((face) => face.index == faceIndex),
          ),
          null => null,
        };
}

class AssExportScreen extends StatefulWidget {
  final Widget? drawer;
  final Future<void> Function(AssExportSettings settings) onExport;
  final Future<void> Function(AssExportSettings settings)? onExportVideo;
  final String? mediaFilePath;
  final LyricDocument? document;
  final SingerAvatarLibraryService avatarLibrary;

  /// Called when color rows were renamed, to rename their markers in the
  /// lyrics: `renames` from old to new, and all `markers` used until then.
  final void Function(Map<String, String> renames, List<String> markers)?
  onSingersRenamed;
  final FontLibraryService fontLibrary;
  final ColorPresetLibraryService colorPresetLibrary;
  final AssExportPageState pageState;
  final VoidCallback? onManageFonts;

  const AssExportScreen({
    super.key,
    this.drawer,
    required this.onExport,
    this.onExportVideo,
    this.mediaFilePath,
    this.document,
    required this.avatarLibrary,
    this.onSingersRenamed,
    required this.fontLibrary,
    required this.colorPresetLibrary,
    required this.pageState,
    this.onManageFonts,
  });

  @override
  State<AssExportScreen> createState() => _AssExportScreenState();
}

class _AssExportScreenState extends State<AssExportScreen> {
  static const Map<SingerColorPreset, _SingerColorPalette> _singerColorPresets =
      {
        SingerColorPreset.blue: _SingerColorPalette(
          sungTextColor: AssColorValue.solid(Color(0xFF0000AF)),
          sungOutlineColor: AssColorValue.solid(Color(0xFFFFFFFF)),
          sungDecorationColor: AssColorValue.solid(Color(0xFFE1E196)),
          unsungTextColor: AssColorValue.solid(Color(0xFFE1E1FF)),
          unsungOutlineColor: AssColorValue.solid(Color(0xFF000000)),
          unsungDecorationColor: AssColorValue.solid(Color(0xFF96BFFF)),
        ),
        SingerColorPreset.standard: _SingerColorPalette(
          sungTextColor: AssColorValue.solid(Color(0xFFEB0000)),
          sungOutlineColor: AssColorValue.solid(Color(0xFFFFFFFF)),
          sungDecorationColor: AssColorValue.solid(Color(0xFFE1E196)),
          unsungTextColor: AssColorValue.solid(Color(0xFFFFEBEB)),
          unsungOutlineColor: AssColorValue.solid(Color(0xFF030303)),
          unsungDecorationColor: AssColorValue.solid(Color(0xFFE19696)),
        ),
        SingerColorPreset.chorus: _SingerColorPalette(
          sungTextColor: AssColorValue.solid(Color(0xFFFF9B00)),
          sungOutlineColor: AssColorValue.solid(Color(0xFFFFFFFF)),
          sungDecorationColor: AssColorValue.solid(Color(0xFFFFE19B)),
          unsungTextColor: AssColorValue.solid(Color(0xFFFFFFFF)),
          unsungOutlineColor: AssColorValue.solid(Color(0xFF3C2300)),
          unsungDecorationColor: AssColorValue.solid(Color(0xFFFFE19B)),
        ),
        SingerColorPreset.blue2: _SingerColorPalette(
          sungTextColor: AssColorValue.solid(Color(0xFF0000AF)),
          sungOutlineColor: AssColorValue.solid(Color(0xFFFFFFFF)),
          sungDecorationColor: AssColorValue.solid(Color(0xFF969664)),
          unsungTextColor: AssColorValue.solid(Color(0xFFE1E1FF)),
          unsungOutlineColor: AssColorValue.solid(Color(0xFF00009C)),
          unsungDecorationColor: AssColorValue.solid(Color(0xFF555580)),
        ),
        SingerColorPreset.purple: _SingerColorPalette(
          sungTextColor: AssColorValue.solid(Color(0xFF7732FE)),
          sungOutlineColor: AssColorValue.solid(Color(0xFFFFFFFF)),
          sungDecorationColor: AssColorValue.solid(Color(0xFF969664)),
          unsungTextColor: AssColorValue.solid(Color(0xFFE1E1FF)),
          unsungOutlineColor: AssColorValue.solid(Color(0xFF451D94)),
          unsungDecorationColor: AssColorValue.solid(Color(0xFF694A94)),
        ),
        SingerColorPreset.bluePurple: _SingerColorPalette(
          sungTextColor: AssColorValue.gradient(
            color0: Color(0xFF0000AF),
            color100: Color(0xFF7732FE),
          ),
          sungOutlineColor: AssColorValue.solid(Color(0xFFFFFFFF)),
          sungDecorationColor: AssColorValue.solid(Color(0xFF969664)),
          unsungTextColor: AssColorValue.solid(Color(0xFFFFFFFF)),
          unsungOutlineColor: AssColorValue.gradient(
            color0: Color(0xFF00009C),
            color100: Color(0xFF451D94),
          ),
          unsungDecorationColor: AssColorValue.gradient(
            color0: Color(0xFF555580),
            color100: Color(0xFF694A94),
          ),
        ),
        SingerColorPreset.ciel: _SingerColorPalette(
          sungTextColor: AssColorValue.solid(Color(0xFF0C46BC)),
          sungOutlineColor: AssColorValue.solid(Color(0xFFFFFFFF)),
          sungDecorationColor: AssColorValue.solid(Color(0xFFE1E196)),
          unsungTextColor: AssColorValue.solid(Color(0xFFE1E1FF)),
          unsungOutlineColor: AssColorValue.solid(Color(0xFF0C46BC)),
          unsungDecorationColor: AssColorValue.solid(Color(0xFF9696E1)),
        ),
        SingerColorPreset.sooda: _SingerColorPalette(
          sungTextColor: AssColorValue.solid(Color(0xFF214F7B)),
          sungOutlineColor: AssColorValue.solid(Color(0xFFFFFFFF)),
          sungDecorationColor: AssColorValue.solid(Color(0xFFE1E196)),
          unsungTextColor: AssColorValue.solid(Color(0xFFEBEBFF)),
          unsungOutlineColor: AssColorValue.solid(Color(0xFF214F7B)),
          unsungDecorationColor: AssColorValue.solid(Color(0xFFA8DAF5)),
        ),
        SingerColorPreset.kusou: _SingerColorPalette(
          sungTextColor: AssColorValue.gradient(
            color0: Color(0xFF0C46BC),
            color100: Color(0xFF214F7B),
          ),
          sungOutlineColor: AssColorValue.solid(Color(0xFFFFFFFF)),
          sungDecorationColor: AssColorValue.solid(Color(0xFFE1E196)),
          unsungTextColor: AssColorValue.solid(Color(0xFFFFFFFF)),
          unsungOutlineColor: AssColorValue.gradient(
            color0: Color(0xFF0C46BC),
            color100: Color(0xFF214F7B),
          ),
          unsungDecorationColor: AssColorValue.gradient(
            color0: Color(0xFF9696E1),
            color100: Color(0xFFA8DAF5),
          ),
        ),
        SingerColorPreset.lachenalia: _SingerColorPalette(
          sungTextColor: AssColorValue.gradient(
            color0: Color(0xFF0572A4),
            color100: Color(0xFF052951),
          ),
          sungOutlineColor: AssColorValue.solid(Color(0xFFFFFFFF)),
          sungDecorationColor: AssColorValue.solid(Color(0xFFE1E196)),
          unsungTextColor: AssColorValue.solid(Color(0xFFDCF0FC)),
          unsungOutlineColor: AssColorValue.solid(Color(0xFF43464A)),
          unsungDecorationColor: AssColorValue.solid(Color(0xFFE19696)),
        ),
      };

  late final AssExportPageState _pageState;
  late final List<TextEditingController> _singerControllers;
  late final TextEditingController _defaultColorNameController;
  late TextEditingController _resolutionController;
  final TextEditingController _widthController = TextEditingController();
  bool _isExporting = false;
  bool _isOpeningPreview = false;
  String? _previewFontFamily;
  late final int _projectRevision;

  String? get _customFontPath => _pageState._customFontPath;
  String get _fontName => _pageState._fontName;
  String get _fontDisplayName => _pageState._fontDisplayName;
  String get _fontStyleName => _pageState._fontStyleName;
  int get _fontFaceIndex => _pageState._fontFaceIndex;
  bool get _isBold => _pageState._isBold;
  set _isBold(bool value) => _pageState._isBold = value;
  List<SingerColorInfo> get _singerColors => _pageState._singerColors;
  bool get _showSingerPrefixesInAss => _pageState._showSingerPrefixesInAss;
  set _showSingerPrefixesInAss(bool value) =>
      _pageState._showSingerPrefixesInAss = value;
  AssColorValue get _sungTextColor => _pageState._sungTextColor;
  set _sungTextColor(AssColorValue value) => _pageState._sungTextColor = value;
  AssColorValue get _sungOutlineColor => _pageState._sungOutlineColor;
  set _sungOutlineColor(AssColorValue value) =>
      _pageState._sungOutlineColor = value;
  AssColorValue get _sungDecorationColor => _pageState._sungDecorationColor;
  set _sungDecorationColor(AssColorValue value) =>
      _pageState._sungDecorationColor = value;
  AssColorValue get _unsungTextColor => _pageState._unsungTextColor;
  set _unsungTextColor(AssColorValue value) =>
      _pageState._unsungTextColor = value;
  AssColorValue get _unsungOutlineColor => _pageState._unsungOutlineColor;
  set _unsungOutlineColor(AssColorValue value) =>
      _pageState._unsungOutlineColor = value;
  AssColorValue get _unsungDecorationColor => _pageState._unsungDecorationColor;
  set _unsungDecorationColor(AssColorValue value) =>
      _pageState._unsungDecorationColor = value;
  set _defaultColorPreset(SingerColorPreset value) =>
      _pageState._defaultColorPreset = value;
  double get _fontSize => _pageState._fontSize;
  int get _letterSpacingStep => _pageState._letterSpacingStep;
  double get _outlineWidth => _pageState._outlineWidth;
  double? get _fontOutlineWidth => _pageState._fontOutlineWidth;
  double? get _rubyFontSize => _pageState._rubyFontSize;
  double? get _rubyOutlineWidth => _pageState._rubyOutlineWidth;
  double? get _rubyBaseGap => _pageState._rubyBaseGap;
  double? get _lineSpacing => _pageState._lineSpacing;
  double get _lyricsBottomMargin => _pageState._lyricsBottomMargin;
  double? get _singerAvatarSize => _pageState._singerAvatarSize;
  double get _singerAvatarGap => _pageState._singerAvatarGap;
  int get _blurLevel => _pageState._blurLevel;
  set _blurLevel(int value) => _pageState._blurLevel = value;
  int get _resolutionHeight => _pageState._resolutionHeight;
  set _resolutionHeight(int value) => _pageState._resolutionHeight = value;
  AssPagingMode get _pagingMode => _pageState._pagingMode;
  set _pagingMode(AssPagingMode value) => _pageState._pagingMode = value;
  List<AssLineAlignment> get _twoLineAlignments =>
      _pageState._twoLineAlignments;
  set _twoLineAlignments(List<AssLineAlignment> value) =>
      _pageState._twoLineAlignments = List.unmodifiable(value);
  List<AssLineAlignment> get _threeLineAlignments =>
      _pageState._threeLineAlignments;
  set _threeLineAlignments(List<AssLineAlignment> value) =>
      _pageState._threeLineAlignments = List.unmodifiable(value);
  List<AssLineAlignment> get _fourLineAlignments =>
      _pageState._fourLineAlignments;
  set _fourLineAlignments(List<AssLineAlignment> value) =>
      _pageState._fourLineAlignments = List.unmodifiable(value);
  double get _interludeThreshold => _pageState._interludeThreshold;
  set _interludeThreshold(double value) =>
      _pageState._interludeThreshold = value;
  int get _horizontalMargin => _pageState._horizontalMargin;
  set _horizontalMargin(int value) => _pageState._horizontalMargin = value;
  int? get _baselineResolutionHeight => _pageState._baselineResolutionHeight;
  set _baselineResolutionHeight(int? value) =>
      _pageState._baselineResolutionHeight = value;

  @override
  void initState() {
    super.initState();
    _pageState = widget.pageState;
    _projectRevision = _pageState.projectRevision;
    _singerControllers = [
      for (final singer in _singerColors)
        TextEditingController(text: singer.prefix),
    ];
    _resetCommittedNames();
    _defaultColorNameController = TextEditingController(
      text: _pageState._defaultColorName ?? '',
    );
    _resolutionController = TextEditingController(
      text: _pageState._resolutionText,
    );
    _resolutionController.addListener(_onResolutionTextChanged);
    widget.fontLibrary.addListener(_handleFontLibraryChanged);
    widget.fontLibrary.refresh();
    _initVideoResolution();
  }

  Future<void> _loadPersistedPreviewFont() async {
    final path = _customFontPath;
    if (path == null) return;
    final asset = widget.fontLibrary.assets
        .where((asset) => asset.path == path)
        .firstOrNull;
    if (asset == null) return;
    final faceIndex = _fontFaceIndex;
    try {
      final family = await widget.fontLibrary.loadPreviewFontFamily(
        asset: asset,
        faceIndex: faceIndex,
      );
      if (mounted &&
          _customFontPath == path &&
          _fontFaceIndex == faceIndex &&
          _previewFontFamily != family) {
        setState(() => _previewFontFamily = family);
      }
    } catch (error) {
      debugPrint('Failed to load persisted preview font: $error');
    }
  }

  @override
  void didUpdateWidget(AssExportScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.mediaFilePath != oldWidget.mediaFilePath) {
      _initVideoResolution();
    }
    if (widget.fontLibrary != oldWidget.fontLibrary) {
      oldWidget.fontLibrary.removeListener(_handleFontLibraryChanged);
      widget.fontLibrary.addListener(_handleFontLibraryChanged);
      widget.fontLibrary.refresh();
    }
  }

  void _handleFontLibraryChanged() {
    if (!mounted || widget.fontLibrary.isLoading) return;
    _pageState.resolveFonts(widget.fontLibrary);
    if (_customFontPath == null) _previewFontFamily = null;
    unawaited(_loadPersistedPreviewFont());
    setState(() {});
  }

  static const _minResolutionHeight = 144;

  void _onResolutionTextChanged() {
    _pageState._resolutionText = _resolutionController.text;
    final h = int.tryParse(_resolutionController.text);
    // Zero, negative or half-typed heights would write a broken ASS file.
    if (h != null && h >= _minResolutionHeight && h != _resolutionHeight) {
      setState(() => _resolutionHeight = h);
    }
  }

  Future<void> _initVideoResolution() async {
    final mediaPath = widget.mediaFilePath;
    if (mediaPath == null || _pageState._sourceResolutionPath == mediaPath) {
      return;
    }
    final res = await FfmpegService().getVideoResolution(mediaPath);
    if (res == null || !mounted || widget.mediaFilePath != mediaPath) return;

    final paddedHeight = WideFrame.exportSize(res.width, res.height).height;
    setState(() {
      _pageState._sourceResolutionPath = mediaPath;
      _baselineResolutionHeight = paddedHeight;
      // A project says itself how large its subtitles are.
      if (_pageState._keepsResolution) {
        _pageState._keepsResolution = false;
        return;
      }
      _resolutionHeight = paddedHeight;
      _resolutionController.text = paddedHeight.toString();
    });
  }

  @override
  void dispose() {
    _commitSingerNames(isDisposing: true);
    _resolutionController.removeListener(_onResolutionTextChanged);
    _resolutionController.dispose();
    _widthController.dispose();
    widget.fontLibrary.removeListener(_handleFontLibraryChanged);
    for (var c in _singerControllers) {
      c.dispose();
    }
    _defaultColorNameController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final canPreview = widget.mediaFilePath != null && widget.document != null;

    return Scaffold(
      drawer: widget.drawer,
      onDrawerChanged: (isOpened) {
        if (isOpened) _commitSingerNames();
      },
      appBar: AppBar(
        leading: widget.drawer == null
            ? null
            : Builder(
                builder: (context) => IconButton(
                  onPressed: () => Scaffold.of(context).openDrawer(),
                  icon: const Icon(Icons.menu),
                  tooltip: context.l10n.openNavigationMenu,
                ),
              ),
        title: Text(context.l10n.assExport),
        centerTitle: false,
        actions: [
          IconButton(
            onPressed: canPreview && !_isOpeningPreview ? _previewAss : null,
            icon: const Icon(Icons.play_circle_outline),
            tooltip: context.l10n.preview,
          ),
          const SizedBox(width: 4),
          // Export is the page's main action, so it gets the tonal emphasis.
          IconButton.filledTonal(
            onPressed: _isExporting ? null : _showExportOptions,
            icon: _isExporting
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.download),
            tooltip: context.l10n.export,
          ),
          const SizedBox(width: 12),
        ],
      ),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final horizontalPadding = constraints.maxWidth < 600 ? 16.0 : 32.0;
          return SingleChildScrollView(
            key: const PageStorageKey<String>('ass-export-scroll'),
            padding: EdgeInsets.fromLTRB(
              horizontalPadding,
              8,
              horizontalPadding,
              40,
            ),
            child: Align(
              alignment: Alignment.topCenter,
              child: constraints.maxWidth < _twoColumnWidth
                  ? ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 680),
                      child: _buildColumn([
                        _buildColorSection(),
                        _buildSingerSection(),
                        _buildTypographySection(),
                        _buildLayoutSection(),
                        _buildEffectSection(),
                        _buildSongInfoSection(),
                      ]),
                    )
                  : ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 1240),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: _buildColumn([
                              _buildColorSection(),
                              _buildSingerSection(),
                              _buildEffectSection(),
                              _buildSongInfoSection(),
                            ]),
                          ),
                          const SizedBox(width: 24),
                          Expanded(
                            child: _buildColumn([
                              _buildTypographySection(),
                              _buildLayoutSection(),
                            ]),
                          ),
                        ],
                      ),
                    ),
            ),
          );
        },
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Layout primitives
  //
  // Every setting on this page is built from the same pieces so that insets,
  // type scale and icon placement line up: a section header, a tonal card,
  // and Material 3 list rows ([icon] title / supporting text [trailing]).
  // Controls that need more room (sliders, text fields, menus) sit below
  // their row, indented to the title's start edge.
  // ---------------------------------------------------------------------------

  /// Start edge of row text: 16 (row inset) + 24 (icon) + 16 (gap).
  static const double _rowTextInset = 56;

  /// End edge of row content, matching the Material 3 list item spec.
  static const double _rowEndInset = 24;

  static const double _cardRadius = 24;

  /// Page width from which the sections stand in two columns.
  static const double _twoColumnWidth = 1000;

  /// Radius of surfaces nested in a card (card radius minus its 8 px inset).
  static const double _innerRadius = 16;

  InputDecorationTheme get _fieldDecorationTheme => InputDecorationTheme(
    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
  );

  Widget _buildColumn(List<Widget> sections) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final (index, section) in sections.indexed) ...[
        if (index > 0) const SizedBox(height: 24),
        section,
      ],
    ],
  );

  Widget _buildColorSection() {
    return _buildSection(
      title: context.l10n.colors,
      contentPadding: const EdgeInsets.all(8),
      children: [
        _buildSingerColorCard(
          isDefault: true,
          controller: _defaultColorNameController,
          hintText: context.l10n.defaultColors,
          sungColor: _sungTextColor,
          unsungColor: _unsungTextColor,
          onTap: _showDefaultColorSettings,
          onDelete: _singerColors.isEmpty ? null : _deleteDefaultColor,
          onPrefixChanged: (val) {
            // A blank name falls back to the localized "default colors"
            // label and is not used as a line marker.
            _pageState._defaultColorName = val.trim().isEmpty ? null : val;
            _publishActiveColorPresets();
          },
        ),
        for (int i = 0; i < _singerColors.length; i++) ...[
          const SizedBox(height: 8),
          _buildSingerColorCard(
            isDefault: false,
            controller: _singerControllers[i],
            sungColor: _singerColors[i].sungTextColor,
            unsungColor: _singerColors[i].unsungTextColor,
            onTap: () => _showSingerColorSettings(i),
            onDelete: () {
              _commitSingerNames();
              setState(() {
                _singerColors.removeAt(i);
                _singerControllers[i].dispose();
                _singerControllers.removeAt(i);
              });
              _resetCommittedNames();
              _publishActiveColorPresets();
            },
            onPrefixChanged: (val) {
              _singerColors[i].prefix = val;
              _publishActiveColorPresets();
            },
          ),
        ],
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 16, 8, 8),
          child: _buildColorActions(),
        ),
      ],
    );
  }

  /// Add / saved presets / source, as one row of equal-height buttons that
  /// wraps onto two rows on narrow screens.
  Widget _buildColorActions() {
    final addButton = FilledButton.tonalIcon(
      onPressed: _addSingerColor,
      icon: const Icon(Icons.add),
      label: Text(context.l10n.addSinger),
    );
    final presetsButton = OutlinedButton.icon(
      onPressed: _showSavedColorPresetsDialog,
      icon: const Icon(Icons.palette_outlined),
      label: Text(context.l10n.savedColorPresets),
    );
    final sourceButton = OutlinedButton.icon(
      onPressed: _showCurrentSingerColorMarkdownDialog,
      icon: const Icon(Icons.code),
      label: Text(context.l10n.sourceCode),
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= 520) {
          return Row(
            children: [
              Expanded(child: addButton),
              const SizedBox(width: 8),
              Expanded(child: presetsButton),
              const SizedBox(width: 8),
              Expanded(child: sourceButton),
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            addButton,
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(child: presetsButton),
                const SizedBox(width: 8),
                Expanded(child: sourceButton),
              ],
            ),
          ],
        );
      },
    );
  }

  Widget _buildTypographySection() {
    final latinFont = _pageState._latinFont;
    final missingFont = _pageState._missingFont;
    final missingLatinFont = _pageState._missingLatinFont;
    return _buildSection(
      title: context.l10n.textSettings,
      children: [
        _buildSettingTile(
          icon: Icons.font_download_outlined,
          title: context.l10n.japaneseLyricsFont,
          subtitle: '$_fontDisplayName · $_fontStyleName',
          warning: missingFont == null
              ? null
              : context.l10n.fontMissing(missingFont.label, _fontDisplayName),
          onTap: _showFontLibraryPicker,
        ),
        _buildDivider(),
        _buildSettingTile(
          icon: Icons.abc,
          title: context.l10n.latinLyricsFont,
          subtitle: latinFont == null
              ? context.l10n.useJapaneseLyricsFont
              : '${latinFont.displayName} · ${latinFont.styleName}',
          warning: missingLatinFont == null
              ? null
              : context.l10n.fontMissing(
                  missingLatinFont.label,
                  context.l10n.useJapaneseLyricsFont,
                ),
          onTap: () => _showFontLibraryPicker(latin: true),
        ),
        if (widget.onManageFonts != null) ...[
          _buildDivider(),
          _buildFontLibraryTile(),
        ],
        _buildDivider(),
        _buildSettingTile(
          icon: Icons.format_size,
          title: context.l10n.textStyle,
          subtitle: context.l10n.textStyleSummary(
            _fontSize.toInt(),
            _letterSpacingLabel(_letterSpacingStep),
            _outlineWidth.toInt(),
          ),
          onTap: _showTypographySettingsDialog,
        ),
        _buildDivider(),
        _buildSwitchSetting(
          icon: Icons.format_bold,
          title: context.l10n.bold,
          value: _isBold,
          onChanged: (value) => setState(() => _isBold = value),
        ),
        _buildDivider(),
        _buildSliderSetting(
          icon: Icons.blur_on,
          title: context.l10n.blur,
          valueLabel: '$_blurLevel',
          value: _blurLevel.toDouble(),
          min: 0,
          max: 2,
          divisions: 2,
          onChanged: (value) => setState(() => _blurLevel = value.toInt()),
        ),
      ],
    );
  }

  Widget _buildLayoutSection() {
    return _buildSection(
      title: context.l10n.screenSettings,
      children: [
        _buildResolutionPicker(),
        _buildDivider(),
        _buildPagingPicker(),
        if (_pagingMode == AssPagingMode.emptyLineDelimited) ...[
          _buildDivider(),
          _buildSettingTile(
            icon: Icons.format_align_left,
            title: context.l10n.lineAlignmentSettings,
            subtitle: context.l10n.lineAlignmentSettingsDescription,
            onTap: _showLineAlignmentSettings,
          ),
        ],
        _buildDivider(),
        _buildSliderSetting(
          icon: Icons.width_normal_outlined,
          title: context.l10n.horizontalMargin,
          valueLabel: '$_horizontalMargin px',
          value: _horizontalMargin.toDouble(),
          min: 0,
          max: 300,
          divisions: 60,
          onChanged: (value) =>
              setState(() => _horizontalMargin = value.toInt()),
        ),
      ],
    );
  }

  Widget _buildEffectSection() {
    return _buildSection(
      title: context.l10n.effectSettings,
      children: [
        _buildSwitchSetting(
          icon: Icons.gradient,
          title: context.l10n.fadeLyricLines,
          value: _pageState._fadeLyricLines,
          onChanged: (value) =>
              setState(() => _pageState._fadeLyricLines = value),
        ),
        _buildDivider(),
        _buildSliderSetting(
          icon: Icons.timer_outlined,
          title: context.l10n.interludeCountdown,
          valueLabel: context.l10n.secondsValue(_interludeThreshold.toInt()),
          value: _interludeThreshold,
          min: 5,
          max: 60,
          divisions: 55,
          onChanged: (value) => setState(() => _interludeThreshold = value),
        ),
      ],
    );
  }

  /// Texts such as the title and the artist, apart from the lyrics.
  Widget _buildSongInfoSection() {
    final items = _pageState._songInfo;
    return _buildSection(
      title: context.l10n.songInfo,
      children: [
        _buildSwitchSetting(
          icon: Icons.info_outline,
          title: context.l10n.showSongInfo,
          value: _pageState._showSongInfo,
          onChanged: (value) =>
              setState(() => _pageState._showSongInfo = value),
        ),
        if (_pageState._showSongInfo) ...[
          for (final (index, item) in items.indexed) ...[
            _buildDivider(),
            _buildSettingTile(
              icon: Icons.title,
              title: item.text.split('\n').join(' '),
              subtitle: _songInfoSummary(item),
              warning: item.missingFont == null
                  ? null
                  : context.l10n.fontMissing(
                      item.missingFont!.label,
                      context.l10n.sameFontAsLyrics,
                    ),
              trailing: IconButton(
                onPressed: () => setState(() => items.removeAt(index)),
                icon: const Icon(Icons.delete_outline),
                tooltip: context.l10n.delete,
              ),
              onTap: () => _editSongInfo(index),
            ),
          ],
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: FilledButton.tonalIcon(
              onPressed: () => _editSongInfo(null),
              icon: const Icon(Icons.add),
              label: Text(context.l10n.addSongInfo),
            ),
          ),
        ],
      ],
    );
  }

  String _songInfoSummary(SongInfoItem item) {
    final l10n = context.l10n;
    final start = item.start;
    final end = item.end;
    final time = start == null && end == null
        ? l10n.songInfoAlways
        : '${start == null ? l10n.songInfoFromStart : LyricTimeTag.formatDuration(start)}'
              ' 〜 '
              '${end == null ? l10n.songInfoUntilEnd : LyricTimeTag.formatDuration(end)}';
    return '${_songInfoPositionLabel(l10n, item.position)} · $time';
  }

  /// Edits an item, or a new one if [index] is null.
  Future<void> _editSongInfo(int? index) async {
    _commitSingerNames();
    final items = _pageState._songInfo;
    // Most items look alike, so a new one takes after the last.
    final initial = index != null
        ? items[index].copy()
        : items.isEmpty
        ? SongInfoItem()
        : (items.last.copy()..text = '');
    final others = [
      for (final (at, item) in items.indexed)
        if (at != index) item,
    ];
    final result = await showDialog<SongInfoItem>(
      context: context,
      builder: (context) => _SongInfoDialog(
        item: initial,
        isNew: index == null,
        // In the order of the page, which decides who moves for whom.
        arrange: (edited) =>
            [...others]..insert(index ?? others.length, edited),
        previewSettings: (items) => _getCurrentSettings(songInfo: items),
        chooseFont: _chooseSongInfoFont,
        buildColorRow: (label, value, onChanged) =>
            _buildSingerDialogColorSetting(
              label: label,
              value: value,
              setDialogState: (change) => change(),
              onChanged: onChanged,
            ),
      ),
    );
    if (result == null || !mounted) return;
    setState(() {
      if (index == null) {
        items.add(result);
      } else {
        items[index] = result;
      }
    });
  }

  /// Null when nothing was chosen; a null font is that of the lyrics.
  Future<({FontFaceSelection? font})?> _chooseSongInfoFont(
    FontFaceSelection? current,
  ) async {
    final choice = await _pickFont(
      title: context.l10n.chooseFont,
      selected: current,
      inheritLabel: context.l10n.sameFontAsLyrics,
    );
    return choice == null ? null : (font: choice.selection);
  }

  /// How singers are marked besides their colors.
  Widget _buildSingerSection() {
    return _buildSection(
      title: context.l10n.singerSettings,
      children: [
        _buildSingerIconTile(),
        _buildDivider(),
        _buildSingerIconLibraryTile(),
        _buildDivider(),
        _buildSwitchSetting(
          icon: Icons.label_outline,
          title: context.l10n.showLinePrefix,
          value: _showSingerPrefixesInAss,
          onChanged: (value) =>
              setState(() => _showSingerPrefixesInAss = value),
        ),
      ],
    );
  }

  Widget _buildSingerIconTile() => ListenableBuilder(
    // The active presets change with every letter typed into a name.
    listenable: Listenable.merge([
      widget.avatarLibrary,
      widget.colorPresetLibrary,
    ]),
    builder: (context, _) {
      final icons = _pageState._singerIcons;
      final singers = _singersOf([
        for (final singer in _singerColorsForMatching()) singer.prefix,
      ]);
      final count = singers
          .where((singer) => icons.iconOf(singer, widget.avatarLibrary) != null)
          .length;
      final missing = _pageState.missingIcons(widget.avatarLibrary);
      return _buildSettingTile(
        icon: Icons.account_circle_outlined,
        title: context.l10n.singerIconSection,
        subtitle: icons.isShown
            ? context.l10n.singerIconsShown(count, singers.length)
            : context.l10n.singerIconsHidden,
        warning: missing.isEmpty
            ? null
            : context.l10n.singerIconsMissing(missing.join(', ')),
        onTap: _showSingerIconSheet,
      );
    },
  );

  Widget _buildSingerIconLibraryTile() => ListenableBuilder(
    listenable: widget.avatarLibrary,
    builder: (context, _) {
      final count = widget.avatarLibrary.assets.length;
      return _buildSettingTile(
        icon: Icons.photo_library_outlined,
        title: context.l10n.singerIconLibrary,
        subtitle: count == 0
            ? context.l10n.libraryIsEmpty
            : context.l10n.libraryItemCount(count),
        onTap: _openSingerIconLibrary,
      );
    },
  );

  Widget _buildFontLibraryTile() => ListenableBuilder(
    listenable: widget.fontLibrary,
    builder: (context, _) {
      final count = widget.fontLibrary.assets.length;
      return _buildSettingTile(
        icon: Icons.folder_outlined,
        title: context.l10n.fontLibrary,
        subtitle: count == 0
            ? context.l10n.libraryIsEmpty
            : context.l10n.libraryItemCount(count),
        onTap: widget.onManageFonts,
      );
    },
  );

  void _openSingerIconLibrary() {
    _commitSingerNames();
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (context) =>
            SingerAvatarLibraryScreen(library: widget.avatarLibrary),
      ),
    );
  }

  Future<void> _showSingerIconSheet() async {
    _commitSingerNames();
    unawaited(widget.avatarLibrary.refresh());
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => _SingerIconSheet(
        bindings: _pageState._singerIcons,
        library: widget.avatarLibrary,
        names: [for (final singer in _singerColorsForMatching()) singer.prefix],
        onChanged: () {
          if (mounted) setState(() {});
        },
      ),
    );
  }

  Widget _buildSection({
    required String title,
    required List<Widget> children,
    EdgeInsetsGeometry contentPadding = const EdgeInsets.symmetric(vertical: 8),
  }) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: Text(
            title,
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w600,
              color: theme.colorScheme.primary,
            ),
          ),
        ),
        Card(
          elevation: 0,
          margin: EdgeInsets.zero,
          color: theme.colorScheme.surfaceContainerLow,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(_cardRadius),
          ),
          child: Padding(
            padding: contentPadding,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: children,
            ),
          ),
        ),
      ],
    );
  }

  /// A Material 3 list row. Rows with [onTap] and no other trailing widget
  /// get a chevron. [below] holds a control that needs the full row width.
  /// A [warning] takes the place of [subtitle].
  Widget _buildSettingTile({
    required IconData icon,
    required String title,
    String? subtitle,
    String? warning,
    Widget? trailing,
    VoidCallback? onTap,
    Widget? below,
  }) {
    final theme = Theme.of(context);
    final tile = ListTile(
      leading: warning == null
          ? Icon(icon)
          : Icon(Icons.warning_amber_rounded, color: theme.colorScheme.error),
      title: Text(title),
      subtitle: warning != null
          ? Text(warning, style: TextStyle(color: theme.colorScheme.error))
          : subtitle == null
          ? null
          : Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing:
          trailing ??
          (onTap == null
              ? null
              : Icon(
                  Icons.chevron_right,
                  color: theme.colorScheme.onSurfaceVariant,
                )),
      onTap: onTap,
    );
    if (below == null) return tile;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        tile,
        Padding(
          padding: const EdgeInsets.fromLTRB(
            _rowTextInset,
            0,
            _rowEndInset,
            12,
          ),
          child: below,
        ),
      ],
    );
  }

  Widget _buildPagingPicker() {
    return _buildSettingTile(
      icon: Icons.view_agenda_outlined,
      title: context.l10n.subtitleLayout,
      below: DropdownMenu<AssPagingMode>(
        initialSelection: _pagingMode,
        expandedInsets: EdgeInsets.zero,
        requestFocusOnTap: false,
        enableSearch: false,
        inputDecorationTheme: _fieldDecorationTheme,
        dropdownMenuEntries: [
          DropdownMenuEntry(
            value: AssPagingMode.auto2Lines,
            label: context.l10n.alternatingTwoLines,
          ),
          DropdownMenuEntry(
            value: AssPagingMode.emptyLineDelimited,
            label: context.l10n.paragraphsByBlankLine,
          ),
        ],
        onSelected: (value) {
          if (value != null) setState(() => _pagingMode = value);
        },
      ),
    );
  }

  Future<void> _showLineAlignmentSettings() async {
    final result = await showDialog<_LineAlignmentSettingsValue>(
      context: context,
      builder: (context) => _LineAlignmentSettingsDialog(
        initialValue: _LineAlignmentSettingsValue(
          twoLines: _twoLineAlignments,
          threeLines: _threeLineAlignments,
          fourLines: _fourLineAlignments,
        ),
      ),
    );
    if (result == null || !mounted) return;
    setState(() {
      _twoLineAlignments = result.twoLines;
      _threeLineAlignments = result.threeLines;
      _fourLineAlignments = result.fourLines;
    });
  }

  Widget _buildResolutionPicker() {
    final width = (_resolutionHeight * 16 / 9).round().toString();
    if (_widthController.text != width) _widthController.text = width;
    return _buildSettingTile(
      icon: Icons.aspect_ratio,
      title: context.l10n.outputResolution,
      trailing: _baselineResolutionHeight == null
          ? null
          : IconButton(
              onPressed: () {
                _resolutionController.text = _baselineResolutionHeight!
                    .toString();
              },
              icon: const Icon(Icons.restore),
              tooltip: context.l10n.resetSourceResolution,
            ),
      below: LayoutBuilder(
        builder: (context, constraints) {
          final heightField = DropdownMenu<int>(
            controller: _resolutionController,
            label: Text(context.l10n.heightPixels),
            expandedInsets: EdgeInsets.zero,
            inputDecorationTheme: _fieldDecorationTheme,
            dropdownMenuEntries: const [
              DropdownMenuEntry(value: 720, label: '720'),
              DropdownMenuEntry(value: 1080, label: '1080'),
              DropdownMenuEntry(value: 1440, label: '1440'),
              DropdownMenuEntry(value: 2160, label: '2160'),
            ],
            onSelected: (value) {
              if (value != null) {
                _resolutionController.text = value.toString();
              }
            },
          );
          final widthField = TextField(
            readOnly: true,
            controller: _widthController,
            decoration: InputDecoration(
              labelText: context.l10n.widthPixels,
            ).applyDefaults(_fieldDecorationTheme),
          );
          if (constraints.maxWidth < 320) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [heightField, const SizedBox(height: 12), widthField],
            );
          }
          return Row(
            children: [
              Expanded(child: heightField),
              const SizedBox(width: 12),
              Expanded(child: widthField),
            ],
          );
        },
      ),
    );
  }

  Widget _buildSliderSetting({
    required IconData icon,
    required String title,
    required String valueLabel,
    required double value,
    required double min,
    required double max,
    required int divisions,
    required ValueChanged<double> onChanged,
  }) {
    final theme = Theme.of(context);
    return _buildSettingTile(
      icon: icon,
      title: title,
      trailing: Text(
        valueLabel,
        style: theme.textTheme.labelLarge?.copyWith(
          color: theme.colorScheme.primary,
        ),
      ),
      below: OverlayPortalSemanticsBoundary(
        child: Slider(
          value: value,
          min: min,
          max: max,
          divisions: divisions,
          label: valueLabel,
          padding: const EdgeInsets.symmetric(vertical: 8),
          onChanged: onChanged,
        ),
      ),
    );
  }

  Widget _buildSwitchSetting({
    required IconData icon,
    required String title,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    return SwitchListTile(
      secondary: Icon(icon),
      title: Text(title),
      value: value,
      onChanged: onChanged,
    );
  }

  /// Inset to the row text so dividers group rows rather than slice the card.
  Widget _buildDivider() {
    return Divider(
      height: 1,
      indent: _rowTextInset,
      endIndent: _rowEndInset,
      color: Theme.of(
        context,
      ).colorScheme.outlineVariant.withValues(alpha: 0.5),
    );
  }

  /// Names of the default row and the singer rows as the lyrics know them.
  /// Typing changes a name letter by letter; the lyrics follow only once it
  /// is complete.
  List<String> _committedNames = const [];

  List<String> get _currentNames => [
    _pageState._defaultColorName ?? '',
    for (final singer in _singerColors) singer.prefix,
  ];

  void _resetCommittedNames() => _committedNames = _currentNames;

  /// Applies finished name changes to the rows of several singers, to the
  /// lyrics and to the choice of icons. Returns whether there were any.
  bool _commitSingerNames({bool isDisposing = false}) {
    // The rows of a project just opened are not renamed ones.
    if (_projectRevision != _pageState.projectRevision) return false;
    final before = _committedNames;
    final current = _currentNames;
    if (before.length != current.length) {
      _resetCommittedNames();
      return false;
    }
    final plan = SingerNames.planRenames(before, current);

    var rowsChanged = false;
    for (var index = 0; index < current.length; index++) {
      if (plan.names[index] == current[index]) continue;
      rowsChanged = true;
      if (index == 0) {
        _pageState._defaultColorName = plan.names[index];
        if (!isDisposing) _defaultColorNameController.text = plan.names[index];
      } else {
        _singerColors[index - 1].prefix = plan.names[index];
        if (!isDisposing) {
          _singerControllers[index - 1].text = plan.names[index];
        }
      }
    }
    _committedNames = [
      for (var index = 0; index < current.length; index++)
        // A name being retyped from scratch still belongs to the old marker.
        plan.names[index].trim().isEmpty ? before[index] : plan.names[index],
    ];
    if (plan.markers.isEmpty) return false;
    _pageState._singerIcons.renameSingers(
      plan.markers,
      _currentNames,
      widget.avatarLibrary,
    );

    final library = widget.colorPresetLibrary;
    final presets = _pageState.activeColorPresets;
    final onSingersRenamed = widget.onSingersRenamed;
    final markers = [
      for (final name in before)
        if (name.trim().isNotEmpty) name.trim(),
    ];
    void notify() {
      if (rowsChanged) library.setActivePresets(presets);
      onSingersRenamed?.call(plan.markers, markers);
    }

    if (isDisposing) {
      // Other widgets cannot rebuild while this one is being removed.
      scheduleMicrotask(notify);
    } else {
      setState(() {});
      notify();
    }
    return true;
  }

  void _addSingerColor() {
    _commitSingerNames();
    setState(() {
      _singerColors.add(
        SingerColorInfo(
          prefix: '',
          sungTextColor: _sungTextColor,
          sungOutlineColor: _sungOutlineColor,
          sungDecorationColor: _sungDecorationColor,
          unsungTextColor: _unsungTextColor,
          unsungOutlineColor: _unsungOutlineColor,
          unsungDecorationColor: _unsungDecorationColor,
        ),
      );
      _singerControllers.add(TextEditingController(text: ''));
    });
    _resetCommittedNames();
    _publishActiveColorPresets();
  }

  void _deleteDefaultColor() {
    if (_singerColors.isEmpty) return;
    _commitSingerNames();
    setState(() {
      final promoted = _singerColors.removeAt(0);
      _pageState._defaultColorName = promoted.prefix.trim().isEmpty
          ? null
          : promoted.prefix;
      _defaultColorNameController.text = promoted.prefix;
      _setDefaultColors(promoted);
      _singerControllers.removeAt(0).dispose();
    });
    _resetCommittedNames();
    _publishActiveColorPresets();
  }

  String get _defaultColorName =>
      _pageState._defaultColorName ?? context.l10n.defaultColors;

  void _setDefaultColors(SingerColorInfo colors) {
    _defaultColorPreset = colors.preset;
    _sungTextColor = colors.sungTextColor;
    _sungOutlineColor = colors.sungOutlineColor;
    _sungDecorationColor = colors.sungDecorationColor;
    _unsungTextColor = colors.unsungTextColor;
    _unsungOutlineColor = colors.unsungOutlineColor;
    _unsungDecorationColor = colors.unsungDecorationColor;
  }

  SingerColorInfo _currentDefaultColors(String name) =>
      _pageState._defaultColors(name);

  List<SingerColorInfo> _singerColorsForMatching() =>
      _pageState._singerColorsForMatching();

  String _serializeCurrentSingerColors() {
    final header = <String>[
      context.l10n.singerName,
      context.l10n.sungTextColor,
      context.l10n.sungOutlineColor,
      context.l10n.sungDecorationColor,
      context.l10n.unsungTextColor,
      context.l10n.unsungOutlineColor,
      context.l10n.unsungDecorationColor,
    ];
    final rows = [
      _currentDefaultColors(_defaultColorName),
      ..._singerColors,
    ].map((singer) => _colorMarkdownRow(singer, singer.prefix.trim()));
    return [
      '| ${header.join(' | ')} |',
      '| ${List.filled(header.length, '---').join(' | ')} |',
      ...rows,
    ].join('\n');
  }

  String _colorMarkdownName(String name) =>
      name.replaceAll('|', '｜').replaceAll(RegExp(r'[\r\n]+'), ' ');

  String _colorMarkdownRow(SingerColorInfo singer, String name) {
    final safeName = _colorMarkdownName(name);
    final fields = _colorPresetFromSinger(safeName, singer).toMarkdownFields();
    return '| ${fields.join(' | ')} |';
  }

  Future<void> _showCurrentSingerColorMarkdownDialog() async {
    _commitSingerNames();
    final result = await showDialog<_SingerColorImportParseResult>(
      context: context,
      builder: (context) => _SingerColorImportDialog(
        initialText: _serializeCurrentSingerColors(),
        title: context.l10n.currentSingerColorMarkdown,
        titleIcon: Icons.code,
        confirmLabel: context.l10n.apply,
        requireAllRowsValid: true,
        defaultColorsName: _colorMarkdownName(_defaultColorName.trim()).trim(),
      ),
    );
    if (result == null || !mounted) return;

    final before = _committedNames;
    for (final controller in _singerControllers) {
      controller.dispose();
    }
    setState(() {
      final defaultColors = result.defaultColors;
      if (defaultColors != null) {
        _setDefaultColors(defaultColors);
      }
      _singerColors
        ..clear()
        ..addAll(result.singers);
      _singerControllers
        ..clear()
        ..addAll(
          result.singers.map(
            (singer) => TextEditingController(text: singer.prefix),
          ),
        );
    });
    // With as many rows as before, a different name in the same place is a
    // renamed singer. Names that only moved are recognized as such.
    if (before.length == _currentNames.length) {
      _commitSingerNames();
    } else {
      _resetCommittedNames();
    }
    _publishActiveColorPresets();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          context.l10n.currentSingerColorMarkdownApplied(result.singers.length),
        ),
      ),
    );
  }

  Future<void> _showSavedColorPresetsDialog() async {
    try {
      await widget.colorPresetLibrary.load();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(context.l10n.operationFailed(error))),
        );
      }
      return;
    }
    if (!mounted) return;

    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (pageContext) => SavedColorPresetsScreen(
          library: widget.colorPresetLibrary,
          onAdd: _addSavedColorPresetToCurrent,
          onEdit: _editSavedColorPreset,
          onRename: _renameSavedColorPreset,
          onDelete: _deleteSavedColorPreset,
          onImport: _showSavedColorPresetImportDialog,
          onImportN3: _showSavedColorPresetN3ImportDialog,
        ),
      ),
    );
  }

  Future<void> _addSavedColorPresetToCurrent(ColorPresetAsset preset) async {
    final key = preset.name.trim();
    final matchingIndexes = <int>[
      for (var index = 0; index < _singerColors.length; index++)
        if (_singerColors[index].prefix.trim() == key) index,
    ];
    if (matchingIndexes.isNotEmpty) {
      final replace =
          await showDialog<bool>(
            context: context,
            builder: (dialogContext) => AlertDialog(
              title: Text(context.l10n.replaceCurrentSingerColorTitle),
              content: Text(
                context.l10n.replaceCurrentSingerColorQuestion(preset.name),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext, false),
                  child: Text(context.l10n.cancel),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(dialogContext, true),
                  child: Text(context.l10n.replace),
                ),
              ],
            ),
          ) ??
          false;
      if (!replace || !mounted) return;
    }

    final singer = _singerFromColorPreset(preset);
    _commitSingerNames();
    setState(() {
      if (matchingIndexes.isEmpty) {
        _singerColors.add(singer);
        _singerControllers.add(TextEditingController(text: singer.prefix));
      } else {
        for (final index in matchingIndexes) {
          _singerColors[index] = singer.copy();
          _singerControllers[index].text = singer.prefix;
        }
      }
    });
    if (matchingIndexes.isEmpty) {
      _resetCommittedNames();
    } else {
      _commitSingerNames();
    }
    _publishActiveColorPresets();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          matchingIndexes.isEmpty
              ? context.l10n.colorPresetAddedToCurrent(preset.name)
              : context.l10n.currentSingerColorReplaced(preset.name),
        ),
      ),
    );
  }

  Future<bool> _renameSavedColorPreset(
    ColorPresetAsset preset,
    String newName,
  ) async {
    final name = newName.trim();
    if (name == preset.name) return true;
    final validation = widget.colorPresetLibrary.validateName(name);
    if (validation != null) {
      if (!mounted) return false;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            validation == 'empty'
                ? context.l10n.colorPresetNameRequired
                : context.l10n.colorPresetNameInvalid,
          ),
        ),
      );
      return false;
    }
    try {
      await widget.colorPresetLibrary.rename(preset, name);
      if (!mounted) return true;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.l10n.colorPresetRenamed(name))),
      );
      return true;
    } catch (error) {
      if (!mounted) return false;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.l10n.operationFailed(error))),
      );
      return false;
    }
  }

  Future<void> _editSavedColorPreset(ColorPresetAsset preset) async {
    final result = await _showColorSettingsDialog(
      edited: _singerFromColorPreset(preset),
      title: context.l10n.singerColorsTitle(preset.name),
      fillPrefixFromPreset: false,
      allowSavePreset: false,
    );
    if (result == null || !mounted) return;
    try {
      final saved = await widget.colorPresetLibrary.save(
        _colorPresetFromSinger(preset.name, result),
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.l10n.colorPresetSaved(saved.name))),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.l10n.operationFailed(error))),
      );
    }
  }

  Future<void> _deleteSavedColorPreset(ColorPresetAsset preset) async {
    final confirmed =
        await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: Text(context.l10n.deleteColorPreset),
            content: Text(context.l10n.deleteColorPresetQuestion(preset.name)),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: Text(context.l10n.cancel),
              ),
              // Destructive confirmation: the error role marks it as such.
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: Theme.of(dialogContext).colorScheme.error,
                  foregroundColor: Theme.of(dialogContext).colorScheme.onError,
                ),
                onPressed: () => Navigator.pop(dialogContext, true),
                child: Text(context.l10n.delete),
              ),
            ],
          ),
        ) ??
        false;
    if (!confirmed || !mounted) return;
    try {
      await widget.colorPresetLibrary.delete(preset);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.l10n.colorPresetDeleted(preset.name))),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.l10n.operationFailed(error))),
      );
    }
  }

  Future<void> _showSavedColorPresetN3ImportDialog() async {
    try {
      final picked = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['n3proj'],
        withData: true,
      );
      if (picked == null || !mounted) return;
      final file = picked.files.single;
      final bytes =
          file.bytes ??
          (file.path == null ? null : await File(file.path!).readAsBytes());
      if (bytes == null) {
        throw const FileSystemException('Unable to read the selected file.');
      }
      final presets = N3ColorImportService().importBytes(bytes);
      if (!mounted) return;
      const header = ColorPresetLibraryService.markdownHeader;
      final rows = presets.map((preset) {
        final fields = preset.toMarkdownFields();
        fields[0] = fields[0]
            .replaceAll('|', '｜')
            .replaceAll(RegExp(r'[\r\n]+'), ' ');
        return '| ${fields.join(' | ')} |';
      });
      final markdown = [
        '| ${header.join(' | ')} |',
        '| ${List.filled(header.length, '---').join(' | ')} |',
        ...rows,
      ].join('\n');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(context.l10n.n3ColorImportLoaded(presets.length)),
        ),
      );
      await _showSavedColorPresetImportDialog(initialText: markdown);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.l10n.n3ColorImportFailed(error))),
      );
    }
  }

  Future<void> _showSavedColorPresetImportDialog({String? initialText}) async {
    final savedMarkdown =
        initialText ?? await widget.colorPresetLibrary.readMarkdown();
    if (!mounted) return;
    final result = await showDialog<_SingerColorImportParseResult>(
      context: context,
      builder: (context) => _SingerColorImportDialog(
        initialText: savedMarkdown.trim().isEmpty
            ? context.l10n.singerColorExample
            : savedMarkdown,
      ),
    );
    if (result == null || !mounted) return;

    final existingNames = widget.colorPresetLibrary.presets
        .map((preset) => preset.name.trim())
        .toSet();
    var updatedCount = 0;
    var addedCount = 0;
    final presets = result.singers
        .map((singer) {
          final name = singer.prefix.trim();
          if (existingNames.contains(name)) {
            updatedCount++;
          } else {
            addedCount++;
            existingNames.add(name);
          }
          return _colorPresetFromSinger(name, singer);
        })
        .toList(growable: false);

    try {
      await widget.colorPresetLibrary.saveAll(presets);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.l10n.operationFailed(error))),
      );
      return;
    }
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          result.duplicateCount > 0
              ? context.l10n.singerColorImportCompletedWithDuplicates(
                  updatedCount,
                  addedCount,
                  result.errors.length,
                  result.duplicateCount,
                )
              : context.l10n.singerColorImportCompleted(
                  updatedCount,
                  addedCount,
                  result.errors.length,
                ),
        ),
      ),
    );
  }

  String _singerPresetLabel(SingerColorPreset preset) {
    return switch (preset) {
      SingerColorPreset.none => context.l10n.noPreset,
      SingerColorPreset.blue => context.l10n.blueColors,
      SingerColorPreset.standard => context.l10n.standardColors,
      SingerColorPreset.chorus => context.l10n.chorusColors,
      SingerColorPreset.blue2 => context.l10n.blueColors2,
      SingerColorPreset.purple => context.l10n.purple,
      SingerColorPreset.bluePurple => context.l10n.bluePurple,
      SingerColorPreset.ciel => 'CIEL',
      SingerColorPreset.sooda => 'Sooda',
      SingerColorPreset.kusou => context.l10n.kusou,
      SingerColorPreset.lachenalia => 'ラケナリア',
    };
  }

  void _applySingerPreset(SingerColorInfo singer, SingerColorPreset preset) {
    singer.preset = preset;
    final palette = _singerColorPresets[preset];
    if (palette == null) return;

    singer.sungTextColor = palette.sungTextColor;
    singer.sungOutlineColor = palette.sungOutlineColor;
    singer.sungDecorationColor = palette.sungDecorationColor;
    singer.unsungTextColor = palette.unsungTextColor;
    singer.unsungOutlineColor = palette.unsungOutlineColor;
    singer.unsungDecorationColor = palette.unsungDecorationColor;
  }

  SingerColorInfo _singerFromColorPreset(ColorPresetAsset preset) {
    return SingerColorInfo(
      prefix: preset.name,
      preset: SingerColorPreset.none,
      sungTextColor: _fromPresetValue(preset.sungTextColor),
      sungOutlineColor: _fromPresetValue(preset.sungOutlineColor),
      sungDecorationColor: _fromPresetValue(preset.sungDecorationColor),
      unsungTextColor: _fromPresetValue(preset.unsungTextColor),
      unsungOutlineColor: _fromPresetValue(preset.unsungOutlineColor),
      unsungDecorationColor: _fromPresetValue(preset.unsungDecorationColor),
    );
  }

  void _publishActiveColorPresets() =>
      widget.colorPresetLibrary.setActivePresets(_pageState.activeColorPresets);

  Future<String?> _showColorPresetNameDialog({
    String? title,
    String initialName = '',
  }) {
    final controller = TextEditingController(text: initialName);
    String? errorText;
    return showDialog<String>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(title ?? context.l10n.saveColorPreset),
          content: TextField(
            controller: controller,
            autofocus: true,
            maxLength: 80,
            decoration: InputDecoration(
              labelText: context.l10n.colorPresetName,
              errorText: errorText,
            ).applyDefaults(_fieldDecorationTheme),
            onSubmitted: (_) {},
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: Text(context.l10n.cancel),
            ),
            FilledButton(
              onPressed: () {
                final name = controller.text.trim();
                final validation = widget.colorPresetLibrary.validateName(name);
                if (validation != null) {
                  setDialogState(() {
                    errorText = validation == 'empty'
                        ? context.l10n.colorPresetNameRequired
                        : context.l10n.colorPresetNameInvalid;
                  });
                  return;
                }
                Navigator.pop(dialogContext, name);
              },
              child: Text(context.l10n.confirm),
            ),
          ],
        ),
      ),
    ).whenComplete(controller.dispose);
  }

  Future<ColorPresetAsset?> _saveCurrentColorPreset(
    SingerColorInfo singer,
  ) async {
    final name = await _showColorPresetNameDialog(
      initialName: singer.prefix.trim(),
    );
    if (name == null || !mounted) return null;
    try {
      final saved = await widget.colorPresetLibrary.save(
        _colorPresetFromSinger(name, singer),
      );
      if (!mounted) return null;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.l10n.colorPresetSaved(saved.name))),
      );
      return saved;
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(context.l10n.operationFailed(error))),
        );
      }
      return null;
    }
  }

  Future<void> _showDefaultColorSettings() async {
    final result = await _showColorSettingsDialog(
      edited: _currentDefaultColors(_defaultColorName),
      title: _defaultColorName,
      fillPrefixFromPreset: false,
    );
    if (result != null && mounted) {
      setState(() => _setDefaultColors(result));
      _publishActiveColorPresets();
    }
  }

  Future<void> _showSingerColorSettings(int index) async {
    final result = await _showColorSettingsDialog(
      edited: _singerColors[index].copy(),
      title: context.l10n.singerColorsTitle(_singerColors[index].prefix),
      fillPrefixFromPreset: true,
    );
    if (result != null && mounted) {
      setState(() {
        _singerColors[index] = result;
        _singerControllers[index].text = result.prefix;
      });
      _commitSingerNames();
      _publishActiveColorPresets();
    }
  }

  Future<SingerColorInfo?> _showColorSettingsDialog({
    required SingerColorInfo edited,
    required String title,
    required bool fillPrefixFromPreset,
    bool allowSavePreset = true,
  }) {
    return showDialog<SingerColorInfo>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            final theme = Theme.of(context);
            final sectionLabelStyle = theme.textTheme.titleSmall?.copyWith(
              color: theme.colorScheme.primary,
            );
            return AlertDialog(
              title: Text(title),
              content: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: SizedBox(
                  width: double.maxFinite,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxHeight: MediaQuery.sizeOf(context).height * 0.72,
                    ),
                    child: SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            context.l10n.colorPreset,
                            style: sectionLabelStyle,
                          ),
                          const SizedBox(height: 8),
                          DropdownButtonFormField<SingerColorPreset>(
                            key: ValueKey(edited.preset),
                            initialValue: edited.preset,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              contentPadding: EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 12,
                              ),
                            ).applyDefaults(_fieldDecorationTheme),
                            items: [
                              for (final preset in SingerColorPreset.values)
                                DropdownMenuItem(
                                  value: preset,
                                  child: Text(
                                    _singerPresetLabel(preset),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                            ],
                            onChanged: (preset) {
                              if (preset == null) return;
                              setDialogState(
                                () => _applySingerPreset(edited, preset),
                              );
                            },
                          ),
                          const SizedBox(height: 20),
                          Text(context.l10n.sample, style: sectionLabelStyle),
                          const SizedBox(height: 8),
                          Container(
                            width: double.infinity,
                            height: 110,
                            decoration: BoxDecoration(
                              color: const Color(0xFF101218),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: theme.colorScheme.outlineVariant,
                              ),
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: CustomPaint(
                              painter: _AssStyleSamplePainter(
                                colors: edited,
                                fontFamily: _previewFontFamily ?? 'KosugiMaru',
                                isBold: _isBold,
                                assFontSize: _fontSize,
                                baseOutlineWidth: _resolvedFontOutlineWidth,
                                decorationWidth: _outlineWidth,
                                blurLevel: _blurLevel,
                              ),
                            ),
                          ),
                          const SizedBox(height: 24),
                          Text(
                            context.l10n.sungColors,
                            style: sectionLabelStyle,
                          ),
                          const SizedBox(height: 8),
                          _buildSingerDialogColorSetting(
                            label: context.l10n.textColor,
                            value: edited.sungTextColor,
                            setDialogState: setDialogState,
                            onChanged: (value) {
                              edited.sungTextColor = value;
                              edited.preset = SingerColorPreset.none;
                            },
                          ),
                          _buildSingerDialogColorSetting(
                            label: context.l10n.outlineColor,
                            value: edited.sungOutlineColor,
                            setDialogState: setDialogState,
                            onChanged: (value) {
                              edited.sungOutlineColor = value;
                              edited.preset = SingerColorPreset.none;
                            },
                          ),
                          _buildSingerDialogColorSetting(
                            label: context.l10n.decorationColor,
                            value: edited.sungDecorationColor,
                            setDialogState: setDialogState,
                            onChanged: (value) {
                              edited.sungDecorationColor = value;
                              edited.preset = SingerColorPreset.none;
                            },
                          ),
                          const SizedBox(height: 16),
                          Text(
                            context.l10n.unsungColors,
                            style: sectionLabelStyle,
                          ),
                          const SizedBox(height: 8),
                          _buildSingerDialogColorSetting(
                            label: context.l10n.textColor,
                            value: edited.unsungTextColor,
                            setDialogState: setDialogState,
                            onChanged: (value) {
                              edited.unsungTextColor = value;
                              edited.preset = SingerColorPreset.none;
                            },
                          ),
                          _buildSingerDialogColorSetting(
                            label: context.l10n.outlineColor,
                            value: edited.unsungOutlineColor,
                            setDialogState: setDialogState,
                            onChanged: (value) {
                              edited.unsungOutlineColor = value;
                              edited.preset = SingerColorPreset.none;
                            },
                          ),
                          _buildSingerDialogColorSetting(
                            label: context.l10n.decorationColor,
                            value: edited.unsungDecorationColor,
                            setDialogState: setDialogState,
                            onChanged: (value) {
                              edited.unsungDecorationColor = value;
                              edited.preset = SingerColorPreset.none;
                            },
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              actionsAlignment: MainAxisAlignment.spaceBetween,
              actions: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: context.l10n.copyColorCode,
                      onPressed: () async {
                        final prefix = edited.prefix.trim();
                        final row = _colorMarkdownRow(
                          edited,
                          prefix.isEmpty ? context.l10n.defaultColors : prefix,
                        );
                        await Clipboard.setData(ClipboardData(text: row));
                        if (!ctx.mounted) return;
                        ScaffoldMessenger.of(ctx).showSnackBar(
                          SnackBar(content: Text(ctx.l10n.copiedToClipboard)),
                        );
                      },
                      icon: const Icon(Icons.copy_outlined),
                    ),
                    if (allowSavePreset)
                      IconButton(
                        tooltip: context.l10n.saveColorPreset,
                        onPressed: () async {
                          final preset = await _saveCurrentColorPreset(edited);
                          if (preset == null || !ctx.mounted) return;
                          if (fillPrefixFromPreset &&
                              edited.prefix.trim().isEmpty) {
                            setDialogState(() => edited.prefix = preset.name);
                          }
                        },
                        icon: const Icon(Icons.save_outlined),
                      ),
                  ],
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextButton(
                      onPressed: () => Navigator.of(ctx).pop(),
                      child: Text(context.l10n.cancel),
                    ),
                    FilledButton(
                      onPressed: () => Navigator.of(ctx).pop(edited),
                      child: Text(context.l10n.apply),
                    ),
                  ],
                ),
              ],
            );
          },
        );
      },
    );
  }

  Widget _buildSingerDialogColorSetting({
    required String label,
    required AssColorValue value,
    required StateSetter setDialogState,
    required ValueChanged<AssColorValue> onChanged,
  }) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8.0),
      child: Material(
        color: theme.colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(12),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () async {
            final selected = await _showColorPicker(
              value,
              title: context.l10n.chooseItem(label),
            );
            if (selected != null) {
              setDialogState(() => onChanged(selected));
            }
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              children: [
                Expanded(child: Text(label, style: theme.textTheme.bodyLarge)),
                Container(
                  width: 24,
                  height: 24,
                  decoration: _colorValueDecoration(value, borderWidth: 1.5),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Color _representativeColor(AssColorValue value) {
    return Color.lerp(value.color0, value.color100, 0.5) ?? value.color0;
  }

  BoxDecoration _colorValueDecoration(
    AssColorValue value, {
    double borderWidth = 1,
  }) {
    final representative = _representativeColor(value);
    return BoxDecoration(
      color: value.isGradient ? null : value.color0,
      gradient: value.isGradient
          ? LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [value.color0, value.color100],
            )
          : null,
      shape: BoxShape.circle,
      border: Border.all(color: Colors.white, width: borderWidth),
      boxShadow: [
        BoxShadow(color: representative.withValues(alpha: 0.5), blurRadius: 8),
      ],
    );
  }

  Future<void> _showTypographySettingsDialog() async {
    _commitSingerNames();
    await widget.avatarLibrary.refresh();
    if (!mounted) return;
    final fontService = FontService();
    String fontSandboxDir;
    try {
      await fontService.prepareFontForRendering(
        fontFilePath: _customFontPath,
        faceIndex: _fontFaceIndex,
        latinFont: _pageState._latinFont,
      );
      fontSandboxDir = await fontService.getSandboxFontsDir();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(context.l10n.previewFontPreparationFailed(error)),
          ),
        );
      }
      return;
    }
    if (!mounted) return;

    final result = await showDialog<_TypographySettingsValue>(
      context: context,
      builder: (context) => _TypographySettingsDialog(
        initialValue: _TypographySettingsValue(
          fontSize: _fontSize,
          letterSpacingStep: _letterSpacingStep,
          decorationWidth: _outlineWidth,
          fontOutlineWidth: _fontOutlineWidth,
          rubyFontSize: _rubyFontSize,
          rubyOutlineWidth: _rubyOutlineWidth,
          rubyBaseGap: _rubyBaseGap,
          lineSpacing: _lineSpacing,
          lyricsBottomMargin: _lyricsBottomMargin,
          singerAvatarSize: _singerAvatarSize,
          singerAvatarGap: _singerAvatarGap,
        ),
        baseSettings: _getCurrentSettings(forStylePreview: true),
        fontSandboxDir: fontSandboxDir,
      ),
    );
    if (result == null || !mounted) return;

    _pageState.applyTypographySettings(
      TypographySettingsData(
        fontName: _fontName,
        customFontPath: _customFontPath,
        fontFaceIndex: _fontFaceIndex,
        fontDisplayName: _fontDisplayName,
        fontStyleName: _fontStyleName,
        latinFont: _pageState._latinFont,
        fontSize: result.fontSize,
        letterSpacingStep: result.letterSpacingStep,
        decorationWidth: result.decorationWidth,
        fontOutlineWidth: result.fontOutlineWidth,
        rubyFontSize: result.rubyFontSize,
        rubyOutlineWidth: result.rubyOutlineWidth,
        rubyBaseGap: result.rubyBaseGap,
        lineSpacing: result.lineSpacing,
        lyricsBottomMargin: result.lyricsBottomMargin,
        singerAvatarSize: result.singerAvatarSize,
        singerAvatarGap: result.singerAvatarGap,
      ),
    );
    setState(() {});
  }

  /// [forStylePreview] keeps the icons even when they are not shown, as the
  /// text style dialog has its own switch for them.
  AssExportSettings _getCurrentSettings({
    bool forStylePreview = false,
    List<SongInfoItem>? songInfo,
  }) {
    return AssExportSettings(
      fontName: _fontName,
      customFontPath: _customFontPath,
      fontFaceIndex: _fontFaceIndex,
      latinFont: _pageState._latinFont,
      fadeLyricLines: _pageState._fadeLyricLines,
      isBold: _isBold,
      singerColors: _singerColorsForMatching(),
      defaultSingerName: _pageState._defaultColorName,
      showSingerPrefixesInAss: _showSingerPrefixesInAss,
      sungTextColor: _sungTextColor,
      sungOutlineColor: _sungOutlineColor,
      sungDecorationColor: _sungDecorationColor,
      unsungTextColor: _unsungTextColor,
      unsungOutlineColor: _unsungOutlineColor,
      unsungDecorationColor: _unsungDecorationColor,
      fontSize: _fontSize.toInt(),
      letterSpacingEm: _letterSpacingEm,
      pagingMode: _pagingMode,
      twoLineAlignments: _twoLineAlignments,
      threeLineAlignments: _threeLineAlignments,
      fourLineAlignments: _fourLineAlignments,
      interludeThresholdSeconds: _interludeThreshold.toInt(),
      horizontalMargin: _horizontalMargin,
      outlineWidth: _outlineWidth.toInt(),
      fontOutlineWidth: _fontOutlineWidth?.toInt(),
      rubyFontSize: _rubyFontSize?.toInt(),
      rubyOutlineWidth: _rubyOutlineWidth?.toInt(),
      rubyBaseGap: _rubyBaseGap?.toInt(),
      lineSpacing: _lineSpacing?.toInt(),
      lyricsBottomMargin: _lyricsBottomMargin.toInt(),
      singerAvatarSize: _singerAvatarSize?.toInt(),
      singerAvatarGap: _singerAvatarGap.toInt(),
      singerAvatarPaths: _pageState._singerIcons.isShown || forStylePreview
          ? _pageState._singerIcons.paths(widget.avatarLibrary)
          : const {},
      blurLevel: _blurLevel,
      resolutionHeight: _resolutionHeight,
      songInfo:
          songInfo ??
          (_pageState._showSongInfo ? List.of(_pageState._songInfo) : const []),
    );
  }

  double get _automaticFontOutlineWidth => (_fontSize * 7 / 85).roundToDouble();

  double get _resolvedFontOutlineWidth =>
      _fontOutlineWidth ?? _automaticFontOutlineWidth;

  double? get _letterSpacingEm =>
      _letterSpacingStep == 0 ? null : (_letterSpacingStep - 21) / 100.0;

  String _letterSpacingLabel(int step) {
    if (step == 0) return context.l10n.automatic;
    return '${((step - 21) / 100.0).toStringAsFixed(2)} em';
  }

  bool _isVideo(String? path) {
    if (path == null) return false;
    final ext = path.split('.').last.toLowerCase();
    return kVideoExtensions.contains(ext);
  }

  void _showExportOptions() {
    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      builder: (ctx) {
        final isVideo = _isVideo(widget.mediaFilePath);
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildSheetHeader(ctx, ctx.l10n.export),
                _buildSheetOption(
                  ctx,
                  icon: Icons.description_outlined,
                  title: ctx.l10n.exportAssSubtitle,
                  subtitle: ctx.l10n.exportAssSubtitleDescription,
                  onTap: () {
                    Navigator.pop(ctx);
                    _executeExport(widget.onExport);
                  },
                ),
                _buildSheetOption(
                  ctx,
                  icon: Icons.movie_creation_outlined,
                  title: ctx.l10n.exportHardsubVideo,
                  subtitle: isVideo
                      ? ctx.l10n.exportHardsubVideoDescription
                      : ctx.l10n.exportHardsubVideoUnavailable,
                  onTap: isVideo && widget.onExportVideo != null
                      ? () {
                          Navigator.pop(ctx);
                          _executeExport(widget.onExportVideo!);
                        }
                      : null,
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// Title row shared by this page's bottom sheets.
  Widget _buildSheetHeader(
    BuildContext context,
    String title, {
    Widget? action,
  }) {
    return Padding(
      padding: EdgeInsets.fromLTRB(24, 0, action == null ? 24 : 12, 8),
      child: Row(
        children: [
          Expanded(
            child: Text(title, style: Theme.of(context).textTheme.titleLarge),
          ),
          ?action,
        ],
      ),
    );
  }

  /// A bottom-sheet menu item. Items sit inset from the sheet edge with a
  /// rounded shape, so the selected one reads as a tonal pill. A null
  /// [onTap] disables the item.
  Widget _buildSheetOption(
    BuildContext context, {
    required IconData icon,
    String? title,
    Widget? titleWidget,
    String? subtitle,
    bool selected = false,
    VoidCallback? onTap,
  }) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
      child: ListTile(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(_innerRadius),
        ),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16),
        selected: selected,
        selectedColor: colors.onSecondaryContainer,
        selectedTileColor: colors.secondaryContainer,
        enabled: onTap != null,
        leading: Icon(icon),
        title: titleWidget ?? Text(title ?? ''),
        subtitle: subtitle == null
            ? null
            : Text(subtitle, maxLines: 2, overflow: TextOverflow.ellipsis),
        trailing: selected ? const Icon(Icons.check) : null,
        onTap: onTap,
      ),
    );
  }

  Future<void> _executeExport(
    Future<void> Function(AssExportSettings) exportFunc,
  ) async {
    _commitSingerNames();
    setState(() {
      _isExporting = true;
    });

    try {
      await widget.avatarLibrary.refresh();
      if (!mounted) return;
      final settings = _getCurrentSettings();
      await exportFunc(settings);
    } finally {
      if (mounted) {
        setState(() {
          _isExporting = false;
        });
      }
    }
  }

  Future<void> _previewAss() async {
    if (widget.mediaFilePath == null || widget.document == null) return;
    // A second tap while the subtitles and fonts are prepared would open the
    // preview twice.
    if (_isOpeningPreview) return;
    final isRenamed = _commitSingerNames();
    setState(() => _isOpeningPreview = true);

    File tempFile;
    String fontSandboxDir;
    var needsBars = false;
    try {
      // The renamed lyrics arrive with the next frame.
      if (isRenamed) await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
      await widget.avatarLibrary.refresh();
      if (!mounted) return;
      final settings = _getCurrentSettings();

      final assContent = await AssExporter.generateAss(
        widget.document!,
        settings,
      );

      final tempDir = await getTemporaryDirectory();
      tempFile = File('${tempDir.path}/preview_temp.ass');
      await tempFile.writeAsString(assContent);

      final fontService = FontService();
      await fontService.prepareFontForRendering(
        fontFilePath: settings.customFontPath,
        faceIndex: settings.fontFaceIndex,
        latinFont: settings.latinFont,
        otherFonts: settings.songInfoFonts,
      );
      fontSandboxDir = await fontService.getSandboxFontsDir();

      try {
        final size = await FfmpegService().getVideoResolution(
          widget.mediaFilePath!,
        );
        needsBars =
            size != null && !WideFrame.matches(size.width / size.height);
      } catch (error) {
        // The preview then finds out from the player.
        debugPrint('Could not read the video size: $error');
      }
    } catch (error) {
      // For example, a selected font file that was removed or renamed.
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(context.l10n.previewLoadFailed(error)),
            backgroundColor: Colors.redAccent,
          ),
        );
      }
      return;
    } finally {
      if (mounted) setState(() => _isOpeningPreview = false);
    }

    if (mounted) {
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => AssPreviewScreen(
            mediaPath: widget.mediaFilePath!,
            assFilePath: tempFile.path,
            fontSandboxDir: fontSandboxDir,
            needsBars: needsBars,
          ),
        ),
      );
      // Clean up temp file after preview is closed
      try {
        await tempFile.delete();
      } catch (_) {}
    }
  }

  Future<void> _showFontLibraryPicker({bool latin = false}) async {
    final selected = await _pickFont(
      title: latin ? context.l10n.latinLyricsFont : context.l10n.chooseFont,
      selected: latin
          ? _pageState._latinFont
          : FontFaceSelection(
              path: _customFontPath,
              faceIndex: _fontFaceIndex,
              displayName: _fontDisplayName,
              styleName: _fontStyleName,
            ),
      inheritLabel: latin ? context.l10n.useJapaneseLyricsFont : null,
      canManage: widget.onManageFonts != null,
    );
    if (!mounted || selected == null) return;
    if (selected.openManager) {
      widget.onManageFonts?.call();
    } else if (latin) {
      setState(() => _pageState.applyLatinFontSelection(selected.selection));
    } else if (selected.useBuiltIn) {
      _selectBundledFont();
    } else if (selected.asset != null && selected.faceIndex != null) {
      await _selectLibraryFont(selected.asset!, selected.faceIndex!);
    }
  }

  /// Lets the user choose a font. With an [inheritLabel] they may also leave
  /// the choice to another font, which is a null [selected].
  Future<_FontLibraryChoice?> _pickFont({
    required String title,
    required FontFaceSelection? selected,
    String? inheritLabel,
    bool canManage = false,
  }) async {
    await widget.fontLibrary.refresh();
    if (!mounted) return null;
    final inherits = inheritLabel != null;
    final fontChoices = <_FontLibraryChoice>[
      for (final asset in widget.fontLibrary.assets)
        for (final face in asset.faces)
          _FontLibraryChoice.asset(asset, face.index),
    ];
    return showModalBottomSheet<_FontLibraryChoice>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.72,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _buildSheetHeader(
                context,
                title,
                action: !canManage
                    ? null
                    : IconButton(
                        onPressed: () => Navigator.pop(
                          context,
                          const _FontLibraryChoice.manage(),
                        ),
                        icon: const Icon(Icons.settings_outlined),
                        tooltip: context.l10n.manageFonts,
                      ),
              ),
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  padding: const EdgeInsets.only(bottom: 16),
                  itemCount:
                      (inherits ? 2 : 1) +
                      fontChoices.length +
                      (fontChoices.isEmpty ? 1 : 0),
                  itemBuilder: (context, index) {
                    final theme = Theme.of(context);
                    final titleStyle = theme.textTheme.titleMedium;
                    if (inherits && index == 0) {
                      return _buildSheetOption(
                        context,
                        icon: Icons.link,
                        title: inheritLabel,
                        selected: selected == null,
                        onTap: () => Navigator.pop(
                          context,
                          const _FontLibraryChoice.usePrimary(),
                        ),
                      );
                    }
                    if (inherits) index--;
                    if (index == 0) {
                      return _buildSheetOption(
                        context,
                        icon: Icons.text_fields,
                        titleWidget: Text(
                          FontService.bundledFontFamily,
                          style: titleStyle?.copyWith(fontFamily: 'KosugiMaru'),
                        ),
                        subtitle: 'Regular',
                        selected: selected != null && selected.path == null,
                        onTap: () => Navigator.pop(
                          context,
                          const _FontLibraryChoice.builtIn(),
                        ),
                      );
                    }
                    if (fontChoices.isEmpty) {
                      return Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          context.l10n.noImportedFonts,
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      );
                    }

                    final choice = fontChoices[index - 1];
                    final asset = choice.asset!;
                    final face = asset.faces.firstWhere(
                      (item) => item.index == choice.faceIndex,
                    );
                    return _buildSheetOption(
                      context,
                      icon: Icons.font_download_outlined,
                      titleWidget: FontFacePreviewText(
                        library: widget.fontLibrary,
                        asset: asset,
                        face: face,
                        text: face.familyLabel,
                        style: titleStyle,
                      ),
                      subtitle: face.styleLabel,
                      selected:
                          selected?.path == asset.path &&
                          selected?.faceIndex == face.index,
                      onTap: () => Navigator.pop(context, choice),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _selectLibraryFont(FontLibraryAsset asset, int faceIndex) async {
    if (asset.faces.isEmpty) return;
    final face = asset.faces.firstWhere((item) => item.index == faceIndex);
    try {
      final family = await widget.fontLibrary.loadPreviewFontFamily(
        asset: asset,
        faceIndex: face.index,
      );
      if (!mounted) return;
      setState(() {
        _previewFontFamily = family;
        _pageState.applyFontSelection(
          customFontPath: asset.path,
          fontFaceIndex: face.index,
          fontName: face.assFontName,
          fontDisplayName: face.familyLabel,
          fontStyleName: face.styleLabel,
        );
      });
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.l10n.fontFaceLoadFailed(error))),
      );
    }
  }

  void _selectBundledFont() {
    setState(() {
      _previewFontFamily = null;
      _pageState.applyFontSelection(
        customFontPath: null,
        fontFaceIndex: 0,
        fontName: FontService.bundledFontFamily,
        fontDisplayName: FontService.bundledFontFamily,
        fontStyleName: 'Regular',
      );
    });
  }

  /// A color row: an editable name (its line marker) and color previews.
  /// The default row's name is editable too, so a row promoted to default
  /// by deleting the previous default keeps an editable name.
  Widget _buildSingerColorCard({
    required bool isDefault,
    required TextEditingController controller,
    String? hintText,
    required AssColorValue sungColor,
    required AssColorValue unsungColor,
    required VoidCallback onTap,
    VoidCallback? onDelete,
    ValueChanged<String>? onPrefixChanged,
  }) {
    final theme = Theme.of(context);
    final content = Padding(
      padding: EdgeInsets.only(
        left: 16,
        top: 8,
        bottom: 8,
        right: onDelete == null ? 16 : 4,
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Row(
          children: [
            Expanded(
              child: Focus(
                canRequestFocus: false,
                skipTraversal: true,
                onFocusChange: (hasFocus) {
                  // On desktop, switching to another window also takes the
                  // focus, and gives it back later. The name may be half
                  // typed then.
                  final state = WidgetsBinding.instance.lifecycleState;
                  final isActive =
                      state == null || state == AppLifecycleState.resumed;
                  if (!hasFocus && isActive && mounted) _commitSingerNames();
                },
                child: TextField(
                  controller: controller,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                  decoration: InputDecoration(
                    hintText: hintText ?? context.l10n.linePrefix,
                    hintStyle: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w400,
                      color: theme.colorScheme.onSurfaceVariant.withValues(
                        alpha: 0.6,
                      ),
                    ),
                    border: InputBorder.none,
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(vertical: 4),
                  ),
                  onChanged: onPrefixChanged,
                ),
              ),
            ),
            const SizedBox(width: 16),
            Tooltip(
              message: context.l10n.editColors,
              child: InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: onTap,
                child: DualColorPreview(
                  sung: _previewColorValue(sungColor),
                  unsung: _previewColorValue(unsungColor),
                ),
              ),
            ),
            if (onDelete != null) ...[
              const SizedBox(width: 4),
              IconButton(
                icon: const Icon(Icons.delete_outline),
                color: theme.colorScheme.onSurfaceVariant,
                onPressed: onDelete,
                tooltip: context.l10n.delete,
              ),
            ],
          ],
        ),
      ),
    );

    return Material(
      color: theme.colorScheme.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(_innerRadius),
      clipBehavior: Clip.antiAlias,
      child: isDefault ? InkWell(onTap: onTap, child: content) : content,
    );
  }

  PreviewColorValue _previewColorValue(AssColorValue value) =>
      PreviewColorValue(
        color0: value.color0,
        color100: value.color100,
        isGradient: value.isGradient,
      );

  List<Color> _currentSingerPresetColors() {
    final colors = <Color>[];
    final seen = <int>{};

    void addValue(AssColorValue value) {
      for (final stop in value.effectiveStops) {
        if (seen.add(stop.color.toARGB32())) colors.add(stop.color);
      }
    }

    for (final singer in _singerColors) {
      addValue(singer.sungTextColor);
      addValue(singer.sungOutlineColor);
      addValue(singer.sungDecorationColor);
      addValue(singer.unsungTextColor);
      addValue(singer.unsungOutlineColor);
      addValue(singer.unsungDecorationColor);
    }
    return colors;
  }

  Future<AssColorValue?> _showColorPicker(
    AssColorValue initialValue, {
    String? title,
  }) async {
    return showAssColorPickerDialog(
      context,
      initialValue: initialValue,
      suggestedPresets: _currentSingerPresetColors(),
      title: title ?? context.l10n.chooseColor,
    );
  }
}
