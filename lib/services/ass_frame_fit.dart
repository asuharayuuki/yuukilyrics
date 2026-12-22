/// Fits an exported ASS script, which is laid out for a 16:9 screen, into a
/// video of another shape.
///
/// Drawn over a 4:3 or portrait picture as it is, libass keeps the size of
/// the characters but moves them closer together, so they overlap. Video
/// export adds black bars instead; a player preview cannot rely on that, as
/// the mobile builds of libmpv may lack the filters. Here the whole layout is
/// scaled down evenly until it fits, and keeps to the bottom of the picture.
class AssFrameFit {
  const AssFrameFit._();

  /// Shapes within 1% of 16:9 are left alone, as in video export.
  static bool isWide(double aspect) => (aspect * 9 / 16 - 1).abs() < 0.01;

  static final _playRes = RegExp(r'^PlayRes([XY]): (\d+)$', multiLine: true);
  static final _coordinates = RegExp(r'\\(pos|clip)\(([-\d.,]+)\)');

  /// [aspect] is the width of the displayed picture divided by its height.
  static String apply(String ass, double aspect) {
    if (!aspect.isFinite || aspect <= 0 || isWide(aspect)) return ass;
    final size = {
      for (final match in _playRes.allMatches(ass))
        match[1]!: int.parse(match[2]!),
    };
    final width = size['X'];
    final height = size['Y'];
    if (width == null || height == null || width <= 0 || height <= 0) {
      return ass;
    }

    // Grow the script's screen to the picture's shape around the layout:
    // centered on a wider picture, at the bottom of a taller one.
    final isTaller = aspect < width / height;
    final newWidth = isTaller ? width : (height * aspect).round();
    final newHeight = isTaller ? (width / aspect).round() : height;
    final dx = (newWidth - width) / 2;
    final dy = (newHeight - height).toDouble();

    return ass
        .replaceAllMapped(
          _playRes,
          (match) =>
              'PlayRes${match[1]}: ${match[1] == 'X' ? newWidth : newHeight}',
        )
        .replaceAllMapped(_coordinates, (match) {
          final values = match[2]!.split(',').map(double.parse).toList();
          final moved = [
            for (final (index, value) in values.indexed)
              (value + (index.isEven ? dx : dy)).toStringAsFixed(1),
          ];
          return '\\${match[1]}(${moved.join(',')})';
        });
  }
}
