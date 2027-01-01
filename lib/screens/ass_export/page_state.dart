part of '../ass_export_screen.dart';

// State of the ASS export page that outlives the screen widget.

class AssExportPageState {
  final TypographySettingsService _typographySettingsService =
      TypographySettingsService();
  int _typographyRevision = 0;
  String? _customFontPath;
  String _fontName = FontService.bundledFontFamily;
  String _fontDisplayName = FontService.bundledFontFamily;
  String _fontStyleName = 'Regular';
  int _fontFaceIndex = 0;
  FontFaceSelection? _latinFont;

  /// Fonts that were asked for but are not in the font library. Until they
  /// are, the bundled font and the main font stand in for them.
  ProjectFont? _missingFont;
  ProjectFont? _missingLatinFont;
  bool _fadeLyricLines = false;
  bool _isBold = true;
  final List<SingerColorInfo> _singerColors = [];
  bool _showSingerPrefixesInAss = false;
  AssColorValue _sungTextColor = const AssColorValue.solid(Color(0xFF0000AF));
  AssColorValue _sungOutlineColor = const AssColorValue.solid(
    Color(0xFFFFFFFF),
  );
  AssColorValue _sungDecorationColor = const AssColorValue.solid(
    Color(0xFFFFE196),
  );
  AssColorValue _unsungTextColor = const AssColorValue.solid(Color(0xFFFFFFFF));
  AssColorValue _unsungOutlineColor = const AssColorValue.solid(
    Color(0xFF000000),
  );
  AssColorValue _unsungDecorationColor = const AssColorValue.solid(
    Color(0xFF96BFFF),
  );
  SingerColorPreset _defaultColorPreset = SingerColorPreset.none;
  String? _defaultColorName;
  double _fontSize = 85.0;
  int _letterSpacingStep = 0;
  double _outlineWidth = 10.0;
  double? _fontOutlineWidth;
  double? _rubyFontSize;
  double? _rubyOutlineWidth;
  double? _rubyBaseGap;
  double? _lineSpacing;
  double _lyricsBottomMargin = 50.0;
  double? _singerAvatarSize;
  double _singerAvatarGap = 0.0;

  /// Saved in projects only: which icon belongs to which singer is up to the
  /// song.
  final SingerIconBindings _singerIcons = SingerIconBindings();

  /// Saved in projects only, as they belong to the song.
  bool _showSongInfo = false;
  final List<SongInfoItem> _songInfo = [];
  int _blurLevel = 0;
  int _resolutionHeight = 1080;
  String _resolutionText = '1080';
  String? _sourceResolutionPath;

  /// Whether the next media leaves the resolution as it is.
  bool _keepsResolution = false;
  AssPagingMode _pagingMode = AssPagingMode.auto2Lines;
  List<AssLineAlignment> _twoLineAlignments = kDefaultTwoLineAlignments;
  List<AssLineAlignment> _threeLineAlignments = kDefaultThreeLineAlignments;
  List<AssLineAlignment> _fourLineAlignments = kDefaultFourLineAlignments;
  double _interludeThreshold = 10.0;
  int _horizontalMargin = 100;
  int? _baselineResolutionHeight;
  int _projectRevision = 0;

  /// Changes when a project replaces everything here.
  int get projectRevision => _projectRevision;

  TypographySettingsData get _typographySettings => TypographySettingsData(
    fontName: _fontName,
    customFontPath: _customFontPath,
    fontFaceIndex: _fontFaceIndex,
    fontDisplayName: _fontDisplayName,
    fontStyleName: _fontStyleName,
    latinFont: _latinFont,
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
  );

  Future<bool> loadTypographySettings() async {
    final revision = _typographyRevision;
    try {
      final loaded = await _typographySettingsService.load(
        fallback: _typographySettings,
      );
      if (loaded == null || revision != _typographyRevision) return false;
      _setTypographySettings(loaded);
      return true;
    } catch (error) {
      debugPrint('Failed to load typography settings: $error');
      return false;
    }
  }

