import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../activity/pending_transaction_view.dart';

/// The two presentations of a resolved transaction. The caller owns view
/// selection, including motion preferences and whether leaving is allowed.
class TransactionDetailsPageView extends StatefulWidget {
  const TransactionDetailsPageView({
    super.key,
    required this.details,
    required this.onClose,
    required this.showingStatus,
    this.paymentStatus,
    this.statusBottom,
    this.switcher,
  });

  final Widget details;
  final VoidCallback? onClose;
  final bool showingStatus;
  final TransactionPaymentStatusData? paymentStatus;
  final Widget? statusBottom;
  final Widget? switcher;

  @override
  State<TransactionDetailsPageView> createState() =>
      _TransactionDetailsPageViewState();
}

class _TransactionDetailsPageViewState
    extends State<TransactionDetailsPageView> {
  // Don't build a scene until it has been shown. Once mounted, keep the scene
  // across tab changes, but stop its ticker while it is hidden.
  bool _statusBuilt = false;

  @override
  Widget build(BuildContext context) {
    final showingStatus = widget.showingStatus;
    if (showingStatus) _statusBuilt = true;
    final status = widget.paymentStatus;
    return BullPaymentViews(
      showingStatus: showingStatus,
      switcher: widget.switcher,
      views: IndexedStack(
        sizing: StackFit.expand,
        index: showingStatus ? 0 : 1,
        children: [
          TickerMode(
            enabled: showingStatus,
            child: status == null || !_statusBuilt
                ? const SizedBox.shrink()
                : TransactionPaymentStatusView(
                    data: status,
                    onClose: widget.onClose,
                    bottom: widget.statusBottom,
                  ),
          ),
          TickerMode(enabled: !showingStatus, child: widget.details),
        ],
      ),
    );
  }
}

/// The Details tab for a transaction, resolved or loading. The app supplies
/// any feature-specific notices, actions and recovery controls as slots.
class TransactionDetailsContent extends StatelessWidget {
  const TransactionDetailsContent({
    super.key,
    required this.title,
    required this.onClose,
    required this.status,
    required this.amount,
    required this.details,
    required this.addNoteLabel,
    this.onAddNote,
    this.onRefresh,
    this.isLoading = false,
    this.isIncoming = false,
    this.isSwap = false,
    this.working = false,
    this.error,
    this.header = const [],
    this.afterStatus = const [],
    this.beforeDetails = const [],
    this.afterDetails = const [],
    this.beforeNote,
    this.afterNote,
  });

  final String title;
  final VoidCallback? onClose;
  final Widget status;
  final Widget amount;
  final Widget details;
  final String addNoteLabel;
  final VoidCallback? onAddNote;
  final Future<void> Function()? onRefresh;
  final bool isLoading;
  final bool isIncoming;
  final bool isSwap;
  final bool working;
  final ({String message, String retryLabel})? error;
  final List<Widget> header;
  final List<Widget> afterStatus;
  final List<Widget> beforeDetails;
  final List<Widget> afterDetails;
  final Widget? beforeNote;
  final Widget? afterNote;

  @override
  Widget build(BuildContext context) {
    final loadError = error;
    return BullTransactionDetailsPage(
      title: title,
      isLoading: isLoading,
      isIncoming: isIncoming,
      isSwap: isSwap,
      handlesBack: false,
      onClose: onClose,
      onRefresh: onRefresh,
      errorContent: loadError == null
          ? null
          : Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: BullErrorState(
                  message: loadError.message,
                  retryLabel: loadError.retryLabel,
                  onRetry: onRefresh,
                ),
              ),
            ),
      appBarBottom: _progressBar(context, working),
      header: header,
      status: status,
      afterStatus: afterStatus,
      amount: amount,
      beforeDetails: beforeDetails,
      details: details,
      afterDetails: afterDetails,
      footer: [
        ?beforeNote,
        if (isLoading)
          const BullShimmerLine(height: 40)
        else
          BullButton.secondary(label: addNoteLabel, onPressed: onAddNote),
        const Gap(16),
        ?afterNote,
      ],
    );
  }
}

/// The brief loading page before Details or Status can be selected, or the
/// waiting page for a broadcast whose transaction has not loaded yet.
class TransactionDetailsWaitingView extends StatelessWidget {
  const TransactionDetailsWaitingView({
    super.key,
    required this.title,
    required this.onClose,
    this.showLoader = false,
    this.waitingMessage,
    this.working = false,
    this.retry,
  });

  final String title;
  final VoidCallback? onClose;
  final bool showLoader;
  final String? waitingMessage;
  final bool working;
  final Widget? retry;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      forceMaterialTransparency: true,
      automaticallyImplyLeading: false,
      flexibleSpace: BullTopBar(title: title, onAction: onClose),
      bottom: waitingMessage == null
          ? const PreferredSize(
              preferredSize: Size.fromHeight(3),
              child: SizedBox.shrink(),
            )
          : _progressBar(context, working),
    ),
    body: switch (waitingMessage) {
      final message? => Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(message, textAlign: TextAlign.center),
            if (retry case final widget?) ...[const Gap(16), widget],
          ],
        ),
      ),
      null when showLoader => const Center(child: BullLoader.large()),
      null => null,
    },
  );
}

PreferredSizeWidget _progressBar(BuildContext context, bool working) =>
    PreferredSize(
      preferredSize: const Size.fromHeight(3),
      child: BullFadingLinearProgress(
        trigger: working,
        backgroundColor: context.bull.onPrimary,
        foregroundColor: context.bull.primary,
      ),
    );
