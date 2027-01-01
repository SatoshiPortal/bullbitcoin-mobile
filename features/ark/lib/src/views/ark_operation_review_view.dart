import 'dart:async';

import 'package:ark/ark.dart';
import 'package:ark_pages/ark_pages.dart';
import 'package:bull_ui/bull_ui.dart';

import '../ark_amount.dart';
import '../ark_exit_spend_sheet.dart';
import '../ark_review.dart';
import '../domain/ark_display_data_port.dart';
import '../domain/ark_operation_review_amounts.dart';
import '../presentation/ark_failure_l10n.dart';
import '../presentation/ark_operation_cubit.dart';
import '../presentation/ark_operation_status_l10n.dart';

/// The parent's explicit Review action starts load before mounting this page.
/// Replace the injected owner on every full configuration/request change.
class ArkOperationReviewView extends StatefulWidget {
  final ArkOperationCubit cubit;
  final VoidCallback onReconcile;
  final ArkDisplayData? displayData;
  const ArkOperationReviewView({
    super.key,
    required this.cubit,
    required this.onReconcile,
    this.displayData,
  });
  @override
  State<ArkOperationReviewView> createState() => _ArkOperationReviewViewState();
}

class _ArkOperationReviewViewState extends State<ArkOperationReviewView> {
  late StreamSubscription<ArkOperationState> _subscription;
  bool _owns(ArkOperationCubit owner, ArkAccountId account) =>
      mounted &&
      !owner.isClosed &&
      identical(owner, widget.cubit) &&
      account == widget.cubit.account;
  bool _current(
    ArkOperationCubit owner,
    ArkAccountId account,
    ArkOperationState rendered,
  ) => _owns(owner, account) && identical(rendered, widget.cubit.state);
  void _listen() {
    final owner = widget.cubit;
    final account = owner.account;
    // A new owner is a new operation: it may leave once of its own.
    _left = false;
    _subscription = owner.stream.listen((next) {
      if (_owns(owner, account)) {
        setState(() {});
        _leaveIfDone(next);
      }
    });
  }

  bool _left = false;

