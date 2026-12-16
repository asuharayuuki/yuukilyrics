part of '../ass_export_screen.dart';

// Solid, gradient and visual (HSV) color pickers.

Future<AssColorValue?> showAssColorPickerDialog(
  BuildContext context, {
  required AssColorValue initialValue,
  required List<Color> suggestedPresets,
  required String title,
}) {
  return showDialog<AssColorValue>(
    context: context,
    builder: (context) => _ColorPickerDialog(
      initialValue: initialValue,
      suggestedPresets: suggestedPresets,
      title: title,
    ),
  );
}

class _ColorPickerDialog extends StatefulWidget {
  final AssColorValue initialValue;
  final List<Color> suggestedPresets;
  final String title;

  const _ColorPickerDialog({
    required this.initialValue,
    required this.suggestedPresets,
    required this.title,
  });

  @override
  State<_ColorPickerDialog> createState() => _ColorPickerDialogState();
}

class _ColorPickerDialogState extends State<_ColorPickerDialog> {
  late AssColorMode _mode;
  late Color _color0;
  late Color _color100;
  int _activeEndpoint = 0;
  late List<AssColorStop> _stops;
  late TextEditingController _hexController;

  @override
  void initState() {
    super.initState();
    _mode = widget.initialValue.mode;
    _color0 = widget.initialValue.color0;
    _color100 = widget.initialValue.color100;
    _stops = widget.initialValue.effectiveStops.toList();
    _hexController = TextEditingController(text: _colorToHex(_activeColor()));
  }

  @override
  void dispose() {
    _hexController.dispose();
    super.dispose();
  }

  Color _activeColor() {
    return _mode == AssColorMode.solid
        ? _color0
        : _stops[_activeEndpoint].color;
  }

  String _colorToHex(Color color) {
    final r = (color.r * 255).round().toRadixString(16).padLeft(2, '0');
    final g = (color.g * 255).round().toRadixString(16).padLeft(2, '0');
    final b = (color.b * 255).round().toRadixString(16).padLeft(2, '0');
    return '${r.toUpperCase()}${g.toUpperCase()}${b.toUpperCase()}';
  }

  Color? _tryParseHexColor(String input) {
    final hex = input.trim().replaceFirst('#', '');
    if (hex.length != 6) return null;
    final value = int.tryParse(hex, radix: 16);
    return value == null ? null : Color(0xFF000000 | value);
  }

  void _onColorChanged(Color color) {
    setState(() {
      if (_mode == AssColorMode.solid) {
        _color0 = color;
        _color100 = color;
      } else {
        _stops[_activeEndpoint] = AssColorStop(
          position: _stops[_activeEndpoint].position,
          color: color,
        );
        _syncEndpointColors();
      }
      _hexController.text = _colorToHex(color);
    });
  }

  void _onHexChanged(String text) {
    final parsed = _tryParseHexColor(text);
    if (parsed != null) {
      setState(() {
        if (_mode == AssColorMode.solid) {
          _color0 = parsed;
          _color100 = parsed;
        } else {
          _stops[_activeEndpoint] = AssColorStop(
            position: _stops[_activeEndpoint].position,
            color: parsed,
          );
          _syncEndpointColors();
        }
      });
    }
  }

  Future<void> _showVisualColorPicker() async {
    final selected = await showDialog<Color>(
      context: context,
      builder: (context) =>
          _VisualColorPickerDialog(initialColor: _activeColor()),
    );
    if (selected != null && mounted) _onColorChanged(selected);
  }

  void _syncEndpointColors() {
    _stops.sort((a, b) => a.position.compareTo(b.position));
    _color0 = _stops.first.color;
    _color100 = _stops.last.color;
  }

  void _addStop() {
    final selected = _stops[_activeEndpoint];
    // Halfway to the next stop; from the last stop, halfway back to the one
    // before it, since nothing follows 100%.
    final isLast = _activeEndpoint + 1 >= _stops.length;
    final neighborPosition = isLast
        ? (_activeEndpoint > 0 ? _stops[_activeEndpoint - 1].position : 0.0)
        : _stops[_activeEndpoint + 1].position;
    final position = (selected.position + neighborPosition) / 2;
    final added = AssColorStop(position: position, color: selected.color);
    setState(() {
      _stops.add(added);
      _syncEndpointColors();
      _activeEndpoint = _stops.indexOf(added);
      _hexController.text = _colorToHex(_activeColor());
    });
  }

