import '../models/singer_avatar_asset.dart';
import 'singer_avatar_library_service.dart';
import 'singer_names.dart';

/// Which icon each singer gets in the subtitles, and whether icons are shown
/// at all.
///
/// A singer has the icon of the same name unless another one, or none, was
/// chosen here. Choices last until the app is closed, unless a project keeps
/// them, and never touch the icon files.
class SingerIconBindings {
  bool isShown = true;

  /// Name of the chosen icon by singer, or null for no icon.
  final Map<String, String?> _choices = {};

  /// Whether the icon of [singer] was chosen rather than found by its name.
  /// A chosen icon that is not in [library] does not count.
  bool isChosen(String singer, SingerAvatarLibraryService library) {
    final key = SingerNames.key(singer);
    if (!_choices.containsKey(key)) return false;
    final icon = _choices[key];
    return icon == null ||
        (SingerNames.key(icon) != key && library.containsSinger(icon));
  }

  /// The icon [singer] is shown with, or null for none.
  SingerAvatarAsset? iconOf(String singer, SingerAvatarLibraryService library) {
    if (!isChosen(singer, library)) return library.findBySinger(singer);
    final icon = _choices[SingerNames.key(singer)];
    return icon == null ? null : library.findBySinger(icon);
  }

  /// Name of the icon that [singer] should have but [library] lacks.
  String? missingIconOf(String singer, SingerAvatarLibraryService library) {
    final icon = _choices[SingerNames.key(singer)];
    return icon == null || library.containsSinger(icon) ? null : icon;
  }

  /// Gives [singer] the icon [asset], or none when it is null.
  void choose(String singer, SingerAvatarAsset? asset) =>
      chooseByName(singer, asset?.singerName);

  /// Gives [singer] the icon named [icon], which need not exist yet, or none
  /// when it is null.
  void chooseByName(String singer, String? icon) =>
      _choices[SingerNames.key(singer)] = icon;

  void clear() {
    isShown = true;
    _choices.clear();
  }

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
      final missing = missingIconOf(from, library);
      useMatching(from);
      final matching = library.findBySinger(to);
      if (isChosen(to, library)) continue;
      if (missing != null && matching == null) {
        chooseByName(to, missing);
        continue;
      }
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
    for (final singer in _choices.keys)
      if (isChosen(singer, library)) singer: ?iconOf(singer, library)?.path,
  };
}
