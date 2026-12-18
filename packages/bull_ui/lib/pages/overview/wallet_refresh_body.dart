import 'package:bull_ui/bull_ui.dart';

/// Shows foreground work without turning an automatic refresh into a pull.
class WalletRefreshBody extends StatefulWidget {
  final bool isRefreshing;
  final Future<void> Function() waitForRefresh;
  final Future<void> Function() onRefresh;
  final List<Widget> slivers;
  final Widget? slowPlane;
  final bool pinSlowPlane;
  final double bottomInset;

  /// Whether the pull draws a global line instead of the page's progress bars.
  final bool showProgress;

  const WalletRefreshBody({
    super.key,
    required this.isRefreshing,
    required this.waitForRefresh,
    required this.onRefresh,
    required this.slivers,
    this.slowPlane,
    this.pinSlowPlane = false,
    this.bottomInset = 0,
    this.showProgress = true,
  });

  /// Runs only the requested pull, without joining a foreground refresh.
  const WalletRefreshBody.pullOnly({
    super.key,
    required this.onRefresh,
    required this.slivers,
    this.slowPlane,
    this.showProgress = true,
  }) : isRefreshing = false,
       waitForRefresh = onRefresh,
       pinSlowPlane = false,
       bottomInset = 0;

  @override
  State<WalletRefreshBody> createState() => _WalletRefreshBodyState();
}

class _WalletRefreshBodyState extends State<WalletRefreshBody> {
  final _indicatorKey = GlobalKey<BullRefreshIndicatorState>();
  bool _showingExistingRefresh = false;

  @override
  void initState() {
    super.initState();
    _showRefresh();
  }

  @override
  void didUpdateWidget(WalletRefreshBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.isRefreshing && widget.isRefreshing) _showRefresh();
  }

  void _showRefresh() {
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted || !widget.isRefreshing || _showingExistingRefresh) return;
      final indicator = _indicatorKey.currentState;
      if (indicator == null) return;
      // show() invokes onRefresh after its entrance animation. Keep this flag
      // until that delayed callback completes.
      _showingExistingRefresh = true;
      try {
        await indicator.show(showFeedback: false);
      } finally {
        _showingExistingRefresh = false;
      }
    });
  }

  @override
  Widget build(BuildContext context) => BullPullableBody(
    indicatorKey: _indicatorKey,
    onRefresh: () =>
        _showingExistingRefresh ? widget.waitForRefresh() : widget.onRefresh(),
    bottomInset: widget.bottomInset,
    slowPlane: widget.slowPlane,
    pinSlowPlane: widget.pinSlowPlane,
    showProgress: widget.showProgress,
    slivers: widget.slivers,
  );
}