  void applyTypographySettings(TypographySettingsData settings) {
    _typographyRevision++;
    _setTypographySettings(settings);
    unawaited(_saveTypographySettings(settings));
  }

  void _setTypographySettings(TypographySettingsData settings) {
    _fontName = settings.fontName;
    _customFontPath = settings.customFontPath;
    _fontFaceIndex = settings.fontFaceIndex;
    _fontDisplayName = settings.fontDisplayName;
    _fontStyleName = settings.fontStyleName;
    _latinFont = settings.latinFont;
    _fontSize = settings.fontSize;
    _letterSpacingStep = settings.letterSpacingStep;
    _outlineWidth = settings.decorationWidth;
    _fontOutlineWidth = settings.fontOutlineWidth;
    _rubyFontSize = settings.rubyFontSize;
    _rubyOutlineWidth = settings.rubyOutlineWidth;
    _rubyBaseGap = settings.rubyBaseGap;
    _lineSpacing = settings.lineSpacing;
    _lyricsBottomMargin = settings.lyricsBottomMargin;
    _singerAvatarSize = settings.singerAvatarSize;
    _singerAvatarGap = settings.singerAvatarGap;
  }

  void applyFontSelection({
    required String fontName,
    required String? customFontPath,
    required int fontFaceIndex,
    required String fontDisplayName,
    required String fontStyleName,
  }) {
    _typographyRevision++;
    _missingFont = null;
    _fontName = fontName;
    _customFontPath = customFontPath;
    _fontFaceIndex = fontFaceIndex;
    _fontDisplayName = fontDisplayName;
    _fontStyleName = fontStyleName;
    unawaited(_saveTypographySettings(_typographySettings));
  }

  void applyLatinFontSelection(FontFaceSelection? font) {
    _typographyRevision++;
    _missingLatinFont = null;
    _latinFont = font;
    unawaited(_saveTypographySettings(_typographySettings));
  }

  Future<void> _saveTypographySettings(TypographySettingsData settings) async {
    try {
      await _typographySettingsService.save(settings);
    } catch (error) {
      debugPrint('Failed to save typography settings: $error');
    }
  }

  /// Replaces selected fonts that are no longer in [library], and takes up
  /// missing ones that are there now.
  void resolveFonts(FontLibraryService library) {
    var changed = false;
    final path = _customFontPath;
    if (path != null && !library.containsPath(path)) {
      _missingFont = ProjectFont(
        family: _fontDisplayName,
        style: _fontStyleName,
        fileName: p.basename(path),
      );
      _useBundledFont();
      changed = true;
    }
    final latinFont = _latinFont;
    final latinPath = latinFont?.path;
    if (latinPath != null && !library.containsPath(latinPath)) {
      _missingLatinFont = ProjectFont(
        family: latinFont!.displayName,
        style: latinFont.styleName,
        fileName: p.basename(latinPath),
      );
      _latinFont = null;
      changed = true;
    }
    if (_missingFont?.findIn(library.assets) case final found?) {
      _missingFont = null;
      _customFontPath = found.asset.path;
      _fontFaceIndex = found.face.index;
      _fontName = found.face.assFontName;
      _fontDisplayName = found.face.familyLabel;
      _fontStyleName = found.face.styleLabel;
      changed = true;
    }
    if (_missingLatinFont?.findIn(library.assets) case final found?) {
      _missingLatinFont = null;
      _latinFont = _fontSelection(found.asset, found.face);
      changed = true;
    }
    for (final item in _songInfo) {
      final font = item.font;
      final path = font?.path;
      if (path != null && !library.containsPath(path)) {
        item.missingFont = ProjectFont(
          family: font!.displayName,
          style: font.styleName,
          fileName: p.basename(path),
        );
        item.font = null;
      }
      if (item.missingFont?.findIn(library.assets) case final found?) {
        item.missingFont = null;
        item.font = _fontSelection(found.asset, found.face);
      }
    }
    if (!changed) return;
    _typographyRevision++;
    unawaited(_saveTypographySettings(_typographySettings));
  }

