import 'package:swaps/order_swaps.dart';
import 'package:primitives/primitives.dart'
    as chains
    show BitcoinNetwork, LiquidNetwork;
import 'package:silent/localizations.dart';
import 'package:silent/silent.dart' show SilentNavigation, spBroadcastPayment;
import 'package:address_view/address_view.dart' show AddressViewer;
import 'package:signers/signers.dart';
import 'package:send/src/payment/public/send_psbt_handoff.dart';

import 'dart:async';

import '../domain/send_source.dart';
import '../presentation/send_review.dart';
import '../domain/fixed_amount_wallet_choice_policy.dart';
import '../send_payment_ui.dart';
import '../widgets/send_payment_settings.dart';
import '../widgets/send_custom_fee_editor.dart';
import '../widgets/send_whole_balance_dialog.dart';
import '../domain/send_custom_fee_policy.dart';

import 'package:transactions/payment_status.dart';

import '../widgets/send_ark_routing_actions.dart';

import 'package:primitives/primitives.dart'
    show BitcoinUnit, FormatAmount, Sats;

import 'dart:math' as math;

import 'package:send/src/payment/domain/internal_recipient_policy.dart';
import 'package:send/src/payment/domain/bitcoin_recipient_list_policy.dart';

import 'package:fees/fees.dart';
import 'package:address_view/payment_destination.dart'
    show FullScreenScannerView;
import 'package:swaps/swaps.dart';
import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/pages.dart';
import 'package:send/src/send_localizations.dart';
import 'package:satoshifier/payment_request.dart'
    show
        Bip21PaymentRequest,
        Bolt11PaymentRequest,
        LiquidPaymentRequest,
        LnAddressPaymentRequest,
        PaymentRequest;
import 'package:bull_logger/bull_logger.dart';

import 'package:label_editor/label_editor.dart';
import 'package:send/src/payment/presentation/bloc/send_cubit.dart';
import 'package:send/src/payment/presentation/bloc/send_state.dart';
import 'package:send/src/payment/presentation/send_failure_l10n.dart';
import 'package:send/src/payment/presentation/send_wallet_view.dart';
import 'package:send/src/payment/widgets/recipient_fields.dart';
import 'package:transactions/routes.dart';
import 'package:send/send.dart';
import 'package:bitcoin_base/bitcoin_base.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:bull_pricer/bull_pricer.dart';
import 'package:bull_ui/bull_ui.dart'
    show
        BullActionStack,
        BullAmount,
        BullKeyboardActions,
        BullFieldAction,
        BullIcon,
        BullIcons,
        BullInlineTextButton,
        BullListGroup,
        BullListRow,
        BullListRowDensity,
        BullSpacing,
        BullSettingsEntryTile,
        BullAmountInput,
        BullAmountCurrency,
        BullAmountInputValue,
        BullAmountUnitToggle,
        BullAmountScope,
        showBullDropdownMenu,
        BullUiLocalizations,
        BullBorderedTile,
        BullBottomSheet,
        BullButton,
        BullConfirmDialog,
        BullTypographyX,
        BullDropdown,
        BullFadingLinearProgress,
        BullLoader,
        BullNotice,
        BullNoticeTone,
        BullStackAction,
        BullPaymentPhase,
        BullPickerItem,
        BullSegmented,
        BullSnackBar,
        BullText,
        BullTopBar,
        Gap,
        BullThemeX;
import 'package:go_router/go_router.dart';

part 'send_payment_binding.dart';

String _sendFlowTitle(BuildContext context) {
  final isSweep = context.select((SendCubit cubit) => cubit.state.isSweep);
  return isSweep ? context.loc.coinsSweepTitle : context.loc.sendTitle;
}

/// Back within Send. A Payjoin whose publication is unknown leaves the flow;
/// a send that is signing and broadcasting has nothing left to edit, so back
/// leaves to Home, as closing the sending page did, and the payment carries
/// on. Otherwise back edits the payment.
void _backWithinSend(BuildContext context) {
  final cubit = context.read<SendCubit>();
  if (cubit.state.hasUnknownPayjoinPublication) {
    unawaited(Navigator.maybePop(context));
  } else if (cubit.state.step == SendStep.sending) {
    SendPaymentUi.of(context).openHome(context);
  } else {
    cubit.backClicked();
  }
}

/// A plain Liquid payment signed here: confirmed on the same review as
/// Bitcoin. Swaps, several recipients, coin control and wallets that sign
/// elsewhere (the review has no PSBT or device action) keep the classic screens.
bool _isPlainLiquidPayment(SendState state, {required bool spMode}) =>
    !spMode &&
    state.selectedWallet?.isLiquid == true &&
    state.selectedWallet?.signsLocally == true &&
    state.selectedWallet?.isHardwareWallet == false &&
    !state.isChainSwap &&
    !state.isLightning &&
    state.lightningSwap == null &&
    state.chainSwap == null &&
    state.lightningOrder == null &&
    !state.hasMultipleRecipients &&
    !state.usesSelectedInputsOnly &&
    !state.isSweep;

/// Opens the Advanced settings of a classic send step. Given by the screen
/// owner, so a step hosted elsewhere states the dependency instead of looking
/// for its parent.
typedef SendAdvancedSettings = VoidCallback;

/// "To bcrt1qaq…ccyl" at the top of an amount step (prototype `s-amount`):
/// the recipient shortened, in ink on a muted line; [suffix] names the kind,
/// such as a Lightning invoice. Screen readers hear the whole recipient.
Widget _sendRecipientSummary(
  BuildContext context,
  String address, {
  String? suffix,
}) {
  final short = address.length > 16
      ? '${address.substring(0, 8)}…${address.substring(address.length - 4)}'
      : address;
  const marker = '\u0000';
  final parts = context.loc.sendToRecipient(marker).split(marker);
  final muted = context.bullType.caption.copyWith(
    color: context.bull.textMuted,
  );
  return Semantics(
    label: [context.loc.sendToRecipient(address), ?suffix].join(' · '),
    excludeSemantics: true,
    child: Text.rich(
      TextSpan(
        style: muted,
        children: [
          TextSpan(text: parts.first),
          TextSpan(
            text: short,
            style: context.bullType.mono.copyWith(
              fontSize: muted.fontSize,
              color: context.bull.text,
            ),
          ),
          if (parts.length > 1) TextSpan(text: parts.sublist(1).join()),
          if (suffix != null) TextSpan(text: ' · $suffix'),
        ],
      ),
      textAlign: TextAlign.center,
    ),
  );
}

class SendView extends StatefulWidget {
  const SendView({super.key});

  @override
  State<SendView> createState() => _SendViewState();
}

class _SendViewState extends State<SendView> {
  bool multipleRecipients = false;
  late final _SendPaymentSession _payment;
  bool _confirmInFlight = false;
  bool _expectsSwap = false;
  String? _previousTxId;
  bool _showAnimations = true;
  bool _animationsLoaded = false;
  late final Future<void> _animationsRead;
  bool _awaitingDetails = false;
  bool _awaitingPayjoinDetails = false;
  bool _awaitingSpDetails = false;

  /// A plain send whose details opened before its broadcast returned.
  PendingBroadcast? _pendingBroadcast;
  String? _baselineOrderId;
  String? _baselineOrderPayinTxId;
  String? _baselineSwapId;
  String? _baselineSwapSendTxId;

  @override
  void initState() {
    super.initState();
    final cubit = context.read<SendCubit>();
    _payment = _SendPaymentSession(
      cubit,
      _confirm,
      (state) => (
        value: multipleRecipients,
        onChanged: multipleRecipients || _canStartMultipleRecipients(state)
            ? _setMultipleRecipients
            : null,
      ),
    );
    _animationsRead = cubit.readShowPaymentAnimations().then((enabled) {
      _showAnimations = enabled;
      _animationsLoaded = true;
    });
  }

  Future<void> _confirm() async {
    final cubit = context.read<SendCubit>();
    if (_confirmInFlight) return;
    _confirmInFlight = true;
    // Each confirmation is a fresh attempt: a payjoin or Silent Payments
    // handoff left pending by an earlier one must not decide where this one
    // hands off.
    _awaitingPayjoinDetails = false;
    _awaitingSpDetails = false;
    if (!_animationsLoaded) await _animationsRead;
    if (!mounted) {
      _confirmInFlight = false;
      return;
    }
    final sp = cubit.isSpMode;
    if (sp ||
        cubit.state.willAttemptPayjoin ||
        cubit.state.payjoinSender != null) {
      // A Payjoin send hands off to the transaction details as soon as its
      // session exists, which is when the confirmation starts: the details
      // screen owns the payment status behind its Status | Details bar.
      if (sp) {
        // A Silent Payments send has no session to hand off before the
        // broadcast: its txid is the first durable identity. From that moment
        // the payment details own the status, so this flow never shows its own
        // status or success screen.
        _previousTxId = cubit.state.txId;
        _awaitingSpDetails = true;
      } else {
        _awaitingPayjoinDetails = true;
      }
      try {
        await cubit.onConfirmTransactionClicked();
      } finally {
        _confirmInFlight = false;
        // The broadcast names the transaction in its last emission, so the
        // handoff runs once the confirmation has finished: the payment details
        // replace this flow instead of leaving its success screen behind.
        if (sp && mounted) _openSpDetails(cubit.state);
      }
      return;
    }
    _previousTxId = cubit.state.txId;
    final previousOrder = cubit.state.lightningOrder;
    final previousSwap = cubit.state.boltzSendSwap;
    _baselineOrderId = previousOrder?.localId;
    _baselineOrderPayinTxId = previousOrder?.localPayinTransactionId;
    _baselineSwapId = previousSwap?.id;
    _baselineSwapSendTxId = switch (previousSwap) {
      LnSendSwap(:final sendTxid) || ChainSwap(:final sendTxid) => sendTxid,
      _ => null,
    };
    _expectsSwap =
        cubit.state.sendType == SendType.lightning ||
        cubit.state.requireChainSwap ||
        cubit.state.lightningOrder != null ||
        cubit.state.boltzSendSwap != null;
    _awaitingDetails = true;
    // The details open on the tap itself: building and signing happen behind
    // their status, which waits at signing until the broadcast returns.
    _openPendingBroadcast(cubit.state);
    try {
      await cubit.onConfirmTransactionClicked();
    } finally {
      final heldReview = mounted && _holdsSwapFallback(cubit.state);
      _confirmInFlight = false;
      if (mounted) {
        final state = cubit.state;
        final opened = _openDetailsWithoutTransition(state);
        if (heldReview && !opened) {
          setState(() => _awaitingDetails = false);
        }
        // Finished without sending anything (a stale or abandoned build):
        // nothing is coming for the open details. A request that went out
        // reaches the network; its details keep waiting for the wallet.
        if (_pendingBroadcast?.stage.value == PendingBroadcastStage.signing &&
            _receipt(state) == null) {
          _failPendingBroadcast();
        }
        final uncertain = _isUncertain(state);
        if (_awaitingDetails &&
            (uncertain ||
                (state.failure != null && !_isPreBroadcastFailure(state)) ||
                (state.step == SendStep.confirm &&
                    _terminalPhase(state) == null))) {
          _awaitingDetails = false;
        }
      }
    }
  }

