part of '../ass_exporter.dart';

// Singer avatar loading, vector tracing and palette extraction.

class _AssAvatarLayer {
  final Color color;
  final int opacity;
  final String drawing;

  const _AssAvatarLayer({
    required this.color,
    required this.opacity,
    required this.drawing,
  });
}

class _AssAvatarDrawing {
  final double width;
  final double height;
  final double drawingScale;
  final List<_AssAvatarLayer> layers;

  const _AssAvatarDrawing({
    required this.width,
    required this.height,
    required this.drawingScale,
    required this.layers,
  });
}

class _AvatarColorSample {
  final int red;
  final int green;
  final int blue;
  final int weight;
  final double lightness;
  final double greenRed;
  final double blueYellow;

  const _AvatarColorSample({
    required this.red,
    required this.green,
    required this.blue,
    required this.weight,
    required this.lightness,
    required this.greenRed,
    required this.blueYellow,
  });

  int get rgb => (red << 16) | (green << 8) | blue;
}

class _AvatarColorBox {
  final List<_AvatarColorSample> samples;
  final int totalWeight;
  final double lightnessRange;
  final double greenRedRange;
  final double blueYellowRange;

  _AvatarColorBox(this.samples)
    : totalWeight = samples.fold(0, (sum, sample) => sum + sample.weight),
      lightnessRange = _rangeOf(samples, (sample) => sample.lightness),
      greenRedRange = _rangeOf(samples, (sample) => sample.greenRed),
      blueYellowRange = _rangeOf(samples, (sample) => sample.blueYellow);

  double get widestRange =>
      max(lightnessRange, max(greenRedRange, blueYellowRange));

  static double _rangeOf(
    List<_AvatarColorSample> samples,
    double Function(_AvatarColorSample sample) component,
  ) {
    if (samples.length < 2) return 0;
    var minimum = component(samples.first);
    var maximum = minimum;
    for (final sample in samples.skip(1)) {
      final value = component(sample);
      if (value < minimum) minimum = value;
      if (value > maximum) maximum = value;
    }
    return maximum - minimum;
  }
}

class _AvatarPaletteColor {
  final int red;
  final int green;
  final int blue;
  final double lightness;
  final double greenRed;
  final double blueYellow;

  const _AvatarPaletteColor({
    required this.red,
    required this.green,
    required this.blue,
    required this.lightness,
    required this.greenRed,
    required this.blueYellow,
  });

  int get rgb => (red << 16) | (green << 8) | blue;
}

double _resolveSingerAvatarSize(AssExportSettings settings) =>
    settings.singerAvatarSize?.toDouble() ?? settings.fontSize * 0.6;

Future<Map<String, _AssAvatarDrawing>> _loadSingerAvatarDrawings(
  AssExportSettings settings,
) async {
  if (settings.singerAvatarPaths.isEmpty) return const {};
  final result = <String, _AssAvatarDrawing>{};
  final targetSize = _resolveSingerAvatarSize(settings);
  // Keyed like the icon library, so an icon found there is found here.
  final referencedSingers = <String>{
    for (final name in [
      ?settings.defaultSingerName,
      for (final singer in settings.singerColors) singer.prefix,
    ])
      for (final part in SingerNames.parts(name)) SingerNames.key(part),
  };
  for (final entry in settings.singerAvatarPaths.entries) {
    final key = SingerNames.key(entry.key);
    if (!referencedSingers.contains(key)) continue;
    try {
      final drawing = await _decodeAvatarDrawing(entry.value, targetSize);
      if (drawing != null) result[key] = drawing;
    } catch (_) {
      // A missing or damaged external file must not abort subtitle export.
    }
  }
  return result;
}

Future<_AssAvatarDrawing?> _decodeAvatarDrawing(
  String path,
  double requestedSize,
) async {
  final file = File(path);
  if (!await file.exists()) return null;
  final bytes = await file.readAsBytes();

  ui.Codec? sourceCodec;
  ui.Image? sourceImage;
  try {
    sourceCodec = await ui.instantiateImageCodec(bytes);
    final frame = await sourceCodec.getNextFrame();
    sourceImage = frame.image;
    final sourceWidth = sourceImage.width;
    final sourceHeight = sourceImage.height;
    if (sourceWidth <= 0 || sourceHeight <= 0) return null;

    // ASS cannot embed a bitmap, so the icon is drawn as small colored cells.
    // They are finer than the pixels of the subtitles, for a sharp icon in
    // larger videos and on larger screens too.
    final longSide = (requestedSize * _avatarCellsPerPixel).round().clamp(
      1,
      _maxAvatarCells,
    );
    final sourceLongSide = max(sourceWidth, sourceHeight);
    final columns = max(1, (longSide * sourceWidth / sourceLongSide).round());
    final rows = max(1, (longSide * sourceHeight / sourceLongSide).round());
    final cells = await _sampleAvatarCells(sourceImage, columns, rows);
    if (cells == null) return null;

    final drawingScale = requestedSize / longSide;
    return _AssAvatarDrawing(
      width: columns * drawingScale,
      height: rows * drawingScale,
      drawingScale: drawingScale,
      layers: _avatarLayers(cells, columns, rows),
    );
  } finally {
    sourceImage?.dispose();
    sourceCodec?.dispose();
  }
}