  void _useBundledFont() {
    _customFontPath = null;
    _fontFaceIndex = 0;
    _fontName = FontService.bundledFontFamily;
    _fontDisplayName = FontService.bundledFontFamily;
    _fontStyleName = 'Regular';
  }

  /// Fonts the settings name but the font library lacks.
  List<String> get missingFonts => {
    ?_missingFont?.label,
    ?_missingLatinFont?.label,
    if (_showSongInfo)
      for (final item in _songInfo) ?item.missingFont?.label,
  }.toList();

  /// Icons that should be shown but are not in [library].
  List<String> missingIcons(SingerAvatarLibraryService library) => {
    if (_singerIcons.isShown)
      for (final singer in _singers)
        ?_singerIcons.missingIconOf(singer, library),
  }.toList();

  List<String> get _singers =>
      _singersOf([for (final row in _singerColorsForMatching()) row.prefix]);

  /// Whether opening a project would replace singers or song information.
  bool get hasContents =>
      _singerColors.isNotEmpty ||
      _defaultColorName != null ||
      _songInfo.isNotEmpty;

  SingerColorInfo _defaultColors(String name) => SingerColorInfo(
    prefix: name,
    preset: _defaultColorPreset,
    sungTextColor: _sungTextColor,
    sungOutlineColor: _sungOutlineColor,
    sungDecorationColor: _sungDecorationColor,
    unsungTextColor: _unsungTextColor,
    unsungOutlineColor: _unsungOutlineColor,
    unsungDecorationColor: _unsungDecorationColor,
  );

  List<SingerColorInfo> _singerColorsForMatching() {
    final promotedName = _defaultColorName?.trim();
    if (promotedName == null ||
        promotedName.isEmpty ||
        _singerColors.any((singer) => singer.prefix.trim() == promotedName)) {
      return List.of(_singerColors);
    }
    return [_defaultColors(promotedName), ..._singerColors];
  }

  /// The named color rows, which the lyrics editor colors its markers by.
  List<ColorPresetAsset> get activeColorPresets => [
    for (final singer in _singerColorsForMatching())
      if (singer.prefix.trim().isNotEmpty)
        _colorPresetFromSinger(singer.prefix.trim(), singer),
  ];

  /// Everything on the export page, for a [ProjectFile].
  ProjectSection toProject(
    FontLibraryService fonts,
    SingerAvatarLibraryService icons,
  ) {
    ProjectFont fontAt(
      String? path,
      int faceIndex,
      String family,
      String style,
    ) {
      if (path == null) return ProjectFont.bundled;
      return ProjectFont(
        family: family,
        style: style,
        postScriptName: fonts.assets
            .where((asset) => p.equals(asset.path, path))
            .expand((asset) => asset.faces)
            .where((face) => face.index == faceIndex)
            .firstOrNull
            ?.postScriptName,
        fileName: p.basename(path),
      );
    }

    ProjectFont? ownFont(ProjectFont? missing, FontFaceSelection? font) =>
        missing ??
        (font == null
            ? null
            : fontAt(
                font.path,
                font.faceIndex,
                font.displayName,
                font.styleName,
              ));

    return ProjectSection({
      'fonts': {
        'main':
            (_missingFont ??
                    fontAt(
                      _customFontPath,
                      _fontFaceIndex,
                      _fontDisplayName,
                      _fontStyleName,
                    ))
                .toProject(),
        // Null: the same font as the main one.
        'latin': ownFont(_missingLatinFont, _latinFont)?.toProject(),
      },
      'text': {
        for (final MapEntry(:key, :value)
            in _typographySettings.toJson().entries)
          if (!_fontKeys.contains(key)) key: value,
        'bold': _isBold,
        'blur': _blurLevel,
      },
      'colors': {
        'default': _colorsToProject(_defaultColors(_defaultColorName ?? '')),
        'singers': [for (final row in _singerColors) _colorsToProject(row)],
      },
      'icons': {
        'shown': _singerIcons.isShown,
        'singers': {
          for (final singer in _singers)
            if (_singerIcons.missingIconOf(singer, icons) ??
                    _singerIcons.iconOf(singer, icons)?.singerName
                case final icon
                when icon != null || _singerIcons.isChosen(singer, icons))
              singer: icon,
        },
      },
      'screen': {
        'resolutionHeight': _resolutionHeight,
        'paging': _pagingMode.name,
        'twoLineAlignments': _names(_twoLineAlignments),
        'threeLineAlignments': _names(_threeLineAlignments),
        'fourLineAlignments': _names(_fourLineAlignments),
        'horizontalMargin': _horizontalMargin,
      },
      'effects': {
        'fadeLyricLines': _fadeLyricLines,
        'interludeSeconds': _interludeThreshold,
        'showSingerMarkers': _showSingerPrefixesInAss,
      },
      'songInfo': {
        'shown': _showSongInfo,
        'items': [
          for (final item in _songInfo)
            _songInfoToProject(item, ownFont(item.missingFont, item.font)),
        ],
      },
    });
  }