  void _removeActiveStop() {
    if (_stops.length <= 2) return;
    setState(() {
      _stops.removeAt(_activeEndpoint);
      _activeEndpoint = _activeEndpoint.clamp(0, _stops.length - 1);
      _syncEndpointColors();
      _hexController.text = _colorToHex(_activeColor());
    });
  }

  LinearGradient _previewGradient() {
    if (_mode == AssColorMode.gradient) {
      return LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: _stops.map((stop) => stop.color).toList(),
        stops: _stops.map((stop) => stop.position).toList(),
      );
    }
    final colors = <Color>[];
    final positions = <double>[];
    for (var index = 0; index < _stops.length; index++) {
      final start = _stops[index].position;
      final end = index + 1 < _stops.length ? _stops[index + 1].position : 1.0;
      colors.addAll([_stops[index].color, _stops[index].color]);
      positions.addAll([start, end]);
    }
    return LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: colors,
      stops: positions,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final activeColor = _activeColor();
    final labelStyle = theme.textTheme.titleSmall?.copyWith(
      color: colors.primary,
    );

    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: 372,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                height: 88,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(16),
                  color: _mode == AssColorMode.solid ? _color0 : null,
                  gradient: _mode == AssColorMode.solid
                      ? null
                      : _previewGradient(),
                  border: Border.all(color: colors.outlineVariant),
                ),
              ),
              const SizedBox(height: 20),
              SegmentedButton<AssColorMode>(
                showSelectedIcon: false,
                segments: [
                  ButtonSegment(
                    value: AssColorMode.solid,
                    label: Text(context.l10n.solidColor),
                  ),
                  ButtonSegment(
                    value: AssColorMode.gradient,
                    label: Text(context.l10n.gradient),
                  ),
                  const ButtonSegment(
                    value: AssColorMode.millefeuille,
                    label: Text('ミルフィーユ'),
                  ),
                ],
                selected: {_mode},
                onSelectionChanged: (selection) {
                  setState(() {
                    final previousMode = _mode;
                    _mode = selection.first;
                    if (_mode == AssColorMode.solid) {
                      _color100 = _color0;
                      _activeEndpoint = 0;
                    } else if (_stops.length < 2) {
                      _stops = [
                        AssColorStop(position: 0, color: _color0),
                        AssColorStop(position: 1, color: _color100),
                      ];
                    }
                    if (_mode == AssColorMode.millefeuille &&
                        previousMode != AssColorMode.millefeuille &&
                        _stops.length == 2 &&
                        _stops.first.position == 0 &&
                        _stops.last.position == 1) {
                      _stops[1] = AssColorStop(
                        position: 0.5,
                        color: _stops[1].color,
                      );
                      _syncEndpointColors();
                    }
                    _hexController.text = _colorToHex(_activeColor());
                  });
                },
              ),
              if (_mode != AssColorMode.solid) ...[
                const SizedBox(height: 16),
                SizedBox(
                  height: 64,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: _stops.length + 2,
                    separatorBuilder: (_, _) => const SizedBox(width: 8),
                    itemBuilder: (context, index) {
                      if (index < _stops.length) {
                        final stop = _stops[index];
                        return _buildCompactStop(
                          position: stop.position,
                          color: stop.color,
                          isActive: _activeEndpoint == index,
                          onTap: () => setState(() {
                            _activeEndpoint = index;
                            _hexController.text = _colorToHex(_activeColor());
                          }),
                        );
                      }
                      if (index == _stops.length) {
                        return _buildStopAction(
                          icon: Icons.add,
                          onPressed: _addStop,
                        );
                      }
                      return _buildStopAction(
                        icon: Icons.remove,
                        onPressed: _stops.length > 2 ? _removeActiveStop : null,
                      );
                    },
                  ),
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Expanded(
                      child: OverlayPortalSemanticsBoundary(
                        child: Slider(
                          value: _stops[_activeEndpoint].position,
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          onChanged: (value) => setState(() {
                            final active = _stops[_activeEndpoint];
                            final updated = AssColorStop(
                              position: value,
                              color: active.color,
                            );
                            _stops[_activeEndpoint] = updated;
                            _syncEndpointColors();
                            _activeEndpoint = _stops.indexOf(updated);
                          }),
                        ),
                      ),
                    ),
                    SizedBox(
                      width: 52,
                      child: Text(
                        '${(_stops[_activeEndpoint].position * 100).round()}%',
                        textAlign: TextAlign.end,
                        style: theme.textTheme.labelLarge?.copyWith(
                          color: colors.primary,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 20),
              Text(context.l10n.hexColorCode, style: labelStyle),
              const SizedBox(height: 8),
              TextField(
                controller: _hexController,
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[0-9a-fA-F]')),
                  LengthLimitingTextInputFormatter(6),
                ],
                textCapitalization: TextCapitalization.characters,
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.tag),
                  suffixIcon: IconButton(
                    onPressed: _showVisualColorPicker,
                    icon: const Icon(Icons.palette_outlined),
                    tooltip: context.l10n.chooseColor,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                onChanged: _onHexChanged,
              ),
              if (widget.suggestedPresets.isNotEmpty) ...[
                const SizedBox(height: 20),
                Text(context.l10n.preset, style: labelStyle),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final preset in widget.suggestedPresets)
                      _buildColorCircle(preset, activeColor == preset),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(null),
          child: Text(context.l10n.cancel),
        ),
        FilledButton(
          onPressed: () {
            Navigator.of(context).pop(
              _mode == AssColorMode.solid
                  ? AssColorValue.solid(_color0)
                  : AssColorValue.withStops(mode: _mode, stops: _stops),
            );
          },
          child: Text(context.l10n.apply),
        ),
      ],
    );
  }

  /// A gradient stop: its swatch and position. The selected stop gets the
  /// secondary-container fill used for selection elsewhere in the app.
  Widget _buildCompactStop({
    required double position,
    required Color color,
    required bool isActive,
    required VoidCallback onTap,
  }) {
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: isActive ? colors.secondaryContainer : Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: isActive ? colors.secondaryContainer : colors.outlineVariant,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          width: 52,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: colors.outline),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '${(position * 100).round()}%',
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: isActive
                      ? colors.onSecondaryContainer
                      : colors.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildStopAction({
    required IconData icon,
    required VoidCallback? onPressed,
  }) {
    return Center(
      child: IconButton.filledTonal(onPressed: onPressed, icon: Icon(icon)),
    );
  }

  Widget _buildColorCircle(Color color, bool isActive) {
    final colors = Theme.of(context).colorScheme;
    return InkWell(
      onTap: () => _onColorChanged(color),
      customBorder: const CircleBorder(),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        width: 44,
        height: 44,
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(
            color: isActive ? colors.primary : Colors.transparent,
            width: 2,
          ),
        ),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: color,
            shape: BoxShape.circle,
            border: Border.all(color: colors.outlineVariant),
          ),
          child: isActive
              ? Icon(
                  Icons.check,
                  size: 20,
                  color: color.computeLuminance() > 0.5
                      ? Colors.black87
                      : Colors.white,
                )
              : null,
        ),
      ),
    );
  }
}

