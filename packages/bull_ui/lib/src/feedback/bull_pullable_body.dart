part of 'bull_refresh_indicator.dart';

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

  /// Keeps a decorative layer inside [slowPlane] still during a pull, while
  /// letting it scroll normally with the header at rest.
  static Widget stationaryBackdrop({required Widget child}) =>
      _StationaryRefreshBackdrop(child: child);

  @override
  Widget build(BuildContext context) {
    final footer = bottomChild;
    return BullRefreshIndicator._forPullableBody(
      slowPlane,
      key: indicatorKey,
      onRefresh: onRefresh,
      showProgress: showProgress,
      markColor: markColor,
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          if (slowPlane != null) ...[
            _RefreshHeaderSliver(pinned: pinSlowPlane),
            const _RefreshGapSliver(),
          ],
          // A leading pinned header already cancels native iOS displacement.
          // Restore that displacement so it follows the rest of the body.
          for (var i = 0; i < slivers.length; i++)
            if (slivers[i] case PinnedHeaderSliver(:final child?, :final key)
                when i == 0 && slowPlane == null)
              _RefreshHeaderSliver(key: key, pinned: true, child: child)
            else
              slivers[i],
          if (bottomInset > 0)
            SliverToBoxAdapter(child: SizedBox(height: bottomInset)),
          SliverFillRemaining(
            hasScrollBody: false,
            child: footer == null
                ? const SizedBox.shrink()
                : _RefreshFooter(child: footer),
          ),
        ],
      ),
    );
  }
}

class _StationaryRefreshBackdrop extends StatelessWidget {
  final Widget child;

  const _StationaryRefreshBackdrop({required this.child});

  @override
  Widget build(BuildContext context) {
    final planes = context.dependOnInheritedWidgetOfExactType<_RefreshPlanes>();
    final offset = (planes?.offset ?? 0) * .25;
    return Transform.translate(offset: Offset(0, -offset), child: child);
  }
}
