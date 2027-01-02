part of '../ass_export_screen.dart';

// The rendered sample of a settings page, and the page around it.

/// Renders the sample whenever the settings change.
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

/// A page of settings with a sample of them. The changes take effect when they
/// are applied, and going back without that asks first.
class _SampledSettingsPage extends StatefulWidget {
  final String title;
  final bool isChanged;

  /// Null while the settings cannot be applied.
  final VoidCallback? onApply;
  final Widget sample;
  final Widget settings;

  const _SampledSettingsPage({
    required this.title,
    required this.isChanged,
    required this.onApply,
    required this.sample,
    required this.settings,
  });

  @override
  State<_SampledSettingsPage> createState() => _SampledSettingsPageState();
}

class _SampledSettingsPageState extends State<_SampledSettingsPage> {
  /// Keeps the fields and the place scrolled to when the layout changes.
  final _settingsKey = GlobalKey();

  Future<void> _confirmDiscarding() async {
    final l10n = context.l10n;
    final isConfirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.discardChangesTitle),
        content: Text(l10n.discardChangesBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(l10n.keepEditing),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(l10n.discardAction),
          ),
        ],
      ),
    );
    if (isConfirmed == true && mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return PopScope<Object?>(
      canPop: !widget.isChanged,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _confirmDiscarding();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(widget.title),
          centerTitle: false,
          actions: [
            FilledButton(
              onPressed: widget.onApply,
              child: Text(context.l10n.apply),
            ),
            const SizedBox(width: 16),
          ],
        ),
        body: SafeArea(
          top: false,
          bottom: false,
          child: LayoutBuilder(builder: _buildBody),
        ),
      ),
    );
  }

  /// The sample stays in sight: beside the settings on a wide screen, above
  /// them on others.
  Widget _buildBody(BuildContext context, BoxConstraints constraints) {
    final screen = MediaQuery.sizeOf(context);
    final isWide = constraints.maxWidth >= 720 && screen.width > screen.height;
    final padding = constraints.maxWidth < 600 ? 16.0 : 32.0;
    final settings = SingleChildScrollView(
      key: _settingsKey,
      padding: EdgeInsets.fromLTRB(
        isWide ? 12 : padding,
        8,
        padding,
        40 + MediaQuery.paddingOf(context).bottom,
      ),
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: widget.settings,
        ),
      ),
    );

    if (isWide) {
      return Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1240),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(padding, 8, 12, 16),
                  child: Align(
                    alignment: Alignment.topCenter,
                    child: widget.sample,
                  ),
                ),
              ),
              Expanded(child: settings),
            ],
          ),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // A low window must leave room for the settings.
        ConstrainedBox(
          constraints: BoxConstraints(maxHeight: constraints.maxHeight * 0.4),
          child: Padding(
            padding: EdgeInsets.fromLTRB(padding, 8, padding, 8),
            child: Center(heightFactor: 1, child: widget.sample),
          ),
        ),
        Expanded(child: settings),
      ],
    );
  }
}
