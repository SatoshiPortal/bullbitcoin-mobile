import 'dart:async';

import 'package:address_view/address_view.dart' show AddressViewer;
import 'package:bull_exchange/src/exchange_l10n.dart';
import 'package:bull_exchange/src/payin/payin_l10n.dart';
import 'package:bull_exchange/src/payin/payin_runner.dart';
import 'package:bull_exchange/src/steps_l10n.dart';
import 'package:bull_exchange/src/widgets/flow_status_view.dart';
import 'package:bip21_uri/bip21_uri.dart';
import 'package:bull_exchange/src/payin/exchange_liquid_asset.dart';
import 'package:bull_ui/bull_ui.dart'
    show
        BullActionStack,
        BullAmountHero,
        BullCountdown,
        BullPageShell,
        BullQrCode,
        BullSnackBar,
        BullSpacing,
        BullStackAction,
        BullStatusDot,
        BullStatusTone,
        BullThemeX,
        BullTypographyX,
        Gap;
import 'package:flutter/services.dart';
import 'package:exchange/exchange.dart';
import 'package:exchange/steps.dart';
import 'package:material_ui/material_ui.dart';

/// The page of a payin that is still running (sell and pay, composition §6
/// "Payin screen"). Terminal payin states are the flow's own pages. No page
/// offers a new send once a payin may be out: Verifying and Unverified only
/// look it up, Unseen resends the same signed transaction.
/// The copy of the external payin page; sell and pay ship their own.
typedef PayinExternalLabels = ({
  String refreshIn,
  String copyInvoice,
  String qrTitle,
});

class PayinView extends StatelessWidget {
  const PayinView({
    super.key,
    required this.title,
    required this.state,
    required this.onEvent,
    required this.onBack,
    required this.externalLabels,
  });

  final String title;

  /// The flow's back event; the app bar shows it on every payin page.
  final VoidCallback onBack;
  final PayinExternalLabels externalLabels;
  final PayinState<PayinSpend> state;
  final void Function(PayinEvent<PayinSpend> event) onEvent;

  @override
  Widget build(BuildContext context) {
    FlowAction retry() =>
        FlowAction(context.loc.retry, () => onEvent(const PayinRetryPressed()));
    FlowAction back() => FlowAction(
      context.loc.cancel,
      () => onEvent(const PayinBackPressed()),
      primary: false,
    );
    FlowStatusView page({
      String? headline,
      String? message,
      bool busy = false,
      bool isError = false,
      List<FlowAction> actions = const [],
    }) => FlowStatusView(
      title: title,
      onBack: onBack,
      headline: headline,
      message: message,
      busy: busy,
      isError: isError,
      actions: actions,
    );
    return switch (state) {
      PayinBuilding() || PayinBroadcasting() => page(
        headline: context.loc.exchangePayinSending,
        busy: true,
      ),
      PayinWriteRefused(:final refusal) => page(
        message: refusal.toTranslated(context),
        isError: true,
        actions: [retry(), back()],
      ),
      PayinSendFailed(:final problem) => page(
        headline: context.loc.exchangePayinNotSent,
        message: problem.toTranslated(context),
        isError: true,
        actions: [retry(), back()],
      ),
      PayinRechecking() => page(
        message: context.loc.exchangeStepVerifying,
        busy: true,
      ),
      PayinRecheckFailed(:final problem) => page(
        message: problem.toTranslated(context),
        isError: true,
        actions: [retry(), back()],
      ),
      PayinPayjoinNegotiating() => page(
        headline: context.loc.exchangePayinPayjoinNegotiating,
        busy: true,
      ),
      PayinPayjoinPaused() => page(
        headline: context.loc.exchangePayinPayjoinPaused,
        actions: [retry()],
      ),
      PayinVerifying() => page(
        headline: context.loc.exchangePaymentOutcomeUnknownChecking,
        busy: true,
      ),
      PayinUnseen(:final txid) => page(
        headline: context.loc.exchangePayinUnseen,
        message: txid,
        actions: [
          FlowAction(
            context.loc.exchangePayinResend,
            () => onEvent(const PayinResendPressed()),
          ),
          FlowAction(
            context.loc.exchangeStepCheckAgain,
            () => onEvent(const PayinRetryPressed()),
            primary: false,
          ),
        ],
      ),
      PayinUnverified(:final txid, :final problem) => page(
        headline: context.loc.exchangeStepUnverified,
        message: [problem.toTranslated(context), ?txid].join('\n'),
        isError: true,
        actions: [
          FlowAction(
            context.loc.exchangeStepCheckAgain,
            () => onEvent(const PayinRetryPressed()),
          ),
        ],
      ),
      PayinWatching(:final txid, :final watch) => switch (watch) {
        WatchUnreadable() || WatchTimedOut() => page(
          headline: context.loc.exchangePaymentSentRefreshingOrder,
          message: [context.loc.exchangeStepTimedOut, ?txid].join('\n'),
          actions: [
            FlowAction(
              context.loc.exchangeStepCheckAgain,
              () => onEvent(const PayinWatchEvent(WatchRetryPressed())),
            ),
            FlowAction(
              context.loc.exchangePaymentSentLeave,
              () => onEvent(const PayinWatchEvent(WatchLeavePressed())),
              primary: false,
            ),
          ],
        ),
        WatchWatching() ||
        WatchPaused() ||
        WatchDone() ||
        WatchReceipt() ||
        WatchFailed() ||
        WatchSessionEnded() ||
        WatchLeft() => page(
          headline: context.loc.exchangePaymentSentRefreshingOrder,
          message: txid,
          busy: true,
        ),
      },
      PayinExternal(:final order, :final target) => _ExternalPayin(
        title: title,
        labels: externalLabels,
        order: order,
        target: target,
        onBack: () => onEvent(const PayinBackPressed()),
      ),
      PayinExternalLeaving() => page(
        headline: context.loc.exchangePayinLeaveTitle,
        message: context.loc.exchangePayinLeaveMessage,
        actions: [
          FlowAction(
            context.loc.exchangePayinStay,
            () => onEvent(const PayinLeaveCancelled()),
          ),
          FlowAction(
            context.loc.exchangePaymentSentLeave,
            () => onEvent(const PayinLeaveConfirmed()),
            primary: false,
          ),
        ],
      ),
      PayinCompleted() ||
      PayinRefusedByExchange() ||
      PayinQuoteLapsed() ||
      PayinOrderEnded() ||
      PayinDepositRefused() ||
      PayinLeft() ||
      PayinLeftPending() ||
      PayinSessionEnded() => page(busy: true),
    };
  }
}