const _avatarCellsPerPixel = 2;
const _maxAvatarCells = 200;

/// Shrinks [source] to [columns] x [rows] cells of 0xAARRGGBB, or null if its
/// pixels cannot be read.
Future<Uint32List?> _sampleAvatarCells(
  ui.Image source,
  int columns,
  int rows,
) async {
  // Drawing straight at the final size leaves fine lines ragged or blurred.
  // Average a larger drawing instead.
  const oversampling = 4;
  final width = columns * oversampling;
  final height = rows * oversampling;
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawImageRect(
    source,
    Rect.fromLTWH(0, 0, source.width.toDouble(), source.height.toDouble()),
    Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    Paint()..filterQuality = FilterQuality.medium,
  );
  final picture = recorder.endRecording();
  final image = await picture.toImage(width, height);
  picture.dispose();
  final ByteData? data;
  try {
    data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
  } finally {
    image.dispose();
  }
  if (data == null) return null;

  final pixels = data.buffer.asUint8List(data.offsetInBytes);
  final cells = Uint32List(columns * rows);
  for (var row = 0; row < rows; row++) {
    for (var column = 0; column < columns; column++) {
      var red = 0;
      var green = 0;
      var blue = 0;
      var alpha = 0;
      for (var y = 0; y < oversampling; y++) {
        var offset =
            ((row * oversampling + y) * width + column * oversampling) * 4;
        for (var x = 0; x < oversampling; x++, offset += 4) {
          red += pixels[offset];
          green += pixels[offset + 1];
          blue += pixels[offset + 2];
          alpha += pixels[offset + 3];
        }
      }
      if (alpha == 0) continue;
      // The pixels are premultiplied: without dividing by the alpha, the
      // smooth edge of an icon would turn into a dark line.
      int channel(int sum) => min(255, (sum * 255 / alpha).round());
      cells[row * columns + column] =
          ((alpha / (oversampling * oversampling)).round() << 24) |
          (channel(red) << 16) |
          (channel(green) << 8) |
          channel(blue);
    }
  }
  return cells;
}

/// Turns [cells] into drawings, in the order they are painted.
List<_AssAvatarLayer> _avatarLayers(Uint32List cells, int columns, int rows) {
  // Enough tones for facial features and fine lines, while the number of
  // dialogue lines stays manageable. Edges need fewer, but in several
  // opacities.
  const opacitySteps = 8;
  final opaqueWeights = <int, int>{};
  final edgeWeights = <int, int>{};
  final keys = Uint32List(cells.length);
  for (var index = 0; index < cells.length; index++) {
    final rgb = cells[index] & 0xFFFFFF;
    final step = ((cells[index] >> 24) * opacitySteps / 255).round();
    if (step == 0) continue;
    final weights = step == opacitySteps ? opaqueWeights : edgeWeights;
    weights.update(rgb, (weight) => weight + step, ifAbsent: () => step);
    keys[index] = ((step * 255 / opacitySteps).round() << 24) | rgb;
  }
  final opaquePalette = _buildAvatarPalette(opaqueWeights, maxColors: 128);
  final edgePalette = _buildAvatarPalette(edgeWeights, maxColors: 16);
  final opaqueCache = <int, int>{};
  final edgeCache = <int, int>{};
  final colors = <int>{};
  for (var index = 0; index < keys.length; index++) {
    final key = keys[index];
    if (key == 0) continue;
    final opacity = key >> 24;
    final rgb = key & 0xFFFFFF;
    final color = opacity == 255
        ? _closestAvatarColor(rgb, opaquePalette, opaqueCache)
        : _closestAvatarColor(rgb, edgePalette, edgeCache);
    keys[index] = (opacity << 24) | color;
    colors.add(keys[index]);
  }

  // Opaque colors first, from light to dark. The colors along a smooth line
  // then lie on top of each other in turn; in any other order, some of them
  // spill over the line and make it ragged.
  final lightness = {
    for (final key in colors)
      key: _rgbToOklab((key >> 16) & 0xFF, (key >> 8) & 0xFF, key & 0xFF).$1,
  };
  final order = colors.toList()
    ..sort((a, b) {
      final byOpacity = (b >> 24).compareTo(a >> 24);
      if (byOpacity != 0) return byOpacity;
      final byLightness = lightness[b]!.compareTo(lightness[a]!);
      return byLightness != 0 ? byLightness : a.compareTo(b);
    });
  final ranks = {for (final (rank, key) in order.indexed) key: rank};
  final cellRanks = Int32List(keys.length);
  for (var index = 0; index < keys.length; index++) {
    cellRanks[index] = ranks[keys[index]] ?? -1;
  }
  final cellsByRank = List.generate(order.length, (_) => <int>[]);
  for (var index = 0; index < keys.length; index++) {
    if (cellRanks[index] >= 0) cellsByRank[cellRanks[index]].add(index);
  }

  final layers = <_AssAvatarLayer>[];
  for (final (rank, key) in order.indexed) {
    final opacity = key >> 24;
    final covered = <int>{...cellsByRank[rank]};
    if (opacity == 255) {
      // Where two colors meet within a pixel, libass blends each with what is
      // already there, and the video would shine through. Let every color
      // reach under those painted after it.
      for (final index in cellsByRank[rank]) {
        final column = index % columns;
        final row = index ~/ columns;
        for (var y = max(0, row - 1); y <= min(rows - 1, row + 1); y++) {
          for (
            var x = max(0, column - 1);
            x <= min(columns - 1, column + 1);
            x++
          ) {
            final neighbor = y * columns + x;
            if (cellRanks[neighbor] > rank && keys[neighbor] >> 24 == 255) {
              covered.add(neighbor);
            }
          }
        }
      }
    }
    layers.add(
      _AssAvatarLayer(
        color: Color(0xFF000000 | key),
        opacity: opacity,
        drawing: _drawAvatarCells(covered, columns),
      ),
    );
  }
  return layers;
}