  /// Replaces everything here with [project]. What it leaves out gets the
  /// app's defaults rather than the values of the song before.
  void applyProject(ProjectSection project, FontLibraryService fonts) {
    final defaults = AssExportPageState();
    _projectRevision++;

    final text = project.section('text');
    _setTypographySettings(
      TypographySettingsData.fromJson({
        for (final MapEntry(:key, :value) in text.values.entries)
          if (!_fontKeys.contains(key)) key: value,
      }, fallback: defaults._typographySettings),
    );
    _isBold = text.boolean('bold', defaults._isBold);
    _blurLevel = text.integer('blur', 0, 2) ?? defaults._blurLevel;

    // Both fonts count as missing until they are found in the library.
    final fontNames = project.section('fonts');
    final font = ProjectFont.fromProject(fontNames.maybeSection('main'));
    final latinFont = ProjectFont.fromProject(fontNames.maybeSection('latin'));
    _missingFont = font == null || font.isBundled ? null : font;
    _missingLatinFont = latinFont == null || latinFont.isBundled
        ? null
        : latinFont;
    if (latinFont != null && latinFont.isBundled) {
      _latinFont = _bundledFontSelection;
    }

    final colors = project.section('colors');
    final defaultColors = defaults._defaultColors('');
    final row = _colorsFromProject(colors.section('default'), defaultColors);
    _defaultColorName = row.prefix.isEmpty ? null : row.prefix;
    _defaultColorPreset = row.preset;
    _sungTextColor = row.sungTextColor;
    _sungOutlineColor = row.sungOutlineColor;
    _sungDecorationColor = row.sungDecorationColor;
    _unsungTextColor = row.unsungTextColor;
    _unsungOutlineColor = row.unsungOutlineColor;
    _unsungDecorationColor = row.unsungDecorationColor;
    _singerColors
      ..clear()
      ..addAll([
        for (final singer in colors.sections('singers'))
          _colorsFromProject(singer, defaultColors),
      ]);

    final icons = project.section('icons');
    _singerIcons
      ..clear()
      ..isShown = icons.boolean('shown', true);
    final chosenIcons = icons.section('singers');
    for (final singer in chosenIcons.values.keys) {
      _singerIcons.chooseByName(singer, chosenIcons.text(singer));
    }

    final screen = project.section('screen');
    final height = screen.integer('resolutionHeight', 144, 17280);
    _resolutionHeight = height ?? defaults._resolutionHeight;
    _resolutionText = '$_resolutionHeight';
    _sourceResolutionPath = null;
    _keepsResolution = height != null;
    _pagingMode = screen.choice(
      'paging',
      AssPagingMode.values,
      defaults._pagingMode,
    );
    _twoLineAlignments = screen.choices(
      'twoLineAlignments',
      AssLineAlignment.values,
      kDefaultTwoLineAlignments,
    );
    _threeLineAlignments = screen.choices(
      'threeLineAlignments',
      AssLineAlignment.values,
      kDefaultThreeLineAlignments,
    );
    _fourLineAlignments = screen.choices(
      'fourLineAlignments',
      AssLineAlignment.values,
      kDefaultFourLineAlignments,
    );
    _horizontalMargin =
        screen.integer('horizontalMargin', 0, 300) ??
        defaults._horizontalMargin;

    final effects = project.section('effects');
    _fadeLyricLines = effects.boolean(
      'fadeLyricLines',
      defaults._fadeLyricLines,
    );
    _interludeThreshold =
        effects.integer('interludeSeconds', 5, 60)?.toDouble() ??
        defaults._interludeThreshold;
    _showSingerPrefixesInAss = effects.boolean(
      'showSingerMarkers',
      defaults._showSingerPrefixesInAss,
    );

    final songInfo = project.section('songInfo');
    _showSongInfo = songInfo.boolean('shown', defaults._showSongInfo);
    _songInfo
      ..clear()
      ..addAll(songInfo.sections('items').map(_songInfoFromProject));

    _typographyRevision++;
    resolveFonts(fonts);
    unawaited(_saveTypographySettings(_typographySettings));
  }