/// Pay the order from another wallet: the deposit of the order's rail and
/// the amount. The order watch runs meanwhile; Back asks first (PAY-4).
class _ExternalPayin extends StatelessWidget {
  const _ExternalPayin({
    required this.title,
    required this.labels,
    required this.order,
    required this.target,
    required this.onBack,
  });

  final String title;
  final PayinExternalLabels labels;
  final Order order;
  final DepositTarget target;
  final VoidCallback onBack;

  /// What another wallet pays: a payment link with the amount on chain and
  /// on Liquid (with the L-BTC asset), the invoice itself on Lightning.
  String get _invoice => switch (target) {
    OnchainDeposit(:final address) => Bip21Uri(
      scheme: 'bitcoin',
      address: address,
      amount: order.payinAmount,
    ).toString(),
    LiquidDeposit(:final address) => ExchangeLiquidAsset.paymentUri(
      address: address,
      amountBtc: order.payinAmount,
      isTestnet: order.isTestnet,
    ),
    LightningInvoiceDeposit(:final invoice) => invoice,
  };

  @override
  Widget build(BuildContext context) {
    final deposit = switch (target) {
      OnchainDeposit(:final address) ||
      LiquidDeposit(:final address) => address,
      LightningInvoiceDeposit(:final invoice) => invoice,
    };
    void copyInvoice() {
      unawaited(Clipboard.setData(ClipboardData(text: _invoice)));
      BullSnackBar.show(context, message: context.loc.copiedToClipboard);
    }

    // Prototype `ex-sell-external`: how long the price holds, the exact
    // amount, the code and the deposit to pay, then copy and leave.
    return BullPageShell(
      title: title,
      onBack: onBack,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (order.confirmationDeadline case final deadline?)
            DefaultTextStyle.merge(
              style: context.bullType.caption.copyWith(
                color: context.bull.textMuted,
              ),
              child: Wrap(
                alignment: WrapAlignment.center,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(labels.refreshIn),
                  BullCountdown(
                    until: deadline,
                    textStyle: context.bullType.caption.copyWith(
                      color: context.bull.text,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
          const Gap(BullSpacing.xs),
          BullAmountHero(
            amount: '${order.payinAmount}',
            unit: order.payinCurrency,
            fiat: context.loc.exchangePayinExternalTitle,
          ),
          const Gap(BullSpacing.lg),
          Center(
            child: BullQrCode(
              data: _invoice,
              size: 200,
              semanticsLabel: labels.qrTitle,
            ),
          ),
          const Gap(BullSpacing.md),
          AddressViewer(deposit),
          const Gap(BullSpacing.sm),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const BullStatusDot(tone: BullStatusTone.warning),
              const Gap(BullSpacing.xs),
              Flexible(
                child: Text(
                  context.loc.exchangePayinExternalWaiting,
                  textAlign: TextAlign.center,
                  style: context.bullType.caption.copyWith(
                    color: context.bull.textMuted,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
      footer: BullActionStack(
        primary: BullStackAction(
          label: labels.copyInvoice,
          onPressed: copyInvoice,
        ),
        secondary: [
          BullStackAction(
            label: context.loc.exchangePaymentSentLeave,
            onPressed: onBack,
          ),
        ],
      ),
    );
  }
}
