part of '../ass_export_screen.dart';

/// Start edge of row text: 16 (row inset) + 24 (icon) + 16 (gap).
const double _rowTextInset = 56;

/// End edge of row content, matching the Material 3 list item spec.
const double _rowEndInset = 24;

const double _cardRadius = 24;

/// Page width from which the sections stand in two columns.
const double _twoColumnWidth = 1000;

/// Radius of surfaces nested in a card (card radius minus its 8 px inset).
const double _innerRadius = 16;

/// What the export page and the pages that open from it are made of.
///
/// Every setting is built from the same pieces so that insets, type scale and
/// icon placement line up: a section header, a tonal card, and Material 3
/// list rows ([icon] title / supporting text [trailing]). Controls that need
/// more room (sliders, text fields, menus) sit below their row, indented to
/// the title's start edge.
mixin _SettingRows<T extends StatefulWidget> on State<T> {
  InputDecorationTheme get _fieldDecorationTheme => InputDecorationTheme(
    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
  );

  Widget _buildColumn(List<Widget> sections) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final (index, section) in sections.indexed) ...[
        if (index > 0) const SizedBox(height: 24),
        section,
      ],
    ],
  );

  Widget _buildSection({
    required String title,
    required List<Widget> children,
    EdgeInsetsGeometry contentPadding = const EdgeInsets.symmetric(vertical: 8),
  }) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: Text(
            title,
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w600,
              color: theme.colorScheme.primary,
            ),
          ),
        ),
        Card(
          elevation: 0,
          margin: EdgeInsets.zero,
          color: theme.colorScheme.surfaceContainerLow,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(_cardRadius),
          ),
          child: Padding(
            padding: contentPadding,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: children,
            ),
          ),
        ),
      ],
    );
  }

  /// A Material 3 list row. Rows with [onTap] and no other trailing widget
  /// get a chevron. [below] holds a control that needs the full row width.
  /// A [warning] takes the place of [subtitle].
  Widget _buildSettingTile({
    required IconData icon,
    required String title,
    String? subtitle,
    String? warning,
    Widget? trailing,
    VoidCallback? onTap,
    Widget? below,
  }) {
    final theme = Theme.of(context);
    final tile = ListTile(
      leading: warning == null
          ? Icon(icon)
          : Icon(Icons.warning_amber_rounded, color: theme.colorScheme.error),
      title: Text(title),
      subtitle: warning != null
          ? Text(warning, style: TextStyle(color: theme.colorScheme.error))
          : subtitle == null
          ? null
          : Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing:
          trailing ??
          (onTap == null
              ? null
              : Icon(
                  Icons.chevron_right,
                  color: theme.colorScheme.onSurfaceVariant,
                )),
      onTap: onTap,
    );
    if (below == null) return tile;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        tile,
        Padding(
          padding: const EdgeInsets.fromLTRB(
            _rowTextInset,
            0,
            _rowEndInset,
            12,
          ),
          child: below,
        ),
      ],
    );
  }

  /// [trailing] sits after the value. A [derived] value is shown muted, since
  /// the app chose it.
  Widget _buildSliderSetting({
    required IconData icon,
    required String title,
    required String valueLabel,
    required double value,
    required double min,
    required double max,
    required int divisions,
    required ValueChanged<double> onChanged,
    Widget? trailing,
    bool derived = false,
  }) {
    final theme = Theme.of(context);
    final valueText = Text(
      valueLabel,
      style: theme.textTheme.labelLarge?.copyWith(
        color: derived
            ? theme.colorScheme.onSurfaceVariant
            : theme.colorScheme.primary,
      ),
    );
    return _buildSettingTile(
      icon: icon,
      title: title,
      trailing: trailing == null
          ? valueText
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [valueText, const SizedBox(width: 8), trailing],
            ),
      below: OverlayPortalSemanticsBoundary(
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
    );
  }

  Widget _buildSwitchSetting({
    required IconData icon,
    required String title,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    return SwitchListTile(
      secondary: Icon(icon),
      title: Text(title),
      value: value,
      onChanged: onChanged,
    );
  }

  /// Inset to the row text so dividers group rows rather than slice the card.
  Widget _buildDivider() {
    return Divider(
      height: 1,
      indent: _rowTextInset,
      endIndent: _rowEndInset,
      color: Theme.of(
        context,
      ).colorScheme.outlineVariant.withValues(alpha: 0.5),
    );
  }

  PreviewColorValue _previewColorValue(AssColorValue value) =>
      PreviewColorValue(
        color0: value.color0,
        color100: value.color100,
        isGradient: value.isGradient,
      );
}