  /// Whether this attempt may have gone out without a receipt naming it. A
  /// receipt settles that question: a record left mid-write by a failure that
  /// followed the broadcast must not read as an unknown outcome.
  bool _isUncertain(SendState state) =>
      _receipt(state) == null &&
      (state.hasBroadcastFailure ||
          state.lightningOrder?.localStatus ==
              OrderSwapLocalStatus.broadcastUnknown);

  /// The transaction id this attempt's broadcast receipt gave, never one the
  /// state carried before it.
  String? _receipt(SendState state) {
    final txId = state.txId;
    if (txId == null || txId.isEmpty || txId == _previousTxId) return null;
    return txId;
  }

  /// With payment animations off, opens the details once, as soon as this
  /// attempt has broadcast evidence and the Send route is still current. An
  /// order or swap that already existed before the attempt never counts, and a
  /// failure before broadcast keeps the user in the flow with its error.
  bool _openDetailsWithoutTransition(SendState state) {
    if (_awaitingPayjoinDetails) {
      _openPayjoinDetails(state);
      return false;
    }
    if (_pendingBroadcast case final pending?) {
      _settlePendingBroadcast(pending, state);
      return false;
    }
    if (!_awaitingDetails || _isUncertain(state)) return false;
    if (!_hasBroadcastEvidence(state)) return false;
    final target = _detailsTarget(state);
    if (target == null) return false;
    _awaitingDetails = false;
    if (!mounted || ModalRoute.of(context)?.isCurrent == false) return false;
    unawaited(
      TransactionsNavigation.openDetails(
        context,
        target,
        returnHome: true,
        view: _showAnimations
            ? TransactionDetailsTab.status
            : TransactionDetailsTab.details,
        provenBroadcastIsLiquid: _receipt(state) == null
            ? null
            : state.selectedWallet?.isLiquid,
      ),
    );
    return true;
  }

  /// A plain send opens its details on the confirmation tap: the status view
  /// plays the payment from signing (or, with animations off, the details view
  /// waits), so nothing waits on the review. Swaps, orders, Payjoin and Silent
  /// Payments keep their own handoffs.
  void _openPendingBroadcast(SendState state) {
    final wallet = state.selectedWallet;
    if (_expectsSwap ||
        state.payjoinSender != null ||
        _payment.cubit.isSpMode ||
        wallet == null ||
        ModalRoute.of(context)?.isCurrent == false) {
      return;
    }
    final pending = PendingBroadcast(
      walletId: wallet.id,
      isLiquid: wallet.isLiquid,
      amountSat: state.reviewedAmountSat,
      feeSat: state.absoluteFees,
      recipient: state.reviewedRecipient,
      fromWallet: wallet.displayLabel(context),
    );
    _pendingBroadcast = pending;
    unawaited(
      TransactionsNavigation.openPendingBroadcast(
        context,
        pending,
        view: _showAnimations
            ? TransactionDetailsTab.status
            : TransactionDetailsTab.details,
      ),
    );
  }

  /// The broadcast of a send whose details already opened: the request going
  /// out lets the user leave them, its receipt names the transaction there,
  /// and a failure without a receipt closes them, back to the review and its
  /// error. The details close themselves: nothing here depends on the route.
  void _settlePendingBroadcast(PendingBroadcast pending, SendState state) {
    final receipt = _receipt(state);
    if (receipt != null && !_isUncertain(state)) {
      _awaitingDetails = false;
      pending.broadcast(receipt);
    } else if (state.failure != null || _isUncertain(state)) {
      _failPendingBroadcast();
    } else if (state.broadcastingTransaction) {
      // A plain send raises the flag right before its broadcast request.
      pending.sending();
    }
  }

  void _failPendingBroadcast() {
    _pendingBroadcast?.fail();
    _pendingBroadcast = null;
  }

  /// A Payjoin send hands off to the transaction details as soon as its
  /// session exists, which is during the confirmation: the details screen plays
  /// the payment status and owns both views behind its Status | Details bar, and
  /// its status label carries the aborted (plain-broadcast fallback) outcome.
  ///
  /// The target resolves the session from the original transaction id, which
  /// the sender knows before any broadcast and which cannot change; the payjoin
  /// transaction id only exists once the negotiation resolved. A sender's
  /// payjoin id is its BIP21 URI, which must stay out of the route, and the
  /// by-payjoin entry also lets the details screen sync a transaction the
  /// wallet has not indexed yet.
  void _openPayjoinDetails(SendState state) {
    final payjoin = state.payjoinSender;
    if (payjoin == null) return;
    if (!mounted || ModalRoute.of(context)?.isCurrent == false) return;
    _awaitingPayjoinDetails = false;
    unawaited(
      TransactionsNavigation.openDetails(
        context,
        TransactionDetailsTarget.payjoinByTxId(
          payjoin.originalTxId,
          walletId: payjoin.walletId,
        ),
        returnHome: true,
        view: _showAnimations
            ? TransactionDetailsTab.status
            : TransactionDetailsTab.details,
      ),
    );
  }

  /// A Silent Payments send hands off to its payment details as soon as the
  /// broadcast names the transaction. There is no session to show before it, so
  /// the txid is the first durable identity: the details page owns the payment
  /// status from there, and this flow never shows its own status or success
  /// screen.
  ///
  /// bwk reports the transaction in its own history only once its wallet sees
  /// it, so the handoff carries what the confirmed draft proved: the amount and
  /// fee the user reviewed, with the payment still unconfirmed.
  void _openSpDetails(SendState state) {
    if (!_awaitingSpDetails) return;
    final receipt = _receipt(state);
    final amount = state.confirmedAmountSat;
    final network = state.selectedWallet?.network;
    if (receipt == null ||
        amount == null ||
        network is! chains.BitcoinNetwork) {
      return;
    }
    _awaitingSpDetails = false;
    if (!mounted || ModalRoute.of(context)?.isCurrent == false) return;
    final fee = state.absoluteFees;
    SilentNavigation.openTransactionDetails(
      context,
      spBroadcastPayment(
        txid: receipt,
        amountSat: Sats.fromInt(amount),
        network: network,
        feeSat: fee == null ? null : Sats.fromInt(fee),
      ),
    );
  }

  /// True only when the broadcast belongs to the current confirmation.
  bool _hasBroadcastEvidence(SendState state) {
    final receipt = _receipt(state);
    final order = state.lightningOrder;
    if (order != null) {
      final payin = order.localPayinTransactionId;
      // A receipt the order never recorded still proves the broadcast: the
      // write that should have stored it failed.
      return receipt != null ||
          (payin != null &&
              (order.localId != _baselineOrderId ||
                  payin != _baselineOrderPayinTxId));
    }
    final swap = state.boltzSendSwap;
    if (swap != null) {
      final sendTxId = switch (swap) {
        LnSendSwap(:final sendTxid) || ChainSwap(:final sendTxid) => sendTxid,
        _ => null,
      };
      return receipt != null ||
          (sendTxId != null &&
              (swap.id != _baselineSwapId ||
                  sendTxId != _baselineSwapSendTxId));
    }
    if (_expectsSwap) return false;
    return receipt != null && state.payjoinSender == null;
  }

  BullPaymentPhase? _terminalPhase(SendState state) {
    final order = state.lightningOrder;
    if (order != null) {
      return orderPaymentPhase(
        order.localStatus,
        hasFundsMoved: order.hasFundsMoved,
      );
    }
    final swap = state.boltzSendSwap;
    if (swap != null) {
      return boltzPaymentPhase(swap);
    }
    if (_isPreBroadcastFailure(state)) return BullPaymentPhase.failed;
    final transaction = state.walletTransaction;
    return directPaymentSucceeded(
          broadcast: _directBroadcast(state),
          transactionId: state.txId,
          observedTransactionId: transaction?.txId,
          observedConfirmed: transaction?.isConfirmed ?? false,
        )
        ? BullPaymentPhase.success
        : null;
  }

  bool _directBroadcast(SendState state) => directPaymentBroadcast(
    expectsSwap: _expectsSwap,
    previousTxId: _previousTxId,
    transactionId: state.txId,
    hasPayjoin: state.payjoinSender != null,
  );

  bool _isPreBroadcastFailure(SendState state) =>
      !_expectsSwap &&
      state.txId == null &&
      state.payjoinSender == null &&
      state.hasBuildFailure;

  TransactionDetailsTarget? _detailsTarget(SendState state) {
    final receipt = _receipt(state);
    final order = state.lightningOrder;
    if (order != null) {
      if (receipt == null || order.localPayinTransactionId == receipt) {
        return TransactionDetailsTarget.orderSwap(order.localId);
      }
    } else if (state.boltzSendSwap case final swap?) {
      final sendTxId = switch (swap) {
        LnSendSwap(:final sendTxid) || ChainSwap(:final sendTxid) => sendTxid,
        _ => null,
      };
      if (receipt == null || sendTxId == receipt) {
        return TransactionDetailsTarget.swap(swap.id, walletId: swap.walletId);
      }
    } else if (_expectsSwap) {
      return null;
    }
    // The receipt arrives before its swap link. If confirmation finishes
    // without a matching link, the receipt still proves the native broadcast.
    if ((order != null || state.boltzSendSwap != null) && _confirmInFlight) {
      return null;
    }
    return receipt == null ? null : _walletTarget(state, receipt);
  }

  TransactionDetailsTarget? _walletTarget(SendState state, String txId) {
    final walletId = state.selectedWallet?.id;
    if (walletId == null) return null;
    return TransactionDetailsTarget.wallet(txId, walletId: walletId);
  }

  @override
  void dispose() {
    _payment.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<SendCubit>().state;
    return BlocListener<SendCubit, SendState>(
      listener: (_, state) {
        _payment.update(state);
        _openDetailsWithoutTransition(state);
      },
      child: _content(context, state),
    );
  }

  /// Fee, RBF and coins for Bitcoin. Liquid has none: its fee is fixed, and
  /// its coins are chosen from Coins before opening Send.
  ///
  /// Bitcoin settings open as soon as a Bitcoin recipient is entered, before
  /// a wallet is picked, so a request that opens this screen can still choose
  /// its fee on the recipient step. On the [recipientStep] they also hold the
  /// Multiple recipients switch, as on the new send page.
  SendAdvancedSettings? _advancedSettings(
    BuildContext context,
    SendState state, {
    bool recipientStep = false,
  }) {
    if (_payment.cubit.isSpMode) return null;
    // An open recipient list is switched off from here, whatever is entered.
    if (recipientStep && multipleRecipients) {
      return () => _payment.settings(context);
    }
    if (_SendPaymentSession.isLiquidPayment(state)) return null;
    final request = state.paymentRequest;
    // Settings follow the recipient: none until one is entered.
    if (request == null) return null;
    if (state.selectedWallet == null &&
        !const BitcoinRecipientListPolicy().supports(
          request,
          allowAmount: true,
        )) {
      return null;
    }
    return () => _payment.settings(context, multipleSwitch: recipientStep);
  }

  /// A Bitcoin request that sets its own amount cannot join a recipient list;
  /// turning Multiple recipients on clears it instead of being unavailable.
  bool _replacesAmountRequest(SendState state) =>
      !state.supportsRecipientList &&
      const BitcoinRecipientListPolicy().supports(
        state.paymentRequest,
        allowAmount: true,
      );

