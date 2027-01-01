import 'package:flutter/material.dart';

import '../l10n/l10n.dart';

/// The way between the pages of the app: a narrow sidebar that is always
/// there on a large screen, and a drawer on others.
class AppNavigation extends StatelessWidget {
  static const double sidebarWidth = 56;

  final int selectedPage;
  final ValueChanged<int> onPageSelected;
  final VoidCallback onAbout;

  /// Builds the page. Its Scaffold takes the drawer, which is null next to
  /// the sidebar.
  final Widget Function(BuildContext context, Widget? drawer) builder;

  const AppNavigation({
    super.key,
    required this.selectedPage,
    required this.onPageSelected,
    required this.onAbout,
    required this.builder,
  });

  /// Wide enough for the sidebar. A phone on its side is as wide, but too low
  /// to count as large.
  static bool isLargeScreen(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    return size.width >= 840 && size.height >= 480;
  }

  static List<({IconData icon, String label})> _pages(BuildContext context) => [
    (icon: Icons.timer, label: context.l10n.timingEditor),
    (icon: Icons.movie_creation, label: context.l10n.assExport),
  ];

  @override
  Widget build(BuildContext context) {
    final isLarge = isLargeScreen(context);
    // The page stays in the same place of the tree, so that it keeps its
    // state when the window is resized.
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        isLarge ? _buildSidebar(context) : const SizedBox.shrink(),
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

  Widget _buildSidebar(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Material(
      color: colorScheme.surface,
      child: SafeArea(
        right: false,
        child: SizedBox(
          width: sidebarWidth,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(
              children: [
                for (final (index, page) in _pages(context).indexed)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: IconButton(
                      isSelected: index == selectedPage,
                      tooltip: page.label,
                      icon: Icon(page.icon),
                      style: index == selectedPage
                          ? IconButton.styleFrom(
                              backgroundColor: colorScheme.secondaryContainer,
                              foregroundColor: colorScheme.onSecondaryContainer,
                            )
                          : null,
                      onPressed: () => onPageSelected(index),
                    ),
                  ),
                const Spacer(),
                IconButton(
                  tooltip: context.l10n.aboutApp,
                  icon: const Icon(Icons.info_outline),
                  onPressed: onAbout,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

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