/// Draws [cells] with as few rectangles as rows and equal rows below allow.
String _drawAvatarCells(Set<int> cells, int columns) {
  final sorted = cells.toList()..sort();
  final drawing = StringBuffer();
  // Start and end column to the first row of a rectangle still growing.
  var open = <(int, int), int>{};
  var openRow = -1;

  void close((int, int) span, int top, int bottom) {
    final (left, right) = span;
    if (drawing.isNotEmpty) drawing.write(' ');
    drawing.write('m $left $top l $right $top $right $bottom $left $bottom');
  }

  var position = 0;
  while (position < sorted.length) {
    final row = sorted[position] ~/ columns;
    final spans = <(int, int)>[];
    while (position < sorted.length && sorted[position] ~/ columns == row) {
      final start = sorted[position++];
      var end = start + 1;
      while (position < sorted.length &&
          sorted[position] == end &&
          end ~/ columns == row) {
        end++;
        position++;
      }
      spans.add((start - row * columns, end - row * columns));
    }
    final next = <(int, int), int>{};
    for (final span in spans) {
      next[span] = row == openRow + 1 ? open.remove(span) ?? row : row;
    }
    for (final MapEntry(key: span, value: top) in open.entries) {
      close(span, top, openRow + 1);
    }
    open = next;
    openRow = row;
  }
  for (final MapEntry(key: span, value: top) in open.entries) {
    close(span, top, openRow + 1);
  }
  return drawing.toString();
}

List<_AvatarPaletteColor> _buildAvatarPalette(
  Map<int, int> colorWeights, {
  required int maxColors,
}) {
  if (colorWeights.isEmpty) return const [];
  final samples = colorWeights.entries
      .map((entry) => _avatarColorSample(entry.key, entry.value))
      .toList();
  if (samples.length <= maxColors) {
    samples.sort((a, b) => b.weight.compareTo(a.weight));
    return samples.map(_paletteColorFromSample).toList(growable: false);
  }

  final boxes = <_AvatarColorBox>[_AvatarColorBox(samples)];
  while (boxes.length < maxColors) {
    var bestIndex = -1;
    var bestScore = -1.0;
    for (var index = 0; index < boxes.length; index++) {
      final box = boxes[index];
      if (box.samples.length < 2 || box.widestRange <= 0) continue;
      final score = box.widestRange * (1 + log(box.totalWeight));
      if (score > bestScore) {
        bestScore = score;
        bestIndex = index;
      }
    }
    if (bestIndex < 0) break;

    final split = _splitAvatarColorBox(boxes.removeAt(bestIndex));
    if (split == null) break;
    boxes
      ..add(split.$1)
      ..add(split.$2);
  }

  final paletteByRgb = <int, _AvatarPaletteColor>{};
  for (final box in boxes) {
    final representative = _representativeAvatarColor(box);
    paletteByRgb[representative.rgb] = representative;
  }
  return paletteByRgb.values.toList(growable: false);
}

