import 'package:flutter/painting.dart';

import '../models/ass_export_settings.dart';

/// [stops] from top to bottom, as the exported ASS shows them.
///
/// Mille-feuille has hard bands: each colour runs to the next stop, and the
/// last one to the end.
LinearGradient assColorGradient(
  AssColorMode mode,
  List<AssColorStop> stops, {
  double opacity = 1,
}) {
  final isBanded = mode == AssColorMode.millefeuille || stops.length == 1;
  final colors = <Color>[];
  final positions = <double>[];
  for (final (index, stop) in stops.indexed) {
    // An opacity of 1 keeps the colour's own alpha.
    final color = opacity == 1
        ? stop.color
        : stop.color.withValues(alpha: opacity);
    colors.add(color);
    positions.add(stop.position);
    if (isBanded) {
      colors.add(color);
      positions.add(index + 1 < stops.length ? stops[index + 1].position : 1);
    }
  }
  return LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: colors,
    stops: positions,
  );
}