  bool _canStartMultipleRecipients(SendState state) =>
      !_payment.cubit.isSpMode &&
      !state.selectedInputsUnavailable &&
      !(state.usesSelectedInputsOnly &&
          state.selectedWallet?.isLiquid == true) &&
      (state.paymentRequest == null ||
          state.canAddRecipient ||
          _replacesAmountRequest(state));

  Future<void> _setMultipleRecipients(bool value) async {
    final cubit = _payment.cubit;
    if (value && _replacesAmountRequest(cubit.state)) {
      final confirmed = await BullConfirmDialog.show(
        context,
        title: context.loc.sendClearAmountRequest,
        message: context.loc.sendClearAmountRequestMessage,
        confirmLabel: context.silentLoc.silentClearButton,
        cancelLabel: context.loc.cancel,
      );
      if (!confirmed || !mounted) return;
      await cubit.onChangedText('');
      if (!mounted) return;
    }
    if (!value && cubit.state.recipientDrafts.length > 1) {
      final confirmed = await BullConfirmDialog.show(
        context,
        title: context.loc.sendRemoveOtherRecipients,
        message: context.loc.sendRemoveOtherRecipientsMessage,
        confirmLabel: context.loc.sendRemove,
        cancelLabel: context.loc.cancel,
      );
      if (!confirmed || !mounted) return;
      for (final recipient in cubit.state.recipientDrafts.skip(1).toList()) {
        cubit.removeRecipient(recipient.id);
      }
    }
    if (!value) cubit.cancelPendingInternalRecipient();
    setState(() => multipleRecipients = value);
  }

  // A swap may report success before confirmation returns, even if its link
  // could not be stored. Keep the sending review until the handoff settles.
  bool _holdsSwapFallback(SendState state) =>
      state.step == SendStep.success &&
      _expectsSwap &&
      _awaitingDetails &&
      _confirmInFlight &&
      _receipt(state) != null;

  Widget _content(BuildContext context, SendState state) {
    // While the confirmed send signs and broadcasts, the review stays on
    // screen until the transaction details take over with the payment
    // animation; a Payjoin's progress and recovery live there too. Only
    // Silent Payments, whose details have no animation yet, keeps the
    // sending page.
    final awaitingSwapFallback = _holdsSwapFallback(state);
    final staysOnReview =
        (state.step == SendStep.sending && !_payment.cubit.isSpMode) ||
        awaitingSwapFallback;
    final step = staysOnReview ? SendStep.confirm : state.step;
    if (!multipleRecipients &&
        _payment.supports(state) &&
        (step == SendStep.address ||
            step == SendStep.amount ||
            step == SendStep.confirm)) {
      return awaitingSwapFallback
          ? _payment.review(context, state, awaitingSwapFallback: true)
          : _payment.build(context, state);
    }
    if (step == SendStep.confirm &&
        (_payment.supportsLiquidReview(state) ||
            _payment.supportsMultipleReview(state))) {
      return _payment.review(
        context,
        state,
        awaitingSwapFallback: awaitingSwapFallback,
      );
    }
    switch (step) {
      case SendStep.address:
        return SendAddressView(
          multipleRecipients: multipleRecipients,
          // Fees and Multiple recipients are chosen here already; a single
          // sweep has no amount step, so this is its only place for a fee.
          advancedSettings: _advancedSettings(
            context,
            state,
            recipientStep: true,
          ),
        );
      case SendStep.amount:
        return SendAmountView(
          advancedSettings: _advancedSettings(context, state),
        );
      case SendStep.confirm:
        return SendConfirmView(awaitingSwapFallback: awaitingSwapFallback);
      case SendStep.sending:
        return const SendSendingView();
      case SendStep.success:
        return const SendSucessView();
    }
  }
}

class SendAddressView extends StatelessWidget {
  const SendAddressView({
    super.key,
    this.multipleRecipients = false,
    this.advancedSettings,
  });

  final bool multipleRecipients;
  final SendAdvancedSettings? advancedSettings;

  @override
  Widget build(BuildContext context) {
    final state = context.watch<SendCubit>().state;
    final cubit = context.read<SendCubit>();
    final canAdd =
        multipleRecipients &&
        state.canAddRecipient &&
        state.recipientDrafts.isNotEmpty &&
        state.recipientDrafts.every((recipient) => recipient.isValid) &&
        !state.addingInternalRecipient;
    return SendAddressPage(
      title: _sendFlowTitle(context),
      loading: state.loadingBestWallet || state.creatingSwap,
      recipient: RecipientAddressFields(
        recipients: state.recipientDrafts,
        multipleRecipients: multipleRecipients,
        internalRecipientWallets: state.internalRecipientWallets,
        primaryField: const AddressField(),
        onRemoveRecipient: cubit.removeRecipient,
        onAddressChanged: cubit.recipientAddressChanged,
      ),
      additionalRecipients: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (state.isSweep && _sweepTargets(state).isNotEmpty) ...[
            const Gap(BullSpacing.sm),
            BullListRow(
              title: context.loc.sendToOneOfMyWallets,
              icon: BullIcons.accountBalanceWallet,
              density: BullListRowDensity.compact,
              enabled: !state.loadingBestWallet,
              onTap: () => _sweepToOwnWallet(context, cubit),
            ),
          ],
          AddRecipientButton(
            canAdd: canAdd,
            onAdd: () async {
              await cubit.addRecipient();
            },
            onMyWallet: () => _showWalletSheet(context, cubit),
          ),
        ],
      ),
      errors: const AddressErrorSection(),
      settingsLabel: context.loc.sendAdvancedSettings,
      settingsSummary: context.loc.sendAdvancedSettingsSummary,
      onSettings: advancedSettings,
      footer: const SendArkRoutingActions(
        fallback: SendContinueWithAddressButton(),
      ),
      onBack: () => context.pop(),
    );
  }
}

/// A sweep pays one of the wallets on its own network, itself included: the
/// coins then consolidate into a fresh address.
List<SendSource> _sweepTargets(SendState state) {
  final source = state.selectedWallet;
  if (source == null) return const [];
  return [
    for (final wallet in state.wallets)
      if (wallet.network == source.network) wallet,
  ];
}

Future<void> _sweepToOwnWallet(BuildContext context, SendCubit cubit) async {
  final selected = await _pickOwnWallet(context, _sweepTargets(cubit.state));
  if (selected == null || !context.mounted) return;
  await cubit.sendToOwnWallet(selected.id);
}

Future<void> _showWalletSheet(BuildContext context, SendCubit cubit) async {
  final state = cubit.state;
  final network = const InternalRecipientPolicy().network(state.paymentRequest);
  if (network == null) return;
  final wallets = state.wallets
      .where(
        (wallet) =>
            wallet.network.env == network.env &&
            (wallet.isLiquid ||
                const InternalRecipientPolicy().permits(
                  wallet,
                  state.paymentRequest,
                  fixedSourceWalletId: state.usesSelectedInputsOnly
                      ? state.selectedWallet?.id
                      : null,
                )),
      )
      .toList();
  final selected = await _pickOwnWallet(
    context,
    wallets,
    unavailable: (wallet) =>
        wallet.isLiquid ? context.loc.sendLiquidUnavailable : null,
  );
  if (selected != null && context.mounted) {
    await cubit.addInternalRecipient(selected.id);
  }
}

class SendContinueWithAddressButton extends StatelessWidget {
  const SendContinueWithAddressButton({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<SendCubit>().state;
    return SendAddressContinue(
      label: context.loc.sendContinue,
      onContinue:
          (state.copiedRawPaymentRequest.trim().isEmpty ||
              state.hasInvalidAdditionalRecipient ||
              state.addingInternalRecipient ||
              state.loadingBestWallet ||
              state.creatingSwap ||
              state.selectedInputsUnavailable)
          ? null
          : () => context.read<SendCubit>().continueOnAddressConfirmed(),
    );
  }
}

class AddressField extends StatelessWidget {
  const AddressField({
    super.key,
    this.onInput,
    this.onScanned,
    this.showLabel = true,
  });

  final Future<void> Function(String)? onInput;
  final Future<void> Function(String)? onScanned;
  final bool showLabel;

  @override
  Widget build(BuildContext context) {
    final state = context.watch<SendCubit>().state;
    final cubit = context.read<SendCubit>();
    final request = state.paymentRequest;
    final isBitcoinRequest = switch (request) {
      Bip21PaymentRequest(:final network) => network is chains.BitcoinNetwork,
      _ => request?.isBitcoinAddress == true,
    };
    final kind = cubit.isSpMode
        ? context.loc.sendSilentPaymentAddress
        : request?.isPsbt == true
        ? context.loc.sendPsbtRequest
        : request?.isBolt11 == true
        ? context.loc.sendLightningInvoice
        : request?.isLnAddress == true
        ? context.loc.exchangeDcaAddressLabelLightning
        : isBitcoinRequest
        ? context.loc.exchangeDcaAddressLabelBitcoin
        : context.loc.exchangeDcaAddressLabelLiquid;
    final amount = request?.amountSat;
    return SendAddressInput(
      label: showLabel ? context.loc.sendRecipientAddress : null,
      value: state.copiedRawPaymentRequest,
      enabled: !state.selectedInputsUnavailable,
      hint: context.loc.sendPasteAddressOrInvoice,
      onInput: onInput ?? cubit.onChangedText,
      pasteLabel: MaterialLocalizations.of(context).pasteButtonLabel,
      scanLabel: context.silentLoc.silentScan,
      clearLabel: context.silentLoc.silentClearButton,
      onPaste: () async {
        final clipboard = await Clipboard.getData(Clipboard.kTextPlain);
        final text = clipboard?.text;
        if (context.mounted && text != null) {
          await (onInput ?? cubit.onChangedText)(text);
        }
      },
      onScan: () => Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => FullScreenScannerView(
            onScannedPaymentRequest: onScanned ?? cubit.onScannedPaymentRequest,
          ),
        ),
      ),
      validAddress: request == null
          ? null
          : AddressViewer(
              state.paymentRequestAddress,
              clipboardText: state.copiedRawPaymentRequest,
              style: context.bullType.body,
            ),
      error: state.failure is SendInvalidPaymentRequestFailure
          ? state.failure?.toTranslated(context)
          : null,
      kind: amount != null && amount > 0
          ? request?.isBolt11 == true
                ? context.loc.sendLightningInvoiceAmount(amount)
                : context.loc.destinationAmountFromQr(kind, amount)
          : kind,
    );
  }
}

class AddressErrorSection extends StatelessWidget {
  const AddressErrorSection({super.key});

  @override
  Widget build(BuildContext context) {
    final failure = context.select((SendCubit cubit) => cubit.state.failure);
    final frozenBalanceHint = context.select(
      (SendCubit cubit) => cubit.state.frozenBalanceHint,
    );
    if (failure != null && failure is! SendInvalidPaymentRequestFailure) {
      return Padding(
        padding: const EdgeInsets.all(8.0),
        child: BullText(
          failure.toTranslated(
            context,
            formattedFrozenBalance: frozenBalanceHint,
          ),
          style: context.bullType.label.copyWith(fontWeight: FontWeight.w400),
          color: context.appColors.error,
          textAlign: .center,
          maxLines: 2,
        ),
      );
    }
    return const SizedBox(height: 21);
  }
}

class SendAmountView extends StatefulWidget {
  const SendAmountView({super.key, this.advancedSettings});