class _VisualColorPickerDialog extends StatefulWidget {
  final Color initialColor;

  const _VisualColorPickerDialog({required this.initialColor});

  @override
  State<_VisualColorPickerDialog> createState() =>
      _VisualColorPickerDialogState();
}

class _VisualColorPickerDialogState extends State<_VisualColorPickerDialog> {
  late HSVColor _hsvColor;

  @override
  void initState() {
    super.initState();
    _hsvColor = HSVColor.fromColor(widget.initialColor);
  }

  void _updateHueSaturation(Offset position, double size) {
    setState(() {
      _hsvColor = _hsvColor.withHue(
        (position.dx / size * 360).clamp(0.0, 360.0),
      );
      _hsvColor = _hsvColor.withSaturation(
        (1 - position.dy / size).clamp(0.0, 1.0),
      );
    });
  }

  void _updateValue(Offset position, double width) {
    setState(() {
      _hsvColor = _hsvColor.withValue((position.dx / width).clamp(0.0, 1.0));
    });
  }

  String _hexValue(Color color) {
    final r = (color.r * 255).round().toRadixString(16).padLeft(2, '0');
    final g = (color.g * 255).round().toRadixString(16).padLeft(2, '0');
    final b = (color.b * 255).round().toRadixString(16).padLeft(2, '0');
    return '${r.toUpperCase()}${g.toUpperCase()}${b.toUpperCase()}';
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    // Content width inside the dialog's 24 px side padding.
    final pickerSize = min(312.0, MediaQuery.sizeOf(context).width - 96);
    final color = _hsvColor.toColor();

    return AlertDialog(
      title: Text(context.l10n.chooseColor),
      content: SizedBox(
        width: pickerSize,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: GestureDetector(
                onTapDown: (details) =>
                    _updateHueSaturation(details.localPosition, pickerSize),
                onPanStart: (details) =>
                    _updateHueSaturation(details.localPosition, pickerSize),
                onPanUpdate: (details) =>
                    _updateHueSaturation(details.localPosition, pickerSize),
                child: CustomPaint(
                  size: Size.square(pickerSize),
                  painter: _HueSaturationPainter(_hsvColor),
                ),
              ),
            ),
            const SizedBox(height: 16),
            GestureDetector(
              onTapDown: (details) =>
                  _updateValue(details.localPosition, pickerSize),
              onPanStart: (details) =>
                  _updateValue(details.localPosition, pickerSize),
              onPanUpdate: (details) =>
                  _updateValue(details.localPosition, pickerSize),
              child: CustomPaint(
                size: Size(pickerSize, 28),
                painter: _ValuePainter(_hsvColor),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: color,
                    shape: BoxShape.circle,
                    border: Border.all(color: colors.outlineVariant),
                  ),
                ),
                const SizedBox(width: 12),
                Text(
                  '#${_hexValue(color)}',
                  style: Theme.of(
                    context,
                  ).textTheme.titleMedium?.copyWith(fontFamily: 'monospace'),
                ),
              ],
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(context.l10n.cancel),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(color),
          child: Text(context.l10n.apply),
        ),
      ],
    );
  }
}