(_AvatarColorBox, _AvatarColorBox)? _splitAvatarColorBox(_AvatarColorBox box) {
  if (box.samples.length < 2) return null;
  final samples = List<_AvatarColorSample>.from(box.samples);
  if (box.lightnessRange >= box.greenRedRange &&
      box.lightnessRange >= box.blueYellowRange) {
    samples.sort((a, b) => a.lightness.compareTo(b.lightness));
  } else if (box.greenRedRange >= box.blueYellowRange) {
    samples.sort((a, b) => a.greenRed.compareTo(b.greenRed));
  } else {
    samples.sort((a, b) => a.blueYellow.compareTo(b.blueYellow));
  }

  final halfWeight = box.totalWeight / 2;
  var accumulatedWeight = 0;
  var splitIndex = 1;
  for (var index = 0; index < samples.length - 1; index++) {
    accumulatedWeight += samples[index].weight;
    splitIndex = index + 1;
    if (accumulatedWeight >= halfWeight) break;
  }
  return (
    _AvatarColorBox(samples.sublist(0, splitIndex)),
    _AvatarColorBox(samples.sublist(splitIndex)),
  );
}

_AvatarPaletteColor _representativeAvatarColor(_AvatarColorBox box) {
  var lightness = 0.0;
  var greenRed = 0.0;
  var blueYellow = 0.0;
  for (final sample in box.samples) {
    lightness += sample.lightness * sample.weight;
    greenRed += sample.greenRed * sample.weight;
    blueYellow += sample.blueYellow * sample.weight;
  }
  lightness /= box.totalWeight;
  greenRed /= box.totalWeight;
  blueYellow /= box.totalWeight;

  var closest = box.samples.first;
  var closestDistance = double.infinity;
  for (final sample in box.samples) {
    final dl = sample.lightness - lightness;
    final da = sample.greenRed - greenRed;
    final db = sample.blueYellow - blueYellow;
    final distance = dl * dl + da * da + db * db;
    if (distance < closestDistance) {
      closest = sample;
      closestDistance = distance;
    }
  }
  return _paletteColorFromSample(closest);
}

int _closestAvatarColor(
  int rgb,
  List<_AvatarPaletteColor> palette,
  Map<int, int> cache,
) => cache.putIfAbsent(rgb, () {
  final source = _avatarColorSample(rgb, 1);
  var closest = palette.first;
  var closestDistance = double.infinity;
  for (final candidate in palette) {
    final dl = source.lightness - candidate.lightness;
    final da = source.greenRed - candidate.greenRed;
    final db = source.blueYellow - candidate.blueYellow;
    final distance = dl * dl + da * da + db * db;
    if (distance < closestDistance) {
      closest = candidate;
      closestDistance = distance;
    }
  }
  return closest.rgb;
});

_AvatarColorSample _avatarColorSample(int rgb, int weight) {
  final red = (rgb >> 16) & 0xFF;
  final green = (rgb >> 8) & 0xFF;
  final blue = rgb & 0xFF;
  final perceptual = _rgbToOklab(red, green, blue);
  return _AvatarColorSample(
    red: red,
    green: green,
    blue: blue,
    weight: weight,
    lightness: perceptual.$1,
    greenRed: perceptual.$2,
    blueYellow: perceptual.$3,
  );
}

_AvatarPaletteColor _paletteColorFromSample(_AvatarColorSample sample) =>
    _AvatarPaletteColor(
      red: sample.red,
      green: sample.green,
      blue: sample.blue,
      lightness: sample.lightness,
      greenRed: sample.greenRed,
      blueYellow: sample.blueYellow,
    );

(double, double, double) _rgbToOklab(int red, int green, int blue) {
  double linear(int value) {
    final channel = value / 255.0;
    return channel <= 0.04045
        ? channel / 12.92
        : pow((channel + 0.055) / 1.055, 2.4).toDouble();
  }

  final r = linear(red);
  final g = linear(green);
  final b = linear(blue);
  final l = 0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b;
  final m = 0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b;
  final s = 0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b;
  final lRoot = pow(l, 1 / 3).toDouble();
  final mRoot = pow(m, 1 / 3).toDouble();
  final sRoot = pow(s, 1 / 3).toDouble();
  return (
    0.2104542553 * lRoot + 0.7936177850 * mRoot - 0.0040720468 * sRoot,
    1.9779984951 * lRoot - 2.4285922050 * mRoot + 0.4505937099 * sRoot,
    0.0259040371 * lRoot + 0.7827717662 * mRoot - 0.8086757660 * sRoot,
  );
}
