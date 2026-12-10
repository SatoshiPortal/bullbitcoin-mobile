import 'dart:async';

import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart' show MaterialLocalizations;

/// Shows foreground work without turning an automatic refresh into a pull.
class WalletRefreshBody extends StatefulWidget {
  final bool isRefreshing;
  final Future<void> Function() waitForRefresh;
  final Future<void> Function() onRefresh;
  final List<Widget> slivers;
  final double bottomInset;
  final bool _showProgress;

  const WalletRefreshBody({
    super.key,
    required this.isRefreshing,
    required this.waitForRefresh,
    required this.onRefresh,
    required this.slivers,
    this.bottomInset = 0,
  }) : _showProgress = false;

  /// Retains the standard progress line when the screen has no external pull
  /// indicator to mirror.
  const WalletRefreshBody.pullOnly({
    super.key,
    required this.onRefresh,
    required this.slivers,
  }) : isRefreshing = false,
       waitForRefresh = onRefresh,
       bottomInset = 0,
       _showProgress = true;

  @override
  State<WalletRefreshBody> createState() => _WalletRefreshBodyState();
}

class _WalletRefreshBodyState extends State<WalletRefreshBody> {
  final _indicatorKey = GlobalKey<RefreshIndicatorState>();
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
      // until the entire indicator cycle ends, including that delayed callback.
      _showingExistingRefresh = true;
      try {
        await indicator.show();
      } finally {
        _showingExistingRefresh = false;
      }
    });
  }

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    customSemanticsActions: {
      CustomSemanticsAction(
        label: MaterialLocalizations.of(context).refreshIndicatorSemanticLabel,
      ): () =>
          unawaited(_indicatorKey.currentState?.show()),
    },
    child: BullPullableBody(
      indicatorKey: _indicatorKey,
      onRefresh: () => _showingExistingRefresh
          ? widget.waitForRefresh()
          : widget.onRefresh(),
      bottomInset: widget.bottomInset,
      showProgress: widget._showProgress,
      slivers: widget.slivers,
    ),
  );
}