class _HueSaturationPainter extends CustomPainter {
  final HSVColor color;

  const _HueSaturationPainter(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          colors: [
            Color(0xFFFF0000),
            Color(0xFFFFFF00),
            Color(0xFF00FF00),
            Color(0xFF00FFFF),
            Color(0xFF0000FF),
            Color(0xFFFF00FF),
            Color(0xFFFF0000),
          ],
        ).createShader(rect),
    );
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Colors.transparent, Colors.white],
        ).createShader(rect),
    );

    final marker = Offset(
      color.hue / 360 * size.width,
      (1 - color.saturation) * size.height,
    );
    canvas.drawCircle(marker, 8, Paint()..color = Colors.black54);
    canvas.drawCircle(
      marker,
      6,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = Colors.white,
    );
  }

  @override
  bool shouldRepaint(_HueSaturationPainter oldDelegate) =>
      oldDelegate.color != color;
}

class _ValuePainter extends CustomPainter {
  final HSVColor color;

  const _ValuePainter(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final fullValueColor = color.withValue(1).toColor();
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, const Radius.circular(6)),
      Paint()
        ..shader = LinearGradient(
          colors: [Colors.black, fullValueColor],
        ).createShader(rect),
    );

    final markerX = color.value * size.width;
    final markerRect = Rect.fromCenter(
      center: Offset(markerX, size.height / 2),
      width: 6,
      height: size.height + 4,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(markerRect, const Radius.circular(3)),
      Paint()..color = Colors.black54,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(markerRect.deflate(1), const Radius.circular(2)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..color = Colors.white,
    );
  }

  @override
  bool shouldRepaint(_ValuePainter oldDelegate) => oldDelegate.color != color;
}
