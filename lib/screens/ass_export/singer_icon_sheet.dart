part of '../ass_export_screen.dart';

/// Turns singer icons on or off, shows which icon each singer gets, and lets
/// it be changed for this session.
class _SingerIconSheet extends StatefulWidget {
  final SingerIconBindings bindings;
  final SingerAvatarLibraryService library;

  /// Names of the color rows, such as `A` and `A/B`.
  final List<String> names;

  /// Called after every change.
  final VoidCallback onChanged;

  const _SingerIconSheet({
    required this.bindings,
    required this.library,
    required this.names,
    required this.onChanged,
  });

  @override
  State<_SingerIconSheet> createState() => _SingerIconSheetState();
}

class _SingerIconSheetState extends State<_SingerIconSheet> {
  static const _thumbnailSize = 40.0;

  /// The singer whose icon is being chosen, or null for the list of singers.
  String? _editedSinger;

  SingerIconBindings get _bindings => widget.bindings;
  SingerAvatarLibraryService get _library => widget.library;

  void _change(VoidCallback change) {
    setState(change);
    widget.onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final editedSinger = _editedSinger;
    return PopScope(
      canPop: editedSinger == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) setState(() => _editedSinger = null);
      },
      child: SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.72,
          ),
          child: ListenableBuilder(
            listenable: _library,
            builder: (context, _) => editedSinger == null
                ? _buildSingers()
                : _buildIcons(editedSinger),
          ),
        ),
      ),
    );
  }

  Widget _buildSingers() {
    final l10n = context.l10n;
    final singers = _singersOf(widget.names);
    return Column(
      key: const ValueKey('singers'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildTitle(l10n.singerIconSection),
        SwitchListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 24),
          title: Text(l10n.showSingerIcon),
          value: _bindings.isShown,
          onChanged: (value) => _change(() => _bindings.isShown = value),
        ),
        const Divider(height: 1, indent: 24, endIndent: 24),
        Flexible(
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.only(top: 8, bottom: 16),
            children: [
              if (_library.conflicts.isNotEmpty)
                _buildNote(
                  l10n.singerIconConflicts(_library.conflicts.length),
                  isError: true,
                ),
              if (singers.isEmpty) _buildNote(l10n.singerIconsNeedSingers),
              for (final singer in singers) _buildSinger(singer),
              if (singers.isNotEmpty) _buildNote(l10n.singerIconsSessionOnly),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildSinger(String singer) {
    final l10n = context.l10n;
    final icon = _bindings.iconOf(singer, _library);
    final isChosen = _bindings.isChosen(singer, _library);
    return _buildRow(
      leading: _buildThumbnail(icon),
      title: singer,
      subtitle: switch (icon) {
        null when isChosen => l10n.noSingerIcon,
        null => l10n.noMatchingSingerIcon,
        final icon when isChosen => l10n.chosenSingerIcon(icon.singerName),
        final icon => l10n.matchingSingerIcon(icon.singerName),
      },
      trailing: const Icon(Icons.chevron_right),
      onTap: _bindings.isShown
          ? () => setState(() => _editedSinger = singer)
          : null,
    );
  }

  Widget _buildIcons(String singer) {
    final l10n = context.l10n;
    final isChosen = _bindings.isChosen(singer, _library);
    final current = _bindings.iconOf(singer, _library);
    final matching = _library.findBySinger(singer);
    final assets = _library.assets;

    void select(VoidCallback change) => _change(() {
      change();
      _editedSinger = null;
    });

    return Column(
      key: const ValueKey('icons'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildTitle(
          l10n.chooseSingerIcon(singer),
          onBack: () => setState(() => _editedSinger = null),
        ),
        Flexible(
          child: ListView.builder(
            shrinkWrap: true,
            padding: const EdgeInsets.only(bottom: 16),
            itemCount: 2 + max(1, assets.length),
            itemBuilder: (context, index) {
              if (index == 0) {
                return _buildRow(
                  leading: _buildThumbnail(
                    matching,
                    placeholder: Icons.auto_awesome_outlined,
                  ),
                  title: l10n.automatic,
                  subtitle: matching == null
                      ? l10n.noMatchingSingerIcon
                      : l10n.matchingSingerIcon(matching.singerName),
                  isSelected: !isChosen,
                  onTap: () => select(() => _bindings.useMatching(singer)),
                );
              }
              if (index == 1) {
                return _buildRow(
                  leading: _buildThumbnail(null, placeholder: Icons.block),
                  title: l10n.noSingerIcon,
                  isSelected: isChosen && current == null,
                  onTap: () => select(() => _bindings.choose(singer, null)),
                );
              }
              if (assets.isEmpty) return _buildNote(l10n.noSingerIcons);
              final asset = assets[index - 2];
              return _buildRow(
                leading: _buildThumbnail(asset),
                title: asset.singerName,
                isSelected: isChosen && current?.path == asset.path,
                onTap: () => select(() => _bindings.choose(singer, asset)),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildTitle(String title, {VoidCallback? onBack}) => Padding(
    padding: EdgeInsets.fromLTRB(onBack == null ? 24 : 12, 0, 24, 8),
    child: Row(
      children: [
        if (onBack != null) ...[
          IconButton(
            onPressed: onBack,
            icon: const Icon(Icons.arrow_back),
            tooltip: MaterialLocalizations.of(context).backButtonTooltip,
          ),
          const SizedBox(width: 4),
        ],
        Expanded(
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.titleLarge,
          ),
        ),
      ],
    ),
  );

  Widget _buildNote(String text, {bool isError = false}) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 8),
      child: Text(
        text,
        style: theme.textTheme.bodySmall?.copyWith(
          color: isError
              ? theme.colorScheme.error
              : theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }

  Widget _buildRow({
    required Widget leading,
    required String title,
    String? subtitle,
    bool isSelected = false,
    Widget? trailing,
    VoidCallback? onTap,
  }) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
      child: ListTile(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        contentPadding: const EdgeInsets.symmetric(horizontal: 12),
        selected: isSelected,
        selectedColor: colors.onSecondaryContainer,
        selectedTileColor: colors.secondaryContainer,
        enabled: onTap != null,
        leading: Opacity(opacity: onTap == null ? 0.4 : 1, child: leading),
        title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: subtitle == null
            ? null
            : Text(subtitle, maxLines: 2, overflow: TextOverflow.ellipsis),
        trailing: isSelected ? const Icon(Icons.check) : trailing,
        onTap: onTap,
      ),
    );
  }

  Widget _buildThumbnail(
    SingerAvatarAsset? asset, {
    IconData placeholder = Icons.person_off_outlined,
  }) => SizedBox.square(
    dimension: _thumbnailSize,
    child: asset == null
        ? Icon(placeholder)
        : Image.file(
            File(asset.path),
            key: ValueKey('${asset.path}:${asset.lastModified}'),
            fit: BoxFit.contain,
            cacheWidth:
                (_thumbnailSize * MediaQuery.devicePixelRatioOf(context) * 2)
                    .round(),
            errorBuilder: (_, _, _) => const Icon(Icons.broken_image_outlined),
          ),
  );
}

/// The single singers among [names]: `A`, `B` and `A/B` are two singers.
List<String> _singersOf(Iterable<String> names) {
  final singers = <String, String>{};
  for (final name in names) {
    for (final singer in SingerNames.parts(name)) {
      singers.putIfAbsent(SingerNames.key(singer), () => singer);
    }
  }
  return singers.values.toList();
}
