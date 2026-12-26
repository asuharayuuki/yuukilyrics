import '../services/font_service.dart';
import '../services/open_type_font.dart';
import '../services/project_file.dart';
import 'font_library_asset.dart';

/// A font as a project names it. Paths differ between devices, so the font is
/// looked up in the font library by its names.
class ProjectFont {
  final String family;
  final String style;
  final String? postScriptName;

  /// Null for the font that comes with the app.
  final String? fileName;

  const ProjectFont({
    required this.family,
    required this.style,
    this.postScriptName,
    this.fileName,
  });

  static const bundled = ProjectFont(
    family: FontService.bundledFontFamily,
    style: 'Regular',
  );

  static ProjectFont? fromProject(ProjectSection? section) {
    final family = section?.text('family');
    if (section == null || family == null) return null;
    return ProjectFont(
      family: family,
      style: section.text('style') ?? 'Regular',
      postScriptName: section.text('postScriptName'),
      fileName: section.text('fileName'),
    );
  }

  Map<String, Object?> toProject() => {
    'family': family,
    'style': style,
    'postScriptName': ?postScriptName,
    'fileName': ?fileName,
  };

  bool get isBundled => fileName == null && family == bundled.family;

  String get label => '$family · $style';

  /// The face in [assets] this font means. The names decide; the file name
  /// only tells apart faces that share them.
  ({FontLibraryAsset asset, OpenTypeFontFaceInfo face})? findIn(
    Iterable<FontLibraryAsset> assets,
  ) {
    ({FontLibraryAsset asset, OpenTypeFontFaceInfo face})? best;
    var bestScore = 0;
    for (final asset in assets) {
      for (final face in asset.faces) {
        final hasNames = face.familyLabel == family && face.styleLabel == style;
        final hasPostScriptName =
            postScriptName != null && face.postScriptName == postScriptName;
        if (!hasNames && !hasPostScriptName) continue;
        final score =
            (hasPostScriptName ? 4 : 0) +
            (hasNames ? 2 : 0) +
            (asset.fileName.toLowerCase() == fileName?.toLowerCase() ? 1 : 0);
        if (score <= bestScore) continue;
        bestScore = score;
        best = (asset: asset, face: face);
      }
    }
    return best;
  }
}