  /// Written apart from the text settings, and without the paths.
  static const _fontKeys = {
    'version',
    'fontName',
    'customFontPath',
    'fontFaceIndex',
    'fontDisplayName',
    'fontStyleName',
    'latinFont',
  };
}

List<String> _names(List<Enum> values) => [
  for (final value in values) value.name,
];

const _bundledFontSelection = FontFaceSelection(
  path: null,
  faceIndex: 0,
  displayName: FontService.bundledFontFamily,
  styleName: 'Regular',
);

FontFaceSelection _fontSelection(
  FontLibraryAsset asset,
  OpenTypeFontFaceInfo face,
) => FontFaceSelection(
  path: asset.path,
  faceIndex: face.index,
  displayName: face.familyLabel,
  styleName: face.styleLabel,
);

Map<String, Object?> _songInfoToProject(SongInfoItem item, ProjectFont? font) {
  String color(AssColorValue value) => _toPresetValue(value).toMarkdown();
  String? time(Duration? value) =>
      value == null ? null : LyricTimeTag.formatDuration(value);
  return {
    'text': item.text,
    'position': item.position.name,
    'horizontalMargin': item.horizontalMargin,
    'verticalMargin': item.verticalMargin,
    // Null: from the start, and until the end, of the video.
    'start': time(item.start),
    'end': time(item.end),
    // Null: the same fonts as the lyrics.
    'font': font?.toProject(),
    'fontSize': item.fontSize,
    'bold': item.isBold,
    'italic': item.isItalic,
    'outlineWidth': item.outlineWidth,
    'decorationWidth': item.decorationWidth,
    'colors': {
      'text': color(item.textColor),
      'outline': color(item.outlineColor),
      'decoration': color(item.decorationColor),
    },
  };
}

SongInfoItem _songInfoFromProject(ProjectSection section) {
  Duration? time(String key) => switch (section.text(key)) {
    final text? => LyricTimeTag.parseDuration(text),
    null => null,
  };
  final defaults = SongInfoItem();
  final colors = section.section('colors');
  final font = ProjectFont.fromProject(section.maybeSection('font'));
  final isBundled = font != null && font.isBundled;
  return SongInfoItem(
    text: section.text('text') ?? '',
    position: section.choice(
      'position',
      SongInfoPosition.values,
      defaults.position,
    ),
    horizontalMargin:
        section.integer('horizontalMargin', 0, _maxSongInfoMarginX) ??
        defaults.horizontalMargin,
    verticalMargin:
        section.integer('verticalMargin', 0, _maxSongInfoMarginY) ??
        defaults.verticalMargin,
    start: time('start'),
    end: time('end'),
    font: isBundled ? _bundledFontSelection : null,
    // Missing until it is found in the library.
    missingFont: isBundled ? null : font,
    fontSize:
        section.integer('fontSize', _minSongInfoSize, _maxSongInfoSize) ??
        defaults.fontSize,
    isBold: section.boolean('bold', defaults.isBold),
    isItalic: section.boolean('italic', defaults.isItalic),
    textColor: _colorFromProject(colors, 'text', defaults.textColor),
    outlineColor: _colorFromProject(colors, 'outline', defaults.outlineColor),
    decorationColor: _colorFromProject(
      colors,
      'decoration',
      defaults.decorationColor,
    ),
    outlineWidth:
        section.integer('outlineWidth', 0, _maxSongInfoOutline) ??
        defaults.outlineWidth,
    decorationWidth:
        section.integer('decorationWidth', 0, _maxSongInfoOutline) ??
        defaults.decorationWidth,
  );
}

