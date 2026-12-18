import 'package:bull_exchange/src/buy/domain/buy_payjoin_window.dart';
import 'package:bull_exchange/src/buy/presentation/buy_flow.dart';
import 'package:bull_exchange/src/buy/accelerate_transaction_list_tile.dart';
import 'package:bull_exchange/src/exchange_l10n.dart';
import 'package:bull_exchange/src/payin/views/exchange_order_result.dart';
import 'package:bull_ui/bull_ui.dart'
    show
        BullAsyncStatus,
        BullAsyncStatusState,
        BullCountdown,
        BullAmountSign,
        BullTypographyX,
        Gap;
import 'package:exchange/exchange.dart';
import 'package:exchange/steps.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart' show BitcoinUnit;

/// The confirmed buy: the page hands off to the order's transaction details,
/// whose Status | Details bar owns the payout status. It keeps what the
/// details do not show first: the payjoin outcome while it applies, the
/// scheduled payout countdown, and Accelerate while a bitcoin payout is still
/// batched.
class BuyDoneView extends StatefulWidget {
  const BuyDoneView({
    super.key,
    required this.done,
    required this.unit,
    required this.now,
    required this.onClose,
    required this.openOrder,
    required this.onAccelerate,
  });

  final BuyDone done;
  final BitcoinUnit unit;
  final DateTime Function() now;
  final VoidCallback onClose;
  final void Function(Order order) openOrder;
  final void Function(String orderId) onAccelerate;

  @override
  State<BuyDoneView> createState() => _BuyDoneViewState();
}

class _BuyDoneViewState extends State<BuyDoneView> {
  @override
  void initState() {
    super.initState();
    // Once per page, after the first frame so the push is not started
    // mid-build: payout-watch updates rebuild the page without re-running
    // this, so the hand-off navigates exactly once.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.openOrder(widget.done.order);
    });
  }

  @override
  Widget build(BuildContext context) {
    final done = widget.done;
    final unit = widget.unit;
    final now = widget.now;
    final onClose = widget.onClose;
    final onAccelerate = widget.onAccelerate;
    final order = done.order;
    final payoutTime = order.scheduledPayoutTime;
    final failed = switch (done.watch) {
      WatchFailed() => true,
      WatchWatching() ||
      WatchPaused() ||
      WatchDone() ||
      WatchReceipt() ||
      WatchUnreadable() ||
      WatchTimedOut() ||
      WatchSessionEnded() ||
      WatchLeft() => false,
    };
    // The payout is still followed from the transaction details.
    final stale = switch (done.watch) {
      WatchUnreadable() || WatchTimedOut() => true,
      WatchWatching() ||
      WatchPaused() ||
      WatchDone() ||
      WatchReceipt() ||
      WatchFailed() ||
      WatchSessionEnded() ||
      WatchLeft() => false,
    };
    final payoutPending =
        order.payoutStatus != OrderPayoutStatus.completed && !failed;
    return ExchangeOrderResult(
      order: order,
      title: order.isCompleted()
          ? context.loc.detailsBoughtBitcoin
          : context.loc.detailsBitcoinPurchase,
      status: failed
          ? context.loc.buyPayoutFailed
          : payoutPending
          ? context.loc.buyPayoutStillPending
          : '',
      amount: exchangeDetailsBitcoin(context, order.payoutAmount, unit: unit),
      unit: unit.code.toUpperCase(),
      fiat: exchangeDetailsFiat(
        context,
        order.payinAmount,
        order.payinCurrency,
      ),
      sign: BullAmountSign.credit,
      onClose: onClose,
      message: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          BullAsyncStatus(
            state: switch (order.payjoinOutcome) {
              OrderPayjoinOutcome.none => BullAsyncStatusState.hidden,
              // Past its window the payout goes out as an ordinary
              // transaction, which the exchange reports only once sent.
              OrderPayjoinOutcome.inProgress
                  when !order.isAwaitingPayjoinAt(now()) =>
                BullAsyncStatusState.hidden,
              OrderPayjoinOutcome.inProgress => BullAsyncStatusState.inProgress,
              OrderPayjoinOutcome.succeeded => BullAsyncStatusState.succeeded,
              OrderPayjoinOutcome.plainSend => BullAsyncStatusState.fallback,
              OrderPayjoinOutcome.abandoned => BullAsyncStatusState.hidden,
            },
            inProgressLabel: context.loc.payjoinInProgress,
            succeededLabel: context.loc.payjoinSucceeded,
            fallbackLabel: context.loc.payjoinBuyRegularSend,
            inProgressColor: context.appColors.secondary,
            successColor: context.appColors.success,
            textStyle: context.bullType.body,
          ),
          if (payoutTime != null && payoutPending)
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  context.loc.buyPayoutWillBeSentIn,
                  style: context.bullType.body,
                  textAlign: TextAlign.center,
                ),
                const Gap(4),
                BullCountdown(until: payoutTime),
              ],
            ),
          if (failed)
            Text(
              context.loc.buyPayoutFailed,
              style: context.bullType.body.copyWith(
                color: context.appColors.error,
              ),
              textAlign: TextAlign.center,
            ),
          if (stale)
            Text(
              context.loc.buyPayoutStillPending,
              style: context.bullType.body.copyWith(
                color: context.appColors.outline,
              ),
              textAlign: TextAlign.center,
            ),
        ],
      ),
      // Only a bitcoin on-chain payout not sent yet can be accelerated.
      footer:
          order.bitcoinAddress != null &&
              order.transactionId == null &&
              payoutPending
          ? AccelerateTransactionListTile(
              orderId: order.orderId,
              onTap: () => onAccelerate(order.orderId),
            )
          : null,
    );
  }
}
