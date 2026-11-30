import 'package:flutter/widgets.dart';

/// Keeps the semantics of a widget built on an always-visible [OverlayPortal]
/// (such as [Slider], whose value-indicator portal is always shown) attached
/// to the semantics tree.
///
/// [OverlayPortal] moves its overlay child's semantics node from the
/// [Overlay] to a "traversal parent" node that carries the portal's
/// identifier. The framework (as of Flutter 3.50) drops the overlay child from
/// the Overlay's children even when no traversal parent is present, which
/// leaves the node listed by no parent. The desktop accessibility bridge then
/// rejects the whole semantics update, logging:
///
/// ```
/// Failed to update ui::AXTree, error: N will not be in the tree and is not the new root
/// ```
///
/// The traversal parent goes missing in two ways, and this widget prevents
/// both:
///
/// * Its identifier sits on a non-boundary [Semantics] that is folded into
///   the nearest semantics node, and a node keeps only the first identifier
///   it receives. Two portals folded into one node (two sliders in a card)
///   lose the second. The [Semantics] container gives each portal its own
///   node.
/// * An ancestor removes the portal's semantics while the overlay child, which
///   lives in a distant [Overlay], keeps its own. A dialog's fade-in
///   starts at opacity 0, which drops the dialog's semantics on its first
///   frame. The local [Overlay] keeps the overlay child inside the same
///   subtree, so it is shown or hidden together with its parent.
///
/// The value indicator still follows the thumb (it is positioned with a
/// [CompositedTransformFollower]) and is not clipped, so it looks the same.
class OverlayPortalSemanticsBoundary extends StatelessWidget {
  const OverlayPortalSemanticsBoundary({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    child: Overlay.wrap(
      clipBehavior: Clip.none,
      alwaysSizeToContent: true,
      child: child,
    ),
  );
}
