import 'package:bull_ui/src/feedback/bull_refresh_indicator.dart';
import 'package:material_ui/material_ui.dart';

/// Standard pull-to-refresh body.
///
/// Wraps [slivers] in a single [CustomScrollView] with always-scrollable
/// physics and a trailing `SliverFillRemaining` so the gesture is accepted
/// anywhere on screen, even over a bottom-pinned [bottomChild].
class BullPullableBody extends StatelessWidget {
  const BullPullableBody({
    super.key,
    this.indicatorKey,
    required this.onRefresh,
    required this.slivers,
    this.bottomChild,
    this.bottomInset = 0,
    this.showProgress = true,
    this.slowPlane,
    this.pinSlowPlane = false,
    this.markColor,
  });

  /// Forwarded to [BullRefreshIndicator.showProgress].
  final bool showProgress;

  /// Provides access to [BullRefreshIndicatorState.show].
  final GlobalKey<BullRefreshIndicatorState>? indicatorKey;

  /// Invoked on pull-to-refresh.
  final RefreshCallback onRefresh;

  /// The screen content slivers.
  final List<Widget> slivers;

  /// An optional header above [slivers] that moves more slowly than the body
  /// during a pull. The refresh mark appears in the gap after the header.
  final Widget? slowPlane;

  /// Whether [slowPlane] pins to the leading edge while scrolling.
  final bool pinSlowPlane;

  /// Overrides the default contrasting mark colour for a custom backdrop.
  final Color? markColor;

  /// Optional footer pinned to the bottom of the viewport.
  final Widget? bottomChild;

  /// Space reserved at the end of the scroll content, so the last sliver can
  /// be scrolled clear of a footer pinned over the body.
  final double bottomInset;

  @override
  Widget build(BuildContext context) {
    final footer = bottomChild;
    return BullRefreshIndicator(
      indicatorKey: indicatorKey,
      onRefresh: onRefresh,
      showProgress: showProgress,
      slowPlane: slowPlane,
      markColor: markColor,
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          if (slowPlane != null) ...[
            BullRefreshHeaderSliver(pinned: pinSlowPlane),
            const BullRefreshGapSliver(),
          ],
          // A leading pinned header already cancels native iOS displacement.
          // Restore that displacement so it follows the rest of the body.
          for (var i = 0; i < slivers.length; i++)
            if (slivers[i] case PinnedHeaderSliver(:final child?, :final key)
                when i == 0 && slowPlane == null)
              BullRefreshHeaderSliver(key: key, pinned: true, child: child)
            else
              slivers[i],
          if (bottomInset > 0)
            SliverToBoxAdapter(child: SizedBox(height: bottomInset)),
          SliverFillRemaining(
            hasScrollBody: false,
            child: footer == null
                ? const SizedBox.shrink()
                : BullRefreshFooter(child: footer),
          ),
        ],
      ),
    );
  }
}