AssColorValue _colorFromProject(
  ProjectSection section,
  String key,
  AssColorValue fallback,
) {
  final source = section.text(key);
  final value = source == null ? null : ColorPresetValue.tryParse(source);
  return value == null ? fallback : _fromPresetValue(value);
}

Map<String, Object?> _colorsToProject(SingerColorInfo row) {
  String color(AssColorValue value) => _toPresetValue(value).toMarkdown();
  return {
    'name': row.prefix,
    'preset': row.preset.name,
    'sung': {
      'text': color(row.sungTextColor),
      'outline': color(row.sungOutlineColor),
      'decoration': color(row.sungDecorationColor),
    },
    'unsung': {
      'text': color(row.unsungTextColor),
      'outline': color(row.unsungOutlineColor),
      'decoration': color(row.unsungDecorationColor),
    },
  };
}

SingerColorInfo _colorsFromProject(
  ProjectSection section,
  SingerColorInfo defaults,
) {
  AssColorValue color(String state, String part, AssColorValue fallback) =>
      _colorFromProject(section.section(state), part, fallback);

  return SingerColorInfo(
    prefix: section.text('name') ?? '',
    preset: section.choice(
      'preset',
      SingerColorPreset.values,
      SingerColorPreset.none,
    ),
    sungTextColor: color('sung', 'text', defaults.sungTextColor),
    sungOutlineColor: color('sung', 'outline', defaults.sungOutlineColor),
    sungDecorationColor: color(
      'sung',
      'decoration',
      defaults.sungDecorationColor,
    ),
    unsungTextColor: color('unsung', 'text', defaults.unsungTextColor),
    unsungOutlineColor: color('unsung', 'outline', defaults.unsungOutlineColor),
    unsungDecorationColor: color(
      'unsung',
      'decoration',
      defaults.unsungDecorationColor,
    ),
  );
}

ColorPresetValue _toPresetValue(AssColorValue value) {
  if (!value.isGradient) {
    return ColorPresetValue.solid(value.color0.toARGB32());
  }
  return ColorPresetValue.withStops(
    mode: value.isMillefeuille
        ? ColorFillMode.millefeuille
        : ColorFillMode.gradient,
    stops: value.effectiveStops.map(
      (stop) => ColorPresetStop(
        position: stop.position,
        color: stop.color.toARGB32(),
      ),
    ),
  );
}

AssColorValue _fromPresetValue(ColorPresetValue value) {
  if (!value.isGradient) return AssColorValue.solid(Color(value.color0));
  return AssColorValue.withStops(
    mode: value.isMillefeuille
        ? AssColorMode.millefeuille
        : AssColorMode.gradient,
    stops: value.stops
        .map(
          (stop) =>
              AssColorStop(position: stop.position, color: Color(stop.color)),
        )
        .toList(growable: false),
  );
}

ColorPresetAsset _colorPresetFromSinger(String name, SingerColorInfo singer) {
  return ColorPresetAsset(
    name: name,
    sungTextColor: _toPresetValue(singer.sungTextColor),
    sungOutlineColor: _toPresetValue(singer.sungOutlineColor),
    sungDecorationColor: _toPresetValue(singer.sungDecorationColor),
    unsungTextColor: _toPresetValue(singer.unsungTextColor),
    unsungOutlineColor: _toPresetValue(singer.unsungOutlineColor),
    unsungDecorationColor: _toPresetValue(singer.unsungDecorationColor),
  );
}