  final SendAdvancedSettings? advancedSettings;

  @override
  State<SendAmountView> createState() => _SendAmountViewState();
}

class _SendAmountViewState extends State<SendAmountView> {
  late TextEditingController _amountController;
  late FocusNode _amountFocusNode;
  final Map<int, FocusNode> _recipientAmountFocusNodes = {};
  String? _multiCurrency;
  BitcoinUnit? _multiGlobalUnit;
  int? _multiGlobalGeneration;

  @override
  void initState() {
    super.initState();
    final amount = context.read<SendCubit>().state.amount;
    _amountController = TextEditingController.fromValue(
      TextEditingValue(
        text: amount,
        selection: TextSelection.collapsed(offset: amount.length),
      ),
    );
    _amountFocusNode = FocusNode();
  }

  @override
  void dispose() {
    _amountController.dispose();
    _amountFocusNode.dispose();
    for (final focusNode in _recipientAmountFocusNodes.values) {
      focusNode.dispose();
    }
    super.dispose();
  }

  Widget _multiAmountHeader(BuildContext context, SendState state) {
    final code = _multiCurrency ?? state.bitcoinUnit?.code ?? 'sats';
    final bitcoin = code == 'BTC' || code == 'sats';
    final unit = code == 'BTC' ? BitcoinUnit.btc : BitcoinUnit.sats;
    final style = context.bullType.body.copyWith(fontWeight: FontWeight.w500);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (bitcoin)
          BullAmountUnitToggle(
            text: code,
            unit: unit,
            style: style,
            onPressed: () => setState(
              () => _multiCurrency = unit == BitcoinUnit.btc ? 'sats' : 'BTC',
            ),
          ),
        Builder(
          builder: (anchor) => IconButton(
            tooltip: context.loc.settingsCurrencyTitle,
            icon: bitcoin
                ? Icon(
                    Icons.expand_more,
                    color: context.appColors.text,
                    size: 20,
                  )
                : Text('$code ▾', style: style),
            onPressed: () async {
              final l10n = BullUiLocalizations.of(context);
              final scope = BullAmountScope.maybeOf(context);
              final showPreference =
                  scope?.snapshot.isReady == true &&
                  scope?.canWriteInputMode == true &&
                  (bitcoin || code == state.fiatCurrencyCode);
              final checked = scope?.snapshot.startInFiat == !bitcoin;
              final items = [
                BullPickerItem(value: 'bitcoin', label: l10n.amountBitcoin),
                for (final currency in [
                  ...SupportedCurrency.values.where(
                    (c) => c.code == state.fiatCurrencyCode,
                  ),
                  ...SupportedCurrency.values.where(
                    (c) => c.code != state.fiatCurrencyCode,
                  ),
                ])
                  BullPickerItem(
                    value: currency.code,
                    label: currency.code,
                    enabled: state.amountQuotes.containsKey(currency),
                    disabledReason: state.amountQuotes.containsKey(currency)
                        ? null
                        : l10n.amountNoPrice,
                  ),
                if (showPreference)
                  BullPickerItem(
                    value: 'initial-mode',
                    label: l10n.amountAlwaysStartIn(
                      bitcoin ? l10n.amountBitcoin : code,
                    ),
                    checked: checked,
                    dividerBefore: true,
                  ),
              ];
              final index = await showBullDropdownMenu<String>(
                anchor: anchor,
                value: bitcoin ? 'bitcoin' : code,
                items: items,
              );
              final selected = index == null ? null : items[index].value;
              if (selected == null || !mounted) return;
              if (selected == 'initial-mode' && scope != null) {
                await scope.changeDefaultInputMode(
                  checked ? bitcoin : !bitcoin,
                  bitcoinMessage: l10n.amountStartChanged(l10n.amountBitcoin),
                  fiatMessage: l10n.amountStartChanged(state.fiatCurrencyCode),
                  failureMessage: l10n.amountPreferenceChangeFailed,
                );
                return;
              }
              setState(
                () => _multiCurrency = selected == 'bitcoin'
                    ? (state.bitcoinUnit?.code ?? 'sats')
                    : selected,
              );
            },
          ),
        ),
      ],
    );
  }

  /// Leaves room for a trailing [BullFieldAction] while keeping the text
  /// inset of the other tiles.
  static const _fieldTilePadding = EdgeInsetsDirectional.only(
    start: 15,
    top: BullSpacing.xs,
    end: BullSpacing.xs,
    bottom: BullSpacing.xs,
  );

  /// Prototype `s-amount` for one recipient: "To …" on top, the amount in
  /// the middle with what is available and Max, the paying wallet at the
  /// bottom.
  Widget _singleAmount(BuildContext context, SendState state) {
    final cubit = context.read<SendCubit>();
    final failure = state.failure;
    final fixedAmount = state.hasFixedRequestAmount;
    final showMax =
        !fixedAmount &&
        (!state.isLightning ||
            state.paymentRequest is LnAddressPaymentRequest) &&
        state.chainSwap == null;
    final muted = context.bullType.caption.copyWith(
      color: context.appColors.textMuted,
    );
    final error = failure?.toTranslated(
      context,
      formattedFrozenBalance: state.frozenBalanceHint,
    );
    final selected = state.selectedWallet;
    final keyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
    const padding = EdgeInsets.fromLTRB(
      BullSpacing.page,
      BullSpacing.xs,
      BullSpacing.page,
      BullSpacing.xs,
    );
    final available = state.usesSelectedInputsOnly
        ? '${context.loc.sendSelectedCoinsLabel} ${state.formattedWalletBalance()}'
        : context.loc.sendAvailableAmount(state.formattedWalletBalance());

    final amount = fixedAmount
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: BullAmount.signedSats(
                    state.effectiveAmountSat,
                    interactive: true,
                    style: context.bullType.heroAmount,
                    color: context.appColors.text,
                    overrideHideAmounts: true,
                  ),
                ),
              ),
              const Gap(BullSpacing.xs),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  BullIcon(BullIcons.lock, size: 14, color: muted.color),
                  const Gap(BullSpacing.xxs),
                  Flexible(
                    child: Text(
                      context.loc.sendAmountSetByRequest,
                      textAlign: TextAlign.center,
                      style: muted,
                    ),
                  ),
                ],
              ),
              if (error != null) ...[
                const Gap(BullSpacing.xs),
                Text(
                  error,
                  textAlign: TextAlign.center,
                  style: context.bullType.label.copyWith(
                    color: context.appColors.error,
                    fontWeight: FontWeight.w400,
                  ),
                ),
              ],
            ],
          )
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                label: context.loc.sendAmount,
                container: true,
                child: BullAmountInput(
                  hero: true,
                  canonicalUnit: BitcoinUnit.fromCode(
                    state.inputAmountCurrencyCode,
                  ),
                  amountController: _amountController,
                  defaultCurrencyCode: state.fiatCurrencyCode,
                  currencies: [
                    for (final currency in SupportedCurrency.values)
                      BullAmountCurrency(
                        code: currency.code,
                        decimals: currency.decimals,
                        price: state.amountQuotes[currency]?.fiatAmount,
                        priceAt: state.amountQuotes[currency]?.fetchedAt,
                      ),
                  ],
                  onEntryChanged: (entry) => cubit.amountEntryChanged(
                    sats: entry.sats,
                    currencyCode: entry.currencyCode,
                    text: entry.text,
                    rate: entry.price,
                    quotedAt: entry.priceAt,
                    isValid: entry.isValid,
                    isEdit: entry.isEdit,
                  ),
                  error: error,
                  focusNode: _amountFocusNode,
                  isMax: state.isMaxSend,
                  maxLoading:
                      state.isMaxSend && cubit.preparedMaxAmountSat == null,
                  maxAmountSat: switch (cubit.preparedMaxAmountSat) {
                    final n? => BigInt.from(n),
                    null => null,
                  },
                ),
              ),
              if (state.lnurlPayLimits case final limits?
                  when failure is! SendLnurlAmountOutOfBoundsFailure) ...[
                const Gap(BullSpacing.xs),
                Text(
                  context.loc.sendLnurlAmountRange(
                    limits.minimumSat,
                    limits.maximumSat,
                  ),
                  textAlign: TextAlign.center,
                  style: muted,
                ),
              ],
              const Gap(BullSpacing.xs),
              // "49,999,984 available · Max".
              Wrap(
                alignment: WrapAlignment.center,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(available, style: muted),
                  if (showMax) ...[
                    Text(' · ', style: muted),
                    MergeSemantics(
                      child: Semantics(
                        toggled: state.isMaxSend,
                        child: BullInlineTextButton(
                          onPressed: () {
                            final isMax = !state.isMaxSend;
                            cubit.amountChanged(
                              amount: isMax ? null : _amountController.text,
                              isMax: isMax,
                            );
                            if (!isMax) _amountFocusNode.requestFocus();
                          },
                          child: Text(
                            context.loc.swapMax,
                            style: muted.copyWith(
                              fontWeight: FontWeight.w700,
                              color: context.appColors.primary,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          );

    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        reverse: keyboard,
        padding: padding,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minHeight: constraints.maxHeight.isFinite
                ? constraints.maxHeight - padding.vertical
                : 0,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                button: true,
                onTap: cubit.backClicked,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: cubit.backClicked,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      minHeight: BullSpacing.xxl,
                    ),
                    child: Center(
                      child: _sendRecipientSummary(
                        context,
                        state.paymentRequestAddress,
                        suffix: state.paymentRequest?.isBolt11 == true
                            ? context.loc.sendLightningInvoice
                            : null,
                      ),
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: BullSpacing.lg),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    amount,
                    if (state.suggestsInstantPayments) ...[
                      const Gap(BullSpacing.xs),
                      BullText(
                        context.loc.sendErrorAmountBelowSwapLimitsBitcoin,
                        style: context.bullType.label.copyWith(
                          fontWeight: FontWeight.w400,
                        ),
                        color: context.appColors.error,
                        maxLines: 3,
                        textAlign: TextAlign.center,
                      ),
                    ],
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (state.consolidationRequired && selected != null) ...[
                    // Prototype `.note.amber`: no icon, the whole note taps.
                    BullNotice(
                      body: context.loc.consolidationRequiredTitle,
                      tone: BullNoticeTone.warning,
                      onTap: () => context.pushNamed(
                        ConsolidationRoute.consolidation.name,
                        pathParameters: {'walletId': selected.id},
                      ),
                    ),
                    const Gap(BullSpacing.sm),
                  ],
                  if (state.hasBuildFailure) ...[
                    const _SendError(),
                    const Gap(BullSpacing.sm),
                  ],
                  // A plain Liquid payment takes its note on the review.
                  if (!_isPlainLiquidPayment(state, spMode: cubit.isSpMode))
                    BullListRow(
                      title: context.loc.receiveNote,
                      subtitle: state.label.isEmpty ? null : state.label,
                      icon: BullIcons.edit,
                      density: BullListRowDensity.compact,
                      onTap: () => _editNote(context, state),
                    ),
                  if (selected != null) _sendFromRow(context, state),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _editNote(BuildContext context, SendState state) async {
    final cubit = context.read<SendCubit>();
    final saved = await LabelEditor.label(
      context,
      title: context.loc.transactionNoteAddTitle,
      initialValue: state.label.isEmpty ? null : state.label,
      hint: context.loc.transactionNoteHint,
      suggestionsFuture: cubit.fetchDistinctLabels(),
      // The note is optional: saving it empty removes it.
      allowEmpty: true,
    );
    if (saved == null || !context.mounted) {
      return;
    }
    cubit.noteChanged(saved);
  }

  @override
  Widget build(BuildContext context) {
    final scopeData = BullAmountScope.maybeOf(context);
    final scope = scopeData?.snapshot;
    if (scope != null &&
        scope.isReady &&
        (scope.unit != _multiGlobalUnit ||
            scopeData?.generation != _multiGlobalGeneration)) {
      final first = _multiGlobalUnit == null;
      _multiGlobalUnit = scope.unit;
      _multiGlobalGeneration = scopeData?.generation;
      _multiCurrency = first && scope.startInFiat
          ? scope.defaultCurrencyCode
          : scope.unit.code;
    }
    final recipientDrafts = context.select(
      (SendCubit cubit) => cubit.state.recipientDrafts,
    );
    for (final recipient in recipientDrafts) {
      _recipientAmountFocusNodes.putIfAbsent(recipient.id, FocusNode.new);
    }
    return Scaffold(
      backgroundColor: context.appColors.background,
      resizeToAvoidBottomInset: true,
      appBar: AppBar(
        forceMaterialTransparency: true,
        automaticallyImplyLeading: false,
        flexibleSpace: BullTopBar(
          title: _sendFlowTitle(context),
          onBack: () => _backWithinSend(context),
        ),
      ),
      body: Column(
        children: [
          BullFadingLinearProgress(
            height: 3,
            trigger: context.select(
              (SendCubit cubit) => cubit.state.creatingSwap,
            ),
            backgroundColor: context.appColors.background,
            foregroundColor: context.appColors.primary,
          ),
          Expanded(
            child: BullKeyboardActions(
              doneText: context.loc.doneButton,
              disableScroll: true,
              child: BlocListener<SendCubit, SendState>(
                listenWhen: (previous, current) =>
                    previous.amount != current.amount &&
                    _amountController.text != current.amount,
                listener: (context, state) {
                  final amount = state.amount;
                  final currentCursor = _amountController.selection.baseOffset;
                  final safePosition = state.isMaxSend
                      ? amount.length
                      : math.min(currentCursor, amount.length);

                  _amountController.value = TextEditingValue(
                    text: amount,
                    selection: TextSelection.collapsed(offset: safePosition),
                  );
                },
                child: BlocBuilder<SendCubit, SendState>(
                  builder: (context, state) {
                    final failure = context.select(
                      (SendCubit cubit) => cubit.state.failure,
                    );
                    final balanceError = context.select(
                      (SendCubit cubit) => cubit.state.hasBalanceFailure,
                    );
                    final frozenBalanceHint = context.select(
                      (SendCubit cubit) => cubit.state.frozenBalanceHint,
                    );
                    final suggestsInstantPayments = context.select(
                      (SendCubit cubit) => cubit.state.suggestsInstantPayments,
                    );
                    final walletHasBalance = context.select(
                      (SendCubit cubit) => cubit.state.walletHasBalance,
                    );
                    final amountConfirmedClicked = context.select(
                      (SendCubit cubit) => cubit.state.amountConfirmedClicked,
                    );
                    final isLightning = context.select(
                      (SendCubit cubit) => cubit.state.isLightning,
                    );
                    final isChainSwap = context.select(
                      (SendCubit cubit) => cubit.state.chainSwap != null,
                    );
                    final inputCurrency = context.select(
                      (SendCubit cubit) => cubit.state.inputAmountCurrencyCode,
                    );

                    final totalCurrency =
                        SupportedCurrency.tryFromCode(_multiCurrency ?? '') ??
                        SupportedCurrency.tryFromCode(state.fiatCurrencyCode);
                    final totalQuote = totalCurrency == null
                        ? null
                        : state.amountQuotes[totalCurrency];
                    final buildError = context.select(
                      (SendCubit cubit) => cubit.state.hasBuildFailure,
                    );
                    final selectedWallet = context.select(
                      (SendCubit cubit) => cubit.state.selectedWallet!,
                    );
                    // Only a real wallet can be swapped for another one. Silent
                    // payments has exactly one and nothing to pick from.
                    final pickableWallet = context.select(
                      (SendCubit cubit) => cubit.state.selectedBitcoinWallet,
                    );
                    final request = state.paymentRequest;
                    final fixedAmount = state.hasFixedRequestAmount;
                    final balanceRow = Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Row(
                        children: [
                          Expanded(
                            child: RichText(
                              text: TextSpan(
                                style: context.bullType.label.copyWith(
                                  color: context.appColors.textMuted,
                                  fontWeight: FontWeight.w400,
                                ),
                                children: [
                                  TextSpan(
                                    text: state.usesSelectedInputsOnly
                                        ? context.loc.sendSelectedCoinsLabel
                                        : context.loc.addressViewBalance,
                                  ),
                                  TextSpan(
                                    text: ' ${state.formattedWalletBalance()}',
                                    style: context.bullType.label.copyWith(
                                      color: context.appColors.text,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          if (!fixedAmount &&
                              !isLightning &&
                              !isChainSwap &&
                              !state.hasMultipleRecipients)
                            Padding(
                              // Aligns with the tiles' actions.
                              padding: const EdgeInsetsDirectional.only(
                                end: BullSpacing.xs,
                              ),
                              child: Semantics(
                                toggled: state.isMaxSend,
                                child: BullFieldAction(
                                  label: context.loc.swapMax,
                                  onPressed: () {
                                    final isMax = !state.isMaxSend;
                                    context.read<SendCubit>().amountChanged(
                                      amount: isMax
                                          ? null
                                          : _amountController.text,
                                      isMax: isMax,
                                    );
                                    if (!isMax) {
                                      _amountFocusNode.requestFocus();
                                    }
                                  },
                                ),
                              ),
                            ),
                        ],
                      ),
                    );
                    return IgnorePointer(
                      ignoring: state.amountConfirmedClicked,
                      child: Column(
                        crossAxisAlignment: .stretch,
                        children: [
                          if (!state.showsRecipientAmountList)
                            Expanded(child: _singleAmount(context, state))
                          else
                            Expanded(
                              child: SingleChildScrollView(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: BullSpacing.page,
                                ),
                                child: Column(
                                  crossAxisAlignment: .stretch,
                                  children: [
                                    if (!state.showsRecipientAmountList) ...[
                                      const Gap(16),
                                      Text(
                                        context.loc.sendTo,
                                        style: context.bullType.body,
                                      ),
                                      const Gap(8),
                                      BullBorderedTile(
                                        onTap: () => context
                                            .read<SendCubit>()
                                            .backClicked(),
                                        padding: _fieldTilePadding,
                                        child: Row(
                                          children: [
                                            Expanded(
                                              child: Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  if (request?.isBolt11 == true)
                                                    Text(
                                                      (request?.amountSat ??
                                                                  0) >
                                                              0
                                                          ? context.loc
                                                                .sendLightningInvoiceAmount(
                                                                  request?.amountSat ??
                                                                      0,
                                                                )
                                                          : context
                                                                .loc
                                                                .sendLightningInvoice,
                                                      style:
                                                          context.bullType.body,
                                                    )
                                                  else
                                                    AddressViewer(
                                                      state
                                                          .paymentRequestAddress,
                                                      style:
                                                          context.bullType.body,
                                                      clipboardText: state
                                                          .copiedRawPaymentRequest,
                                                    ),
                                                ],
                                              ),
                                            ),
                                            BullFieldAction(
                                              icon: BullIcons.edit,
                                              label: context.loc.sendEdit,
                                              onPressed: () => context
                                                  .read<SendCubit>()
                                                  .backClicked(),
                                            ),
                                          ],
                                        ),
                                      ),
                                      const Gap(24),
                                    ],
                                    // The same From row as one recipient
                                    // (prototype `#s-amount`).
                                    _sendFromRow(
                                      context,
                                      state,
                                      // Several recipients: the balance sits
                                      // in the row, not on a line of its own.
                                      trailing: state.showsRecipientAmountList
                                          ? Text(
                                              state.formattedWalletBalance(),
                                              style: context.bullType.label
                                                  .copyWith(
                                                    color: context
                                                        .appColors
                                                        .textMuted,
                                                    fontWeight: FontWeight.w400,
                                                  ),
                                            )
                                          : null,
                                    ),
                                    if (state.showsRecipientAmountList &&
                                        pickableWallet != null &&
                                        !state.usesSelectedInputsOnly)
                                      const Gap(24)
                                    // A typed amount shows its balance under
                                    // the field, as on the Bitcoin send page.
                                    else if (!state.showsRecipientAmountList &&
                                        !fixedAmount)
                                      const Gap(24)
                                    else
                                      balanceRow,
                                    if (state.showsRecipientAmountList)
                                      RecipientAmounts(
                                        amountHeader: _multiAmountHeader(
                                          context,
                                          state,
                                        ),
                                        amountFieldBuilder:
                                            (
                                              recipient,
                                              focusNode,
                                            ) => _RecipientKitAmount(
                                              key: ValueKey(recipient.id),
                                              // The rest is computed after fees: shown like the others, never typed.
                                              readOnly:
                                                  recipient.receivesRemainder,
                                              amount:
                                                  !recipient.receivesRemainder
                                                  ? recipient.amount
                                                  : switch (state
                                                        .recipientAmountsSat
                                                        .elementAtOrNull(
                                                          state.recipientDrafts
                                                              .indexOf(
                                                                recipient,
                                                              ),
                                                        )) {
                                                      final rest? =>
                                                        Sats.fromInt(
                                                          rest,
                                                        ).toBitcoinText(
                                                          BitcoinUnit.fromCode(
                                                            inputCurrency,
                                                          ),
                                                        ),
                                                      null => '',
                                                    },
                                              canonicalUnit:
                                                  BitcoinUnit.fromCode(
                                                    inputCurrency,
                                                  ),
                                              currencyCode:
                                                  _multiCurrency ??
                                                  state.bitcoinUnit?.code ??
                                                  'sats',
                                              defaultCurrencyCode:
                                                  state.fiatCurrencyCode,
                                              quotes: state.amountQuotes,
                                              focusNode: focusNode,
                                              onChanged:
                                                  recipient.receivesRemainder
                                                  ? (_) {}
                                                  : (entry) => context
                                                        .read<SendCubit>()
                                                        .recipientEntryChanged(
                                                          recipient.id,
                                                          entry.sats,
                                                          isValid:
                                                              entry.isValid,
                                                          isEdit: entry.isEdit,
                                                          currencyCode: entry
                                                              .currencyCode,
                                                          text: entry.text,
                                                          rate: entry.price,
                                                          quotedAt:
                                                              entry.priceAt,
                                                        ),
                                            ),
                                        recipients: state.recipientDrafts,
                                        preparedAmounts:
                                            state.recipientAmountsSat,
                                        internalRecipientWallets:
                                            state.internalRecipientWallets,
                                        qrAmountRecipientIds:
                                            state.qrAmountRecipientIds,
                                        feeSat: state.feePreviewCache
                                            .slotFor(state.selectedFeeOption)
                                            .feeSat,
                                        fixedTotalSat:
                                            state.totalFixedRecipientAmountSat,
                                        isSweep: state.isSweep,
                                        inputCurrency: inputCurrency,
                                        focusNodes: _recipientAmountFocusNodes,
                                        error: balanceError
                                            ? (state.frozenBalanceSat > 0
                                                  ? context.loc
                                                        .sendErrorInsufficientBalanceFrozenHint(
                                                          state
                                                              .formattedFrozenBalance,
                                                        )
                                                  : context
                                                        .loc
                                                        .sendErrorInsufficientBalanceForPayment)
                                            : (!walletHasBalance &&
                                                  amountConfirmedClicked)
                                            ? context
                                                  .loc
                                                  .sendInsufficientBalance
                                            : failure?.toTranslated(context),
                                        onRemoveRecipient: context
                                            .read<SendCubit>()
                                            .removeRecipient,
                                        onAmountChanged: context
                                            .read<SendCubit>()
                                            .recipientAmountChanged,
                                        onRemainderChanged: context
                                            .read<SendCubit>()
                                            .setRemainderRecipient,
                                        amountBuilder:
                                            (
                                              amountSat, {
                                              bool emphasized = false,
                                            }) => Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.end,
                                              children: [
                                                BullAmount.signedSats(
                                                  amountSat,
                                                  color: context.appColors.text,
                                                  style:
                                                      (emphasized
                                                              ? context
                                                                    .bullType
                                                                    .subtitle
                                                              : context
                                                                    .bullType
                                                                    .label)
                                                          .copyWith(
                                                            fontWeight:
                                                                FontWeight.w600,
                                                          ),
                                                  interactive: false,
                                                ),
                                                if (totalQuote
                                                    case final quote?)
                                                  Text(
                                                    '≈ ${FormatAmount.fiat(quote.fiatValueOf(BigInt.from(amountSat)), quote.currency.code)}',
                                                    style: context
                                                        .bullType
                                                        .caption
                                                        .copyWith(
                                                          color: context
                                                              .appColors
                                                              .textMuted,
                                                        ),
                                                  ),
                                              ],
                                            ),
                                      )
                                    else if (fixedAmount)
                                      Column(
                                        children: [
                                          const Gap(32),
                                          BullAmount.signedSats(
                                            state.effectiveAmountSat,
                                            interactive: true,
                                            style: context.bullType.display,
                                            color: context.appColors.text,
                                            overrideHideAmounts: true,
                                          ),
                                          const Gap(8),
                                          Text(
                                            context.loc.sendAmountSetByRequest,
                                            style: context.bullType.label
                                                .copyWith(
                                                  color: context
                                                      .appColors
                                                      .textMuted,
                                                  fontWeight: FontWeight.w400,
                                                ),
                                          ),
                                          if (failure != null) ...[
                                            const Gap(8),
                                            Text(
                                              failure.toTranslated(
                                                context,
                                                formattedFrozenBalance:
                                                    frozenBalanceHint,
                                              ),
                                              style: context.bullType.label
                                                  .copyWith(
                                                    color:
                                                        context.appColors.error,
                                                    fontWeight: FontWeight.w400,
                                                  ),
                                            ),
                                          ],
                                        ],
                                      )
                                    else
                                      Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.stretch,
                                        children: [
                                          Text(
                                            context.loc.sendAmount,
                                            style: context.bullType.body
                                                .copyWith(
                                                  fontWeight: FontWeight.w500,
                                                ),
                                          ),
                                          const Gap(8),
                                          BullAmountInput(
                                            hero: true,
                                            canonicalUnit: BitcoinUnit.fromCode(
                                              inputCurrency,
                                            ),
                                            amountController: _amountController,
                                            defaultCurrencyCode:
                                                state.fiatCurrencyCode,
                                            currencies: [
                                              for (final currency
                                                  in SupportedCurrency.values)
                                                BullAmountCurrency(
                                                  code: currency.code,
                                                  decimals: currency.decimals,
                                                  price: state
                                                      .amountQuotes[currency]
                                                      ?.fiatAmount,
                                                  priceAt: state
                                                      .amountQuotes[currency]
                                                      ?.fetchedAt,
                                                ),
                                            ],
                                            onEntryChanged: (entry) => context
                                                .read<SendCubit>()
                                                .amountEntryChanged(
                                                  sats: entry.sats,
                                                  currencyCode:
                                                      entry.currencyCode,
                                                  text: entry.text,
                                                  rate: entry.price,
                                                  quotedAt: entry.priceAt,
                                                  isValid: entry.isValid,
                                                  isEdit: entry.isEdit,
                                                ),
                                            error: failure?.toTranslated(
                                              context,
                                              formattedFrozenBalance:
                                                  frozenBalanceHint,
                                            ),
                                            focusNode: _amountFocusNode,
                                            isMax: state.isMaxSend,
                                            maxLoading:
                                                state.isMaxSend &&
                                                context
                                                        .read<SendCubit>()
                                                        .preparedMaxAmountSat ==
                                                    null,
                                            maxAmountSat: switch (context
                                                .read<SendCubit>()
                                                .preparedMaxAmountSat) {
                                              final amount? => BigInt.from(
                                                amount,
                                              ),
                                              null => null,
                                            },
                                          ),
                                          if (state.lnurlPayLimits
                                              case final limits?
                                              when failure
                                                  is! SendLnurlAmountOutOfBoundsFailure) ...[
                                            const Gap(8),
                                            Text(
                                              context.loc.sendLnurlAmountRange(
                                                limits.minimumSat,
                                                limits.maximumSat,
                                              ),
                                              style: context.bullType.caption
                                                  .copyWith(
                                                    color: context
                                                        .appColors
                                                        .textMuted,
                                                  ),
                                            ),
                                          ],
                                          balanceRow,
                                        ],
                                      ),
                                    if (suggestsInstantPayments)
                                      Padding(
                                        padding: const EdgeInsets.only(top: 6),
                                        child: BullText(
                                          context
                                              .loc
                                              .sendErrorAmountBelowSwapLimitsBitcoin,
                                          style: context.bullType.label
                                              .copyWith(
                                                fontWeight: FontWeight.w400,
                                              ),
                                          color: context.appColors.error,
                                          maxLines: 3,
                                          textAlign: TextAlign.center,
                                        ),
                                      ),
                                    // A plain Liquid payment takes its note on the review, as Bitcoin does.
                                    if (!_isPlainLiquidPayment(
                                      state,
                                      spMode: context
                                          .read<SendCubit>()
                                          .isSpMode,
                                    )) ...[
                                      Gap(Device.screen.height * 0.02),
                                      BullListRow(
                                        title: context.loc.receiveNote,
                                        subtitle: state.label.isEmpty
                                            ? null
                                            : state.label,
                                        icon: BullIcons.edit,
                                        density: BullListRowDensity.compact,
                                        onTap: () => _editNote(context, state),
                                      ),
                                    ],
                                    if (state.consolidationRequired) ...[
                                      const Gap(16),
                                      BullNotice(
                                        body: context
                                            .loc
                                            .consolidationRequiredTitle,
                                        tone: BullNoticeTone.warning,
                                        onTap: () => context.pushNamed(
                                          ConsolidationRoute.consolidation.name,
                                          pathParameters: {
                                            'walletId': selectedWallet.id,
                                          },
                                        ),
                                      ),
                                    ],
                                    if (buildError) ...[
                                      const Gap(16),
                                      const _SendError(),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                          Padding(
                            padding: EdgeInsets.fromLTRB(
                              BullSpacing.page,
                              8,
                              BullSpacing.page,
                              math.max(16, Device.screen.height * 0.04),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                // Fee, replace-by-fee and coins are chosen
                                // here, as on the Bitcoin send page.
                                // One recipient: the amount step ends on From
                                // and Next (prototype `s-amount`); fees are
                                // chosen on the recipient step.
                                if (widget.advancedSettings case final settings?
                                    when state.showsRecipientAmountList &&
                                        MediaQuery.viewInsetsOf(context)
                                                .bottom ==
                                            0) ...[
                                  // The recipients are chosen already:
                                  // the sheet holds fees and coins only.
                                  BullSettingsEntryTile(
                                    label: context.loc.sendAdvancedSettings,
                                    summary: context
                                        .loc
                                        .sendAdvancedSettingsSummaryAmount,
                                    onPressed: settings,
                                  ),
                                  const Gap(BullSpacing.xs),
                                ],
                                SendAmountConfirmButton(
                                  amountController: _amountController,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class SendAmountConfirmButton extends StatelessWidget {
  const SendAmountConfirmButton({super.key, required this.amountController});

  final TextEditingController amountController;

  @override
  Widget build(BuildContext context) {
    final amountConfirmedClicked = context.select(
      (SendCubit cubit) => cubit.state.amountConfirmedClicked,
    );
    final creatingSwap = context.select(
      (SendCubit cubit) => cubit.state.creatingSwap,
    );
    final loadingBestWallet = context.select(
      (SendCubit cubit) => cubit.state.loadingBestWallet,
    );
    final inputAmountSat = context.select(
      (SendCubit cubit) => cubit.state.effectiveAmountSat,
    );
    final recipientAmountsValid = context.select(
      (SendCubit cubit) =>
          !cubit.state.usesRecipientList || cubit.state.hasValidRecipientDrafts,
    );
    final usesRecipientList = context.select(
      (SendCubit cubit) => cubit.state.usesRecipientList,
    );
    return BullButton.primary(
      // Prototype `s-amount`: the amount step leads on with Next.
      label: context.loc.sendNext,
      uppercase: true,
      onPressed:
          (amountConfirmedClicked ||
              creatingSwap ||
              loadingBestWallet ||
              !context.select(
                (SendCubit cubit) => cubit.state.hasValidAmountEntry,
              ) ||
              !recipientAmountsValid ||
              (!usesRecipientList && inputAmountSat <= 0))
          ? null
          : () {
              final cubit = context.read<SendCubit>();
              final currentAmount = amountController.text;
              final fixedAmount = cubit.state.hasFixedRequestAmount;
              if (!fixedAmount &&
                  !cubit.state.usesRecipientList &&
                  currentAmount != cubit.state.amount) {
                cubit.amountChanged(amount: currentAmount);
              }
              cubit.onAmountConfirmed();
            },
    );
  }
}

class NetworkDisplay extends StatelessWidget {
  const NetworkDisplay({super.key});

  @override
  Widget build(BuildContext context) {
    final sendType = context.select<SendCubit, SendType>(
      (cubit) => cubit.state.sendType,
    );

    return AnimatedOpacity(
      opacity: 0.5,
      duration: const Duration(milliseconds: 200),
      child: IgnorePointer(
        child: BullSegmented(
          items: SendType.values.map((e) => e.displayName).toSet(),
          onSelected: (c) {},
          initialValue: sendType.displayName,
        ),
      ),
    );
  }
}

class SendConfirmView extends StatefulWidget {
  const SendConfirmView({super.key, this.awaitingSwapFallback = false});

  final bool awaitingSwapFallback;

  @override
  State<SendConfirmView> createState() => _SendConfirmViewState();
}

class _SendConfirmViewState extends State<SendConfirmView> {
  BitcoinUnit? _unit;

  @override
  Widget build(BuildContext context) {
    final cubit = context.watch<SendCubit>();
    final state = cubit.state;
    final unit = _unit ?? state.bitcoinUnit ?? BitcoinUnit.sats;
    final review = SendReview(context, state, unit);
    final loading = state.buildingTransaction || state.signingTransaction;
    final error = state.failure != null || state.hasUnknownPayjoinPublication;
    final awaitingSwapFallback = widget.awaitingSwapFallback;
    final lightning = isLightningSwapReview(state);
    final chain =
        state.chainSwap != null || (state.lightningOrder != null && !lightning);
    return PaymentReviewPage(
      title: _sendFlowTitle(context),
      hero: review.hero(
        onUnitTap: () => setState(() {
          _unit = unit == BitcoinUnit.btc ? BitcoinUnit.sats : BitcoinUnit.btc;
        }),
      ),
      enteredDetail: review.enteredDetail,
      facts: review.facts(onPayjoin: cubit.togglePayjoin),
      loadingLabel: loading && review.amounts.fee == null
          ? context.loc.txDetailsLoading
          : null,
      workingLabel: loading ? context.loc.txDetailsLoading : null,
      warning: _ReviewWarnings(
        state: state,
        showProviderFeeWarning: lightning || chain,
        showSlowPaymentWarning: chain || (lightning && state.isSlowPayment),
      ),
      error: error ? const _SendError(reviewNotice: true) : null,
      onBack: () {
        if (!awaitingSwapFallback) _backWithinSend(context);
      },
      footer: _BottomButtons(awaitingSwapFallback: awaitingSwapFallback),
    );
  }
}

class _SendError extends StatelessWidget {
  const _SendError({this.reviewNotice = false});

  final bool reviewNotice;

  @override
  Widget build(BuildContext context) {
    final state = context.watch<SendCubit>().state;
    final failure = state.failure;
    final loc = context.loc;
    final (String? title, String? body) = switch (state) {
      _ when state.hasUnknownPayjoinPublication => (
        null,
        loc.sendPayjoinPublicationUnknown,
      ),
      _ when state.hasBuildFailure && failure != null => (
        null,
        failure.toTranslated(
          context,
          formattedFrozenBalance: state.frozenBalanceHint,
        ),
      ),
      _ when state.hasConfirmFailure && state.hasBroadcastFailure => (
        loc.sendErrorConfirmationFailed,
        loc.sendErrorBroadcastFailed,
      ),
      _ when state.hasConfirmFailure => (null, loc.sendErrorConfirmationFailed),
      _ when failure != null => (
        null,
        failure.toTranslated(
          context,
          formattedFrozenBalance: state.frozenBalanceHint,
        ),
      ),
      _ => (null, null),
    };
    if (body == null) return const SizedBox.shrink();
    if (reviewNotice) {
      return BullNotice(
        title: title,
        body: body,
        tone: BullNoticeTone.error,
        tinted: true,
      );
    }
    Widget line(String value, {required bool bold}) => BullText(
      value,
      style: context.bullType.body.copyWith(
        fontWeight: bold ? FontWeight.w500 : null,
      ),
      color: context.appColors.error,
      maxLines: 5,
      textAlign: .center,
    );
    return Padding(
      padding: const EdgeInsets.all(8),
      child: title == null
          ? line(body, bold: true)
          : Column(
              children: [
                line(title, bold: true),
                const Gap(8),
                line(body, bold: false),
              ],
            ),
    );
  }
}

class _ReviewWarnings extends StatelessWidget {
  const _ReviewWarnings({
    required this.state,
    this.showProviderFeeWarning = true,
    this.showSlowPaymentWarning = false,
  });

  final SendState state;
  final bool showProviderFeeWarning;
  final bool showSlowPaymentWarning;

  @override
  Widget build(BuildContext context) {
    final loc = context.loc;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: BullSpacing.sm,
      children: [
        if (state.showFeeWarning)
          BullNotice(
            title: loc.sendHighFeeWarning,
            body: loc.sendHighFeeWarningDescription(
              state.getFeeAsPercentOfAmount().toStringAsFixed(2),
            ),
            // Prototype `.note`: a red start bar, no fill, no icon.
            tone: BullNoticeTone.error,
          ),
        if (showProviderFeeWarning && state.showProviderFeeWarning)
          BullNotice(
            title: loc.sendHighProviderFeeWarning,
            body: loc.sendHighProviderFeeWarningDescription(
              state.providerFeePercent.toStringAsFixed(2),
            ),
            tone: BullNoticeTone.error,
          ),
        if (showSlowPaymentWarning)
          BullNotice(
            title: loc.sendSlowPaymentWarning,
            body: loc.sendSlowPaymentWarningDescription,
            // Prototype `.note.amber`: an amber start bar, no fill.
            tone: BullNoticeTone.warning,
          ),
        if (state.isUnconfidentialLiquidDestination)
          BullNotice(
            title: loc.sendUnconfidentialLiquidWarning,
            body: loc.sendUnconfidentialLiquidWarningDescription,
            // Prototype `.note.amber`: an amber start bar, no fill.
            tone: BullNoticeTone.warning,
          ),
      ],
    );
  }
}

class _BottomButtons extends StatelessWidget {
  const _BottomButtons({required this.awaitingSwapFallback});

  final bool awaitingSwapFallback;

  @override
  Widget build(BuildContext context) {
    final wallet = context.select(
      (SendCubit cubit) => cubit.state.selectedWallet,
    );
    final hasFinalizedTx = context.select(
      (SendCubit cubit) => cubit.state.signedBitcoinTx != null,
    );
    final isSpMode = context.read<SendCubit>().isSpMode;

    if (!isSpMode &&
        wallet != null &&
        !wallet.signsLocally &&
        !hasFinalizedTx) {
      return switch (wallet.signerDevice) {
        final device? when device.isLedger => const SignLedgerButton(),
        final device? when device.isBitBox => const SignBitBoxButton(),
        _ => const ShowPsbtButton(),
      };
    }
    return ConfirmSendButton(awaitingSwapFallback: awaitingSwapFallback);
  }
}

class ConfirmSendButton extends StatelessWidget {
  const ConfirmSendButton({super.key, this.awaitingSwapFallback = false});

  final bool awaitingSwapFallback;

  @override
  Widget build(BuildContext context) {
    final hasFinalizedTx = context.select(
      (SendCubit cubit) => cubit.state.signedBitcoinTx != null,
    );
    final disableSendButton = context.select(
      (SendCubit cubit) => cubit.state.disableConfirmSend,
    );
    final sending =
        context.select((SendCubit cubit) => cubit.state.isSending) ||
        awaitingSwapFallback;
    final owner = context.findAncestorStateOfType<_SendViewState>();
    return BullActionStack(
      primary: BullStackAction(
        label: sending
            ? context.loc.sendSending
            : hasFinalizedTx
            ? context.loc.sendBroadcastTransaction
            : context.loc.sendConfirm,
        onPressed: disableSendButton || sending
            ? null
            : () {
                if (owner != null) {
                  owner._confirm();
                } else {
                  context.read<SendCubit>().onConfirmTransactionClicked();
                }
              },
      ),
    );
  }
}

/// The Silent Payments send while it broadcasts: its payment details have no
/// payment animation yet, so the loader stands in until they open. Every other
/// send keeps its review on screen and hands off to the transaction details.
class SendSendingView extends StatelessWidget {
  const SendSendingView({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        forceMaterialTransparency: true,
        automaticallyImplyLeading: false,
        flexibleSpace: BullTopBar(title: _sendFlowTitle(context)),
        actions: [
          CloseButton(
            onPressed: () => SendPaymentUi.of(context).openHome(context),
          ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24.0),
        child: Align(
          child: Column(
            children: [
              const Gap(192),
              const BullLoader.large(),
              const Gap(8),
              BullText(
                context.loc.sendSending,
                style: context.bullType.subtitle.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const Gap(8),
              BullText(
                context.loc.sendBroadcastingTransaction,
                style: context.bullType.body,
                maxLines: 4,
                textAlign: .center,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class SendSucessView extends StatelessWidget {
  const SendSucessView({super.key});

  @override
  Widget build(BuildContext context) {
    final amount = context.select(
      (SendCubit cubit) => cubit.state.formattedConfirmedAmountBitcoin,
    );

    final fiatEquivalent = context.select(
      (SendCubit cubit) => cubit.state.formattedConfirmedAmountFiat,
    );

    final isBitcoin = context.select(
      (SendCubit cubit) => !cubit.state.selectedWallet!.isLiquid,
    );

    final orderSwap = context.select(
      (SendCubit cubit) => cubit.state.lightningOrder,
    );
    final chainSwap = context.select(
      (SendCubit cubit) => cubit.state.chainSwap,
    );
    final lightningSwap = context.select(
      (SendCubit cubit) => cubit.state.lightningSwap,
    );
    final isLnInvoicePaid = lightningSwap?.status == SwapStatus.completed;
    final boltzSwap = chainSwap ?? lightningSwap;
    final isBoltzLnSwap = lightningSwap != null;
    final isLnSwap =
        orderSwap != null &&
        (orderSwap.inNetwork == OrderSwapNetwork.lightning ||
            orderSwap.outNetwork == OrderSwapNetwork.lightning);
    final isChainSwap = chainSwap != null || (orderSwap != null && !isLnSwap);
    final isChainSwapCompleted =
        (isChainSwap &&
            orderSwap?.localStatus == OrderSwapLocalStatus.completed) ||
        (chainSwap?.status == SwapStatus.completed &&
            (chainSwap?.receiveTxid?.isNotEmpty ?? false));
    // An order that expired before payin holds no funds — show expiry, not refund.
    final expiredBeforePayin =
        orderSwap != null &&
        orderSwap.localStatus == OrderSwapLocalStatus.expired &&
        orderSwap.localPayinTransactionId == null;
    return Scaffold(
      appBar: AppBar(
        forceMaterialTransparency: true,
        automaticallyImplyLeading: false,
        flexibleSpace: BullTopBar(
          title: _sendFlowTitle(context),
          onBack: () => SendPaymentUi.of(context).openHome(context),
        ),
      ),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: .stretch,
          mainAxisAlignment: .center,
          children: [
            const Spacer(),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Column(
                children: [
                  const Gap(8),
                  if (expiredBeforePayin) ...[
                    BullText(
                      context.loc.sendSwapExpiredTitle,
                      style: context.bullType.subtitle.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                      textAlign: .center,
                    ),
                    BullText(
                      context.loc.sendSwapExpiredMessage,
                      style: context.bullType.subtitle.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                      textAlign: .center,
                    ),
                  ] else if (orderSwap?.localStatus ==
                          OrderSwapLocalStatus.refunded ||
                      boltzSwap?.status == SwapStatus.refunded ||
                      chainSwap?.refundTxid != null ||
                      lightningSwap?.refundTxid != null) ...[
                    BullText(
                      context.loc.sendSwapRefundCompleted,
                      style: context.bullType.subtitle.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                      textAlign: .center,
                    ),
                    BullText(
                      context.loc.sendRefundProcessed,
                      style: context.bullType.subtitle.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                      textAlign: .center,
                    ),
                  ] else if (orderSwap?.localStatus ==
                          OrderSwapLocalStatus.failed ||
                      orderSwap?.localStatus == OrderSwapLocalStatus.expired ||
                      boltzSwap?.status == SwapStatus.failed ||
                      boltzSwap?.status == SwapStatus.expired ||
                      boltzSwap?.status == SwapStatus.refundable) ...[
                    BullText(
                      context.loc.sendSwapRefundInProgress,
                      style: context.bullType.subtitle.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                      textAlign: .center,
                    ),
                    BullText(
                      context.loc.sendSwapFailed,
                      style: context.bullType.subtitle.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                      textAlign: .center,
                    ),
                  ] else if ((isLnSwap &&
                          orderSwap.localStatus ==
                              OrderSwapLocalStatus.completed) ||
                      (isBoltzLnSwap && isLnInvoicePaid)) ...[
                    BullText(
                      context.loc.sendInvoicePaid,
                      style: context.bullType.subtitle.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ] else if ((isLnSwap &&
                          !isBitcoin &&
                          orderSwap.localStatus !=
                              OrderSwapLocalStatus.completed) ||
                      (isBoltzLnSwap && !isBitcoin))
                    BullText(
                      context.loc.sendPaymentProcessing,
                      style: context.bullType.subtitle.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                      textAlign: .center,
                    )
                  else if ((isLnSwap || isBoltzLnSwap) && isBitcoin)
                    BullText(
                      context.loc.sendPaymentWillTakeTime,
                      style: context.bullType.subtitle.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    )
                  else if (isChainSwapCompleted)
                    BullText(
                      context.loc.sendSuccessfullySent,
                      style: context.bullType.subtitle.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                      textAlign: .center,
                    )
                  else if (isChainSwap) ...[
                    BullText(
                      context.loc.sendSwapInitiated,
                      style: context.bullType.body.copyWith(
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    BullText(
                      context.loc.sendSwapWillTakeTime,
                      style: context.bullType.caption,
                    ),
                  ] else ...[
                    BullText(
                      context.loc.sendSuccessfullySent,
                      style: context.bullType.body.copyWith(
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                  const Gap(8),
                  BullText(
                    amount,
                    style: context.bullType.headline,
                    maxLines: 4,
                    textAlign: .center,
                  ),
                  if (fiatEquivalent.isNotEmpty) ...[
                    const Gap(4),
                    BullText(
                      '~$fiatEquivalent',
                      style: context.bullType.body,
                      color: context.appColors.secondary,
                      maxLines: 4,
                      textAlign: .center,
                    ),
                  ],
                ],
              ),
            ),
            if (orderSwap case final record?
                when record.order?.requiresManualReview == true) ...[
              const Gap(16),
              SendPaymentUi.of(context).orderUnderReview(record),
            ],
            const Spacer(flex: 2),
            const Gap(32),
          ],
        ),
      ),
    );
  }
}

class ShowPsbtButton extends StatelessWidget {
  const ShowPsbtButton({super.key});

  @override
  Widget build(BuildContext context) {
    final unsignedPsbt = context.select(
      (SendCubit cubit) => cubit.state.unsignedPsbt,
    );

    final signerDevice = context.select(
      (SendCubit cubit) => cubit.state.selectedWallet?.signerDevice,
    );

    return BullActionStack(
      primary: BullStackAction(
        label: context.loc.sendShowPsbt,
        onPressed: () async {
          // Retain the original wallet and unsigned transaction through handoff.
          final send = context.read<SendCubit>();
          final prepared = send.preparedBitcoin;
          final wallet = switch (send.state.selectedWallet) {
            SendWalletBitcoin(:final wallet) => wallet,
            _ => null,
          };
          final network = wallet?.network;
          if (prepared == null ||
              network is! chains.BitcoinNetwork ||
              prepared.unsignedPsbt != unsignedPsbt) {
            return;
          }
          final result = await SignersNavigation.showPsbt(
            context,
            psbt: prepared.unsignedPsbt,
            signerDevice: signerDevice,
          );
          if (result == PsbtHandoffResult.readyToReadSignedTransaction &&
              context.mounted &&
              identical(send.preparedBitcoin, prepared)) {
            final signed = await SendPsbtHandoff.of(context)(
              context,
              prepared,
              network,
            );
            if (signed == null || !context.mounted) return;
            await send.updateSignedBitcoinTx(signed, prepared: prepared);
          }
        },
      ),
    );
  }
}

class SignLedgerButton extends StatelessWidget {
  const SignLedgerButton({super.key});

  @override
  Widget build(BuildContext context) {
    final unsignedPsbt = context.select(
      (SendCubit cubit) => cubit.state.unsignedPsbt,
    );

    final derivationPath = context.select(
      (SendCubit cubit) => cubit.state.selectedWallet?.derivationPath,
    );

    final deviceType = context.select(
      (SendCubit cubit) => cubit.state.selectedWallet?.signerDevice,
    );

    final scriptType = context.select(
      (SendCubit cubit) => cubit.state.selectedWallet?.scriptType,
    );

    return BullActionStack(
      primary: BullStackAction(
        label: context.loc.sendSignWithLedger,
        onPressed: () async {
          final send = context.read<SendCubit>();
          final prepared = send.preparedBitcoin;
          final wallet = send.state.selectedWallet;
          if (prepared == null ||
              prepared.unsignedPsbt != unsignedPsbt ||
              wallet == null ||
              derivationPath == null ||
              scriptType == null) {
            return;
          }

          final result = await SignersNavigation.signLedger(
            context,
            network: wallet.network.env,
            psbt: prepared.unsignedPsbt,
            derivationPath: derivationPath,
            requestedDeviceType: deviceType,
            scriptType: scriptType,
          );

          if (result != null && context.mounted) {
            final accepted = await send.updateSignedBitcoinTx(
              result,
              prepared: prepared,
            );
            if (accepted && context.mounted) {
              BullSnackBar.show(
                context,
                message: context.loc.sendTransactionSignedLedger,
              );
            }
          }
        },
      ),
    );
  }
}

class SignBitBoxButton extends StatelessWidget {
  const SignBitBoxButton({super.key});

  @override
  Widget build(BuildContext context) {
    final unsignedPsbt = context.select(
      (SendCubit cubit) => cubit.state.unsignedPsbt,
    );

    final derivationPath = context.select(
      (SendCubit cubit) => cubit.state.selectedWallet?.derivationPath,
    );

    final deviceType = context.select(
      (SendCubit cubit) => cubit.state.selectedWallet?.signerDevice,
    );

    final scriptType = context.select(
      (SendCubit cubit) => cubit.state.selectedWallet?.scriptType,
    );

    return BullActionStack(
      primary: BullStackAction(
        label: context.loc.sendSignWithBitBox,
        onPressed: () async {
          final send = context.read<SendCubit>();
          final prepared = send.preparedBitcoin;
          final wallet = send.state.selectedWallet;
          if (prepared == null ||
              prepared.unsignedPsbt != unsignedPsbt ||
              wallet == null ||
              derivationPath == null ||
              scriptType == null) {
            return;
          }

          final result = await SignersNavigation.signBitBox(
            context,
            network: wallet.network.env,
            psbt: prepared.unsignedPsbt,
            derivationPath: derivationPath,
            requestedDeviceType: deviceType,
            scriptType: scriptType,
          );

          if (result != null && context.mounted) {
            final String finalizedTx;
            try {
              finalizedTx = await _finalizePsbt(result);
            } catch (_) {
              if (!context.mounted) return;
              BullSnackBar.show(
                context,
                message: context.loc.sendErrorConfirmationFailed,
              );
              return;
            }
            if (context.mounted) {
              await send.updateSignedBitcoinTx(finalizedTx, prepared: prepared);
            }
          }
        },
      ),
    );
  }

  Future<String> _finalizePsbt(String signedPsbt) async {
    try {
      if (signedPsbt.startsWith('cHN')) {
        final psbt = Psbt.fromBase64(signedPsbt);
        final builder = PsbtBuilder.fromPsbt(psbt);
        return builder.finalizeAll().toHex();
      }
      return signedPsbt;
    } catch (e, st) {
      log.warning('Failed to finalize BitBox signed PSBT', error: e, trace: st);
      Error.throwWithStackTrace(e, st);
    }
  }
}

class _RecipientKitAmount extends StatefulWidget {
  final String amount;
  final BitcoinUnit canonicalUnit;
  final String currencyCode;
  final String defaultCurrencyCode;
  final Map<SupportedCurrency, BitcoinPrice> quotes;
  final FocusNode? focusNode;
  final ValueChanged<BullAmountInputValue> onChanged;
  final bool readOnly;

  const _RecipientKitAmount({
    super.key,
    required this.amount,
    required this.canonicalUnit,
    required this.currencyCode,
    required this.defaultCurrencyCode,
    required this.quotes,
    required this.focusNode,
    required this.onChanged,
    this.readOnly = false,
  });

  @override
  State<_RecipientKitAmount> createState() => _RecipientKitAmountState();
}

class _RecipientKitAmountState extends State<_RecipientKitAmount> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.amount);
  }

  @override
  void didUpdateWidget(_RecipientKitAmount oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_controller.text != widget.amount) _controller.text = widget.amount;
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => BullAmountInput(
    key: ValueKey(widget.currencyCode),
    compact: true,
    showControls: false,
    canonicalUnit: widget.canonicalUnit,
    initialCurrencyCode: widget.currencyCode,
    defaultCurrencyCode: widget.defaultCurrencyCode,
    amountController: _controller,
    focusNode: widget.focusNode,
    readOnly: widget.readOnly,
    // The recipient's card draws the field; the list header shows the unit
    // once for every row.
    showUnit: false,
    compactBorder: false,
    currencies: [
      for (final currency in SupportedCurrency.values)
        BullAmountCurrency(
          code: currency.code,
          decimals: currency.decimals,
          price: widget.quotes[currency]?.fiatAmount,
          priceAt: widget.quotes[currency]?.fetchedAt,
        ),
    ],
    onEntryChanged: widget.onChanged,
  );
}

/// The From row of the amount step (prototype `#s-amount`): a caption row
/// with the wallet's coin, shared by one and several recipients. Selected
/// coins or a wallet that cannot be swapped keep it read-only.
Widget _sendFromRow(BuildContext context, SendState state, {Widget? trailing}) {
  final cubit = context.read<SendCubit>();
  final selected = state.selectedWallet;
  if (selected == null) return const SizedBox.shrink();
  final locked =
      state.usesSelectedInputsOnly || state.selectedBitcoinWallet == null;
  Widget coin({required bool isLiquid}) => BullIcon(
    isLiquid ? BullIcons.waterDrop : BullIcons.currencyBitcoin,
    size: 22,
    color: isLiquid
        ? context.appColors.liquidTeal
        : context.appColors.bitcoinOrange,
  );
  final wallets = state.selectableWallets;
  return BullDropdown<String>(
    caption: context.loc.sendFrom,
    value: selected.id,
    trailing: trailing,
    items: [
      if (locked)
        BullPickerItem(
          value: selected.id,
          label: selected.displayLabel(context),
          leading: coin(isLiquid: selected.isLiquid),
        )
      else
        for (final wallet in wallets)
          BullPickerItem(
            value: wallet.id,
            label: wallet.displayLabel(context),
            leading: coin(isLiquid: wallet.isLiquid),
          ),
    ],
    onChanged: locked
        ? null
        : (id) => cubit.updateSelectedWallet(
            wallets.firstWhere((wallet) => wallet.id == id),
          ),
  );
}
