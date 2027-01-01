part of '../ass_export_screen.dart';

// What the dialogs with a rendered sample share: the sample itself and the
// groups of sliders under it.

/// Renders the sample of a dialog whenever its settings change.
mixin _AssPreviewState<T extends StatefulWidget> on State<T> {
  Timer? _previewDebounce;
  Uint8List? _previewImage;
  bool _isRenderingPreview = false;
  bool _previewQueued = false;
  int _previewRevision = 0;
  String? _previewError;

  /// Draws the current settings.
  Future<Uint8List> renderPreview();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) schedulePreview(immediate: true);
    });
  }

  @override
  void dispose() {
    _previewDebounce?.cancel();
    super.dispose();
  }

  void schedulePreview({bool immediate = false}) {
    _previewRevision++;
    _previewDebounce?.cancel();
    _previewDebounce = Timer(
      immediate ? Duration.zero : const Duration(milliseconds: 280),
      _renderPreview,
    );
  }

  Future<void> _renderPreview() async {
    _previewDebounce = null;
    if (!mounted) return;
    if (_isRenderingPreview) {
      _previewQueued = true;
      return;
    }

    _isRenderingPreview = true;
    do {
      if (_previewQueued) {
        _previewDebounce?.cancel();
        _previewDebounce = null;
      }
      _previewQueued = false;
      final revision = _previewRevision;
      if (mounted) {
        setState(() => _previewError = null);
      }

      try {
        final image = await renderPreview();
        if (mounted && revision == _previewRevision) {
          setState(() => _previewImage = image);
        }
      } catch (error) {
        if (mounted && revision == _previewRevision) {
          setState(() => _previewError = error.toString());
        }
      }
    } while (mounted && _previewQueued);

    _isRenderingPreview = false;
    if (mounted) setState(() {});
  }

  void _showFullPreview() {
    if (_previewImage == null) return;
    showDialog(
      context: context,
      builder: (context) => Dialog.fullscreen(
        backgroundColor: Colors.black,
        child: Stack(
          fit: StackFit.expand,
          children: [
            InteractiveViewer(
              minScale: 0.5,
              maxScale: 5.0,
              child: Image.memory(_previewImage!, fit: BoxFit.contain),
            ),
            Positioned(
              top: 16,
              right: 16,
              child: IconButton(
                icon: const Icon(Icons.close, color: Colors.white, size: 32),
                onPressed: () => Navigator.of(context).pop(),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget buildPreviewBox({required double aspectRatio}) {
    final colors = Theme.of(context).colorScheme;
    final errorIcon = Icon(Icons.error_outline, color: colors.error);
    return AspectRatio(
      aspectRatio: aspectRatio,
      child: Container(
        decoration: BoxDecoration(
          color: const Color(0xFF101218),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: colors.outlineVariant),
        ),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (_previewImage != null)
              GestureDetector(
                onTap: _showFullPreview,
                child: MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: Image.memory(
                    _previewImage!,
                    fit: BoxFit.contain,
                    gaplessPlayback: true,
                  ),
                ),
              ),
            if (_previewImage == null && _previewError == null)
              const Center(child: CircularProgressIndicator()),
            if (_previewImage == null && _previewError != null)
              Center(
                child: Tooltip(
                  message: _previewError!,
                  child: Icon(
                    Icons.error_outline,
                    color: colors.error,
                    size: 32,
                  ),
                ),
              ),
            if (_previewImage != null && _isRenderingPreview)
              const Positioned(
                top: 10,
                right: 10,
                child: SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            if (_previewImage != null && _previewError != null)
              Positioned(
                top: 8,
                right: 8,
                child: Tooltip(message: _previewError!, child: errorIcon),
              ),
          ],
        ),
      ),
    );
  }
}

TextStyle? _groupTitleStyle(BuildContext context) {
  final theme = Theme.of(context);
  return theme.textTheme.titleSmall?.copyWith(
    fontWeight: FontWeight.w600,
    color: theme.colorScheme.primary,
  );
}

/// A titled group of rows, styled like the export page's sections.
class _DialogGroup extends StatelessWidget {
  final String title;
  final List<Widget> children;

  const _DialogGroup(this.title, this.children);

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 20, bottom: 4),
          child: Text(title, style: _groupTitleStyle(context)),
        ),
        ...children,
      ],
    );
  }
}

/// One setting: label and current value on a line, the slider below.
/// [trailing] sits after the value (the "auto" chip for optional values);
/// a [derived] value is shown muted, since the app chose it.
class _DialogSlider extends StatelessWidget {
  final String label;
  final String valueLabel;
  final double value;
  final double min;
  final double max;
  final int divisions;
  final ValueChanged<double> onChanged;
  final Widget? trailing;
  final bool derived;

  const _DialogSlider({
    required this.label,
    required this.valueLabel,
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.onChanged,
    this.trailing,
    this.derived = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 40,
          child: Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyLarge,
                ),
              ),
              const SizedBox(width: 12),
              Text(
                valueLabel,
                style: theme.textTheme.labelLarge?.copyWith(
                  color: derived
                      ? theme.colorScheme.onSurfaceVariant
                      : theme.colorScheme.primary,
                ),
              ),
              if (trailing case final trailing?) ...[
                const SizedBox(width: 8),
                trailing,
              ],
            ],
          ),
        ),
        OverlayPortalSemanticsBoundary(
          child: Slider(
            value: value.clamp(min, max),
            min: min,
            max: max,
            divisions: divisions,
            label: valueLabel,
            padding: const EdgeInsets.symmetric(vertical: 8),
            onChanged: onChanged,
          ),
        ),
      ],
    );
  }
}
