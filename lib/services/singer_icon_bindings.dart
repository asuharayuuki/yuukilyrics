import '../models/singer_avatar_asset.dart';
import 'singer_avatar_library_service.dart';
import 'singer_names.dart';

/// Which icon each singer gets in the subtitles, and whether icons are shown
/// at all.
///
/// A singer has the icon of the same name unless another one, or none, was
/// chosen here. Choices last until the app is closed and never touch the icon
/// files.
class SingerIconBindings {
  bool isShown = true;

  /// Path of the chosen icon by singer, or null for no icon.
  final Map<String, String?> _choices = {};

  /// Whether the icon of [singer] was chosen rather than found by its name.
  /// A chosen icon that is gone from [library] no longer counts.
  bool isChosen(String singer, SingerAvatarLibraryService library) {
    final key = SingerNames.key(singer);
    if (!_choices.containsKey(key)) return false;
    final path = _choices[key];
    return path == null || _assetAt(path, library) != null;
  }

  /// The icon [singer] is shown with, or null for none.
  SingerAvatarAsset? iconOf(
    String singer,
    SingerAvatarLibraryService library,
  ) => isChosen(singer, library)
      ? _assetAt(_choices[SingerNames.key(singer)], library)
      : library.findBySinger(singer);

  /// Gives [singer] the icon [asset], or none when it is null.
  void choose(String singer, SingerAvatarAsset? asset) =>
      _choices[SingerNames.key(singer)] = asset?.path;

  /// Returns [singer] to the icon of the same name.
  void useMatching(String singer) => _choices.remove(SingerNames.key(singer));

  /// Lets renamed singers keep their icons. [renames] maps old to new names,
  /// also of several singers such as `A/B`; [namesInUse] are all names after
  /// the change. A singer still in use was not renamed, and a new name that
  /// already has an icon keeps that one.
  void renameSingers(
    Map<String, String> renames,
    Iterable<String> namesInUse,
    SingerAvatarLibraryService library,
  ) {
    final keysInUse = {
      for (final name in namesInUse)
        for (final singer in SingerNames.parts(name)) SingerNames.key(singer),
    };
    final newNames = <String, String>{};
    for (final MapEntry(key: from, value: to) in renames.entries) {
      final oldSingers = SingerNames.parts(from);
      final newSingers = SingerNames.parts(to);
      if (oldSingers.length != newSingers.length) continue;
      for (final (index, singer) in oldSingers.indexed) {
        if (keysInUse.contains(SingerNames.key(singer))) continue;
        newNames[singer] = newSingers[index];
      }
    }
    for (final MapEntry(key: from, value: to) in newNames.entries) {
      final wasChosen = isChosen(from, library);
      final icon = iconOf(from, library);
      useMatching(from);
      final matching = library.findBySinger(to);
      if (isChosen(to, library)) continue;
      // Without a choice there is nothing to carry over but the icon itself.
      if (!wasChosen && (icon == null || matching != null)) continue;
      if (icon?.path == matching?.path) continue;
      choose(to, icon);
    }
  }

  /// Icon paths by singer for the export: those in [library] with the choices
  /// applied.
  Map<String, String> paths(SingerAvatarLibraryService library) => {
    for (final asset in library.assets)
      if (!isChosen(asset.singerName, library)) asset.singerName: asset.path,
    for (final MapEntry(key: singer, value: path) in _choices.entries)
      if (path != null && isChosen(singer, library)) singer: path,
  };

  static SingerAvatarAsset? _assetAt(
    String? path,
    SingerAvatarLibraryService library,
  ) => path == null
      ? null
      : library.assets.where((asset) => asset.path == path).firstOrNull;
}
