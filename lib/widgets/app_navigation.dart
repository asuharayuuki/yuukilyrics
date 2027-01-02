import 'package:flutter/material.dart';

import '../l10n/l10n.dart';

/// The way between the pages of the app: a navigation rail that is always
/// there on a large screen, and a drawer on others.
class AppNavigation extends StatelessWidget {
  final int selectedPage;
  final ValueChanged<int> onPageSelected;
  final VoidCallback onAbout;

  /// Builds the page. Its Scaffold takes the drawer, which is null next to
  /// the rail.
  final Widget Function(BuildContext context, Widget? drawer) builder;

  const AppNavigation({
    super.key,
    required this.selectedPage,
    required this.onPageSelected,
    required this.onAbout,
    required this.builder,
  });

  /// Wide enough for the rail. A phone on its side is as wide, but too low
  /// to count as large.
  static bool isLargeScreen(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    return size.width >= 840 && size.height >= 480;
  }

  /// The rail has room only for a short label.
  static List<
    ({IconData icon, IconData selectedIcon, String label, String shortLabel})
  >
  _pages(BuildContext context) => [
    (
      icon: Icons.timer_outlined,
      selectedIcon: Icons.timer,
      label: context.l10n.timingEditor,
      shortLabel: context.l10n.timingEditorShort,
    ),
    (
      icon: Icons.movie_creation_outlined,
      selectedIcon: Icons.movie_creation,
      label: context.l10n.assExport,
      shortLabel: context.l10n.assExport,
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final isLarge = isLargeScreen(context);
    // The page stays in the same place of the tree, so that it keeps its
    // state when the window is resized.
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        isLarge ? _buildRail(context) : const SizedBox.shrink(),
        Expanded(
          child: MediaQuery.removePadding(
            context: context,
            removeLeft: isLarge,
            child: Builder(
              builder: (context) =>
                  builder(context, isLarge ? null : _buildDrawer(context)),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildRail(BuildContext context) => NavigationRail(
    selectedIndex: selectedPage,
    onDestinationSelected: onPageSelected,
    labelType: NavigationRailLabelType.all,
    destinations: [
      for (final page in _pages(context))
        NavigationRailDestination(
          icon: Icon(page.icon),
          selectedIcon: Icon(page.selectedIcon),
          label: Text(page.shortLabel),
        ),
    ],
    trailingAtBottom: true,
    trailing: Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: IconButton(
        tooltip: context.l10n.aboutApp,
        icon: const Icon(Icons.info_outline),
        onPressed: onAbout,
      ),
    ),
  );

  Widget _buildDrawer(BuildContext context) {
    final pages = _pages(context);
    return Builder(
      builder: (context) => NavigationDrawer(
        selectedIndex: selectedPage,
        onDestinationSelected: (index) {
          Navigator.pop(context); // close drawer
          index < pages.length ? onPageSelected(index) : onAbout();
        },
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(28, 24, 28, 16),
            child: Text(
              'yuukilyrics',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
          ),
          for (final page in pages)
            NavigationDrawerDestination(
              icon: Icon(page.icon),
              selectedIcon: Icon(page.selectedIcon),
              label: Text(page.label),
            ),
          const Divider(),
          NavigationDrawerDestination(
            icon: const Icon(Icons.info_outline),
            label: Text(context.l10n.aboutApp),
          ),
        ],
      ),
    );
  }
}