  /// Sent, or not knowable yet: no page of its own. A snackbar says so, Ark
  /// refreshes and checks it, and the screen closes, as the app's flows do.
  void _leaveIfDone(ArkOperationState state) {
    if (_left) return;
    final l10n = arkLocalizationsOf(context);
    final message = switch (state) {
      ArkOperationSubmitted(:final operation) => operation.status.toTranslated(
        context,
      ),
      ArkOperationUncertain() => l10n.uncertainChecking,
      _ => null,
    };
    if (message == null) return;
    _left = true;
    final owner = widget.cubit;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // Only for the owner that left: never a replacement's handlers.
      if (!mounted || !identical(owner, widget.cubit)) return;
      BullSnackBar.show(context, message: message);
      widget.onReconcile();
      unawaited(Navigator.maybePop(context));
    });
  }

  @override
  void initState() {
    super.initState();
    _listen();
  }

  @override
  void didUpdateWidget(ArkOperationReviewView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.cubit, widget.cubit)) {
      unawaited(_subscription.cancel());
      _listen();
    }
  }

  @override
  void dispose() {
    unawaited(_subscription.cancel());
    super.dispose();
  }

  bool _exitProgress(ArkOperationCubit owner, ArkQuote quote) =>
      owner.request is ArkExitProgressQuoteRequest ||
      quote.kind == ArkOperationKind.exitProgress;

  // A payment review reads like the Send flow's own confirmation step.
  bool _payment(ArkOperationCubit owner) =>
      owner.request is ArkPaymentQuoteRequest;

  bool _hasReviewFacts(ArkOperationCubit owner, ArkQuote quote) {
    if (owner.request case ArkEmergencyExitQuoteRequest request) {
      return quote.kind == ArkOperationKind.emergencyExit &&
          quote.destination == request.destination &&
          quote.feeRate == request.feeRate &&
          quote.maxClaimFee == request.maxClaimFee &&
          quote.confirmedReserveExposure != null &&
          quote.selectedIds.toSet().containsAll(request.ids) &&
          request.ids.toSet().containsAll(quote.selectedIds);
    }
    if (owner.request case ArkClaimQuoteRequest request) {
      return quote.kind == ArkOperationKind.claim &&
          quote.destination == request.destination &&
          quote.maxClaimFee == request.maxFee &&
          quote.selectedIds.toSet().containsAll(request.ids) &&
          request.ids.toSet().containsAll(quote.selectedIds);
    }
    return !_exitProgress(owner, quote) ||
        (owner.request is ArkExitProgressQuoteRequest &&
            quote.kind == ArkOperationKind.exitProgress &&
            quote.feeRate != null &&
            quote.confirmedReserveExposure != null);
  }

  Future<void> _confirm(
    ArkOperationCubit owner,
    ArkAccountId account,
    ArkOperationReview rendered,
  ) async {
    if (!_current(owner, account, rendered)) return;
    if (rendered.quote.cancelsExit &&
        (!await ArkExitSpendSheet.confirm(context) ||
            !mounted ||
            !_current(owner, account, rendered))) {
      return;
    }
    final current = widget.cubit.state;
    if (current is! ArkOperationReview ||
        !identical(current.quote, rendered.quote) ||
        current.quote.account != account ||
        !_hasReviewFacts(owner, current.quote)) {
      return;
    }
    unawaited(widget.cubit.confirm());
  }

  void _retry(
    ArkOperationCubit owner,
    ArkAccountId account,
    ArkOperationFailed rendered,
  ) {
    if (_current(owner, account, rendered)) unawaited(widget.cubit.load());
  }

  @override
  Widget build(BuildContext context) {
    final l10n = arkLocalizationsOf(context);
    final owner = widget.cubit;
    final account = owner.account;
    final state = owner.state;
    final reviewed =
        state is ArkOperationReview && state.quote.account == account
        ? state
        : null;
    final failed = state is ArkOperationFailed ? state : null;
    final payment =
        reviewed != null &&
        _payment(owner) &&
        reviewed.quote.kind == ArkOperationKind.payment;
    final quote = reviewed?.quote;
    final canConfirm = quote != null && _hasReviewFacts(owner, quote);
    final observation = widget.displayData;
    final price = observation?.account == account ? observation?.price : null;
    return ArkOperationReviewPage(
      data: ArkOperationReviewData(
        isPayment: _payment(owner),
        loading:
            state is ArkOperationLoading || state is ArkOperationSubmitting,
        unavailable: state is ArkOperationReview && reviewed == null,
        failure: failed?.failure.toTranslated(context),
        canConfirm: canConfirm,
        rows: [
          if (quote != null && !payment)
            ..._operationRows(context, owner, quote, canConfirm: canConfirm),
        ],
      ),
      header: [
        if (quote != null)
          if (payment)
            ...arkPaymentReview(
              context,
              quote,
              price,
              destinationKind: switch (owner.request) {
                ArkPaymentQuoteRequest(:final destination) => destination.kind,
                _ => null,
              },
            )
          else if (canConfirm) ...[
            ArkReviewAmount(
              amount: arkAmountsVisible(context)
                  ? formatArkSatsMagnitude(context, quote.net)
                  : l10n.hiddenAmount,
              unit: l10n.satsUnit,
              sign: arkAmountsVisible(context) && quote.reviewNetIsCredit
                  ? BullAmountSign.credit
                  : BullAmountSign.none,
              status: switch (quote.kind) {
                ArkOperationKind.emergencyExit ||
                ArkOperationKind.exitProgress => l10n.operationEstimatedNet,
                _ => l10n.netInSats,
              },
              fiat: arkFiat(context, quote.net, price),
            ),
          ],
      ],
      onBack: () => Navigator.pop(context),
      onRetry: failed == null ? null : () => _retry(owner, account, failed),
      onConfirm: reviewed == null
          ? null
          : () => _confirm(owner, account, reviewed),
    );
  }

  List<Widget> _operationRows(
    BuildContext context,
    ArkOperationCubit owner,
    ArkQuote quote, {
    required bool canConfirm,
  }) {
    final l10n = arkLocalizationsOf(context);
    final progress = _exitProgress(owner, quote);
    final exit = owner.request is ArkEmergencyExitQuoteRequest;
    final rate = quote.feeRate;
    final claimFee = quote.claimFee;
    final feeLabel = progress ? l10n.exitProgressEstimatedFee : l10n.feeInSats;
    return [
      if (quote.reviewNetIsCredit) arkReviewRow(l10n.fromLabel, l10n.title),
      if (quote.destination case final destination?)
        arkReviewDestination(
          context,
          l10n.destination,
          destination,
          quote.destinationKind ??
              (exit || owner.request is ArkClaimQuoteRequest
                  ? ArkDestinationKind.bitcoin
                  : null),
          quote.account.network,
        ),
      arkReviewRow(
        l10n.amount,
        arkReviewAmount(
          context,
          quote.amount,
          quote.reviewNetIsCredit ? BullAmountSign.debit : BullAmountSign.none,
        ),
      ),
      arkReviewFees(
        context,
        totalLabel: switch ((exit, progress)) {
          (true, _) => l10n.exitEstimatedTotalFees,
          (_, true) => feeLabel,
          _ => null,
        },
        estimated: exit || progress,
        total: quote.reviewTotalFee,
        lines: [
          if (claimFee != null) ...[
            (
              label: l10n.exitBroadcastFees,
              value: arkReviewAmount(context, quote.fee, BullAmountSign.debit),
            ),
            (
              label: l10n.exitClaimFee,
              value: arkReviewAmount(context, claimFee, BullAmountSign.debit),
            ),
          ] else
            (
              label: feeLabel,
              value: arkReviewAmount(context, quote.fee, BullAmountSign.debit),
            ),
          if (rate != null)
            (
              label: l10n.exitProgressFeeRate,
              value: rate.satsPerVbyte.toString(),
            ),
        ],
        explanation: claimFee == null
            ? ''
            : '${l10n.exitBroadcastFeesNote} ${l10n.exitClaimFeeNote}',
      ),
      if (progress || exit) ...[
        if (rate == null) arkReviewRow(l10n.exitProgressFeeRate, l10n.unknown),
        arkReviewRow(
          l10n.exitProgressReserveExposure,
          formatArkObservedSats(
            context,
            quote.confirmedReserveExposure,
            withUnit: false,
          ),
        ),
      ],
      if (quote.maxClaimFee case final maximum?)
        arkReviewRow(
          l10n.exitMaximumClaimFee,
          formatArkObservedSats(context, maximum, withUnit: false),
        ),
      if (!canConfirm)
        arkReviewRow(
          l10n.netInSats,
          formatArkObservedSats(context, quote.net, withUnit: false),
        ),
      for (final id in quote.selectedIds) arkReviewCopy(context, l10n.id, id),
    ];
  }
}
