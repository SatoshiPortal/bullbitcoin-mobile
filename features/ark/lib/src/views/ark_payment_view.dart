import 'dart:async';

import 'package:ark/ark.dart';
import 'package:ark_pages/ark_pages.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter/services.dart' show Clipboard;
import 'package:primitives/primitives.dart' show BitcoinUnit, Sats;

import '../ark_amount.dart';
import '../ark_exit_spend_sheet.dart';
import '../ark_payment_progress_policy.dart';
import '../ark_payment_views.dart';
import '../ark_review.dart';
import '../domain/ark_display_data_port.dart';
import '../domain/ark_fee_breakdown.dart';
import '../domain/ark_invoice_amount.dart';
import '../domain/ark_failure.dart';
import '../presentation/ark_failure_l10n.dart';
import '../presentation/ark_operation_status_l10n.dart';
import '../presentation/ark_payment_cubit.dart';
import 'ark_movement_details_view.dart';

/// The caller replaces the owner for a full config or request replacement.
/// Local navigation and scanning never request a quote or submit a payment.
class ArkPaymentView extends StatefulWidget {
  final ArkPaymentCubit cubit;
  final String initialDestination;

  /// A transfer whose amount was entered elsewhere: the page starts on its review, and leaves to where it was entered when it cannot be sent.
  final Sats? transferAmount;

  /// The name of the user's own wallet a transfer pays.
  final String? transferWallet;
  final VoidCallback onReconcile;
  final ArkDisplayData? displayData;
  final Sats? observedSpendable;
  final Future<String?> Function()? onScan;

  /// Leaves the finished payment for the app's home; without it, closes.
  final VoidCallback? onHome;

  /// The app's confirmation arrow, for the review header.
  final Widget? confirmIcon;

  /// Reads once whether payment transitions play; they do when absent.
  final Future<bool> Function()? readPaymentAnimations;

  const ArkPaymentView({
    super.key,
    required this.cubit,
    required this.onReconcile,
    this.initialDestination = '',
    this.transferAmount,
    this.transferWallet,
    this.displayData,
    this.observedSpendable,
    this.onScan,
    this.onHome,
    this.confirmIcon,
    this.readPaymentAnimations,
  });

  @override
  State<ArkPaymentView> createState() => _ArkPaymentViewState();
}

class _ArkPaymentViewState extends State<ArkPaymentView> {
  late String _destination;

  /// The amount in sats, whatever unit or currency it is typed in.
  final _amount = TextEditingController();
  BitcoinUnit? _unit;
  late bool _amountStep;
  int _phase = 0;
  Object? _scanInFlight;
  Object? _scanIntent;
  bool _scanFailed = false;
  // The quote this screen confirmed, kept only to restate its amount once sent.
  ArkQuote? _confirmed;
  bool _showTransition = false;
  String? _transitionId;
  // The details view of the payment's Status | Details bar.
  bool _showDetails = false;
  late StreamSubscription<ArkPaymentState> _subscription;

  bool _owns(ArkPaymentCubit owner, ArkAccountId account) =>
      mounted &&
      !owner.isClosed &&
      identical(owner, widget.cubit) &&
      account == widget.cubit.account;

  bool _current(
    ArkPaymentCubit owner,
    ArkAccountId account,
    ArkPaymentState state,
  ) => _owns(owner, account) && identical(state, owner.state);

  void _listen() {
    final owner = widget.cubit;
    final account = owner.account;
    // A new owner is a new payment: it may leave once of its own.
    _left = false;
    // A transfer may have been refused before this page was there to hear it.
    if (widget.transferAmount != null) _leaveIfUnsettled(owner.state);
    _subscription = owner.stream.listen((next) {
      if (_owns(owner, account)) {
        setState(() {
          if (next is ArkPaymentEditing) {
            _showTransition = false;
            _showDetails = false;
          }
        });
        _leaveIfUnsettled(next);
      }
    });
  }

  bool _left = false;

  static bool _started(ArkOperationStatus status) => switch (status) {
    ArkOperationStatus.prepared ||
    ArkOperationStatus.admitted ||
    ArkOperationStatus.pending ||
    ArkOperationStatus.succeeded => true,
    ArkOperationStatus.failed ||
    ArkOperationStatus.outcomeUnknown ||
    ArkOperationStatus.conflicted => false,
  };

  /// A payment whose outcome the app cannot tell yet has no screen of its
  /// own: the flow closes to home, Ark is refreshed, and a snackbar says so.
  void _leaveIfUnsettled(ArkPaymentState state) {
    if (state case ArkPaymentEditing(:final failure?)
        when widget.transferAmount != null) {
      return _leaveRefused(failure);
    }
    final message = switch (state) {
      ArkPaymentUncertain() => context.loc.paymentUncertain,
      ArkPaymentSubmitted(:final operation)
          when operation.kind != ArkOperationKind.payment ||
              !_started(operation.status) =>
        operation.status == ArkOperationStatus.outcomeUnknown
            ? context.loc.paymentUncertain
            : operation.status.toTranslated(context),
      _ => null,
    };
    if (message == null || _left) return;
    _left = true;
    final owner = widget.cubit;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // Only for the owner that left: never a replacement's handlers.
      if (!mounted || !identical(owner, widget.cubit)) return;
      BullSnackBar.show(context, message: message);
      widget.onReconcile();
      _home();
    });
  }

  /// A transfer refused with nothing sent: back to where its amount was entered, saying why.
  void _leaveRefused(ArkFailure failure) {
    if (_left) return;
    _left = true;
    final owner = widget.cubit;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !identical(owner, widget.cubit)) return;
      BullSnackBar.show(context, message: failure.toTranslated(context));
      if (Navigator.canPop(context)) Navigator.pop(context);
    });
  }

  void _home() {
    final home = widget.onHome;
    if (home != null) {
      home();
    } else if (Navigator.canPop(context)) {
      Navigator.pop(context);
    }
  }

  /// Like the app's other completed flows.
  Widget _success(ArkAccountId account, ArkOperation operation) {
    final l10n = context.loc;
    final completed =
        operation.status == ArkOperationStatus.succeeded &&
        (_transitionId == null || operation.id == _transitionId);
    final confirmed = _confirmed;
    final amount = confirmed != null && confirmed.account == account
        ? confirmed.net
        : null;
    final fiat = amount == null
        ? null
        : arkFiatText(context, amount, widget.displayData?.price);
    return BullSuccessScreen(
      title: l10n.send,
      headline: completed
          ? l10n.paymentSent
          : operation.status == ArkOperationStatus.succeeded
          ? l10n.pending
          : operation.status.toTranslated(context),
      icon: completed
          ? null
          : ExcludeSemantics(
              child: BullIcon(
                BullIcons.schedule,
                size: 32,
                color: context.bull.textMuted,
              ),
            ),
      amountLine: amount == null
          ? null
          : fiat == null
          ? formatArkObservedSats(context, amount)
          : '${formatArkObservedSats(context, amount)} · ~$fiat',
      message: completed
          ? null
          : BullText(
              l10n.paymentPendingNote,
              role: BullTextRole.body,
              color: context.bull.textMuted,
              textAlign: TextAlign.center,
              maxLines: 4,
            ),
      onClose: _home,
    );
  }

  // Null until the preference is read: confirming waits for it, so a payment
  // can never take the animation path against a stored "off".
  bool? _animations;

  Future<void> _readAnimations() async {
    final read = widget.readPaymentAnimations;
    if (read == null) {
      _animations = true;
      return;
    }
    bool value;
    try {
      value = await read();
    } on Object {
      value = true;
    }
    if (mounted) setState(() => _animations = value);
  }

  @override
  void initState() {
    super.initState();
    unawaited(_readAnimations());
    _destination = widget.initialDestination;
    _amountStep = _destination.trim().isNotEmpty;
    _amount.text = arkInvoiceAmount(_destination)?.value.toString() ?? '';
    _listen();
  }

  @override
  void didUpdateWidget(ArkPaymentView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.cubit, widget.cubit)) {
      unawaited(_subscription.cancel());
      _destination = widget.initialDestination;
      _amount.text = arkInvoiceAmount(_destination)?.value.toString() ?? '';
      _amountStep = _destination.trim().isNotEmpty;
      _scanIntent = null;
      _scanFailed = false;
      _confirmed = null;
      _showTransition = false;
      _transitionId = null;
      _showDetails = false;
      ++_phase;
      _listen();
    } else if (oldWidget.onScan != widget.onScan) {
      _scanIntent = null;
      ++_phase;
    }
  }

  @override
  void dispose() {
    _scanIntent = null;
    _scanInFlight = null;
    unawaited(_subscription.cancel());
    _amount.dispose();
    super.dispose();
  }

  void _edit(
    ArkPaymentCubit owner,
    ArkAccountId account,
    int phase,
    String value, {
    required bool destination,
  }) {
    if (!_owns(owner, account) ||
        phase != _phase ||
        destination == _amountStep) {
      return;
    }
    final current = owner.state;
    if (current is! ArkPaymentEditing && current is! ArkPaymentQuoting) return;
    _scanIntent = null;
    owner.edit();
    if (!_owns(owner, account) || owner.state is! ArkPaymentEditing) return;
    setState(() {
      _scanFailed = false;
      if (destination) {
        _destination = value;
      } else {
        // The field already holds what was typed in it.
        if (_amount.text != value) _amount.text = value;
      }
    });
  }

  void _advance(
    ArkPaymentCubit owner,
    ArkAccountId account,
    ArkPaymentEditing state,
    int phase,
  ) {
    if (!_current(owner, account, state) ||
        phase != _phase ||
        _amountStep ||
        _destination.trim().isEmpty) {
      return;
    }
    _scanIntent = null;
    owner.edit();
    // An invoice that names its amount leaves nothing to type.
    final asked = arkInvoiceAmount(_destination);
    setState(() {
      _amountStep = true;
      if (asked != null) _amount.text = asked.value.toString();
      ++_phase;
    });
    if (asked == null) return;
    if (owner.state case final ArkPaymentEditing editing) {
      _review(owner, account, editing, _phase);
    }
  }

  void _review(
    ArkPaymentCubit owner,
    ArkAccountId account,
    ArkPaymentEditing state,
    int phase,
  ) {
    if (!_current(owner, account, state) ||
        phase != _phase ||
        !_amountStep ||
        !_hasAmount) {
      return;
    }
    unawaited(owner.review(destination: _destination, amount: _amount.text));
  }

  /// Asks first when the payment cancels an exit.
  Future<void> _send(
    ArkPaymentCubit owner,
    ArkAccountId account,
    ArkPaymentReview review,
  ) async {
    if (review.quote.cancelsExit) {
      if (!_current(owner, account, review)) return;
      if (!await ArkExitSpendSheet.confirm(context) || !mounted) return;
    }
    _confirm(owner, account, review);
  }

  void _confirm(
    ArkPaymentCubit owner,
    ArkAccountId account,
    ArkPaymentReview state, {
    bool cancel = false,
  }) {
    if (!_current(owner, account, state) ||
        state.quote.account != account ||
        state.quote.kind != ArkOperationKind.payment) {
      return;
    }
    if (!cancel && _animations == null) return;
    if (cancel) {
      owner.edit();
    } else {
      _confirmed = state.quote;
      final submission = owner.confirm();
      if (owner.state case ArkPaymentSubmitting(:final operationId)) {
        setState(() {
          _showTransition = _animations == true;
          _transitionId = operationId;
          _showDetails = false;
        });
      }
      unawaited(submission);
    }
  }

  void _back(
    ArkPaymentCubit owner,
    ArkAccountId account,
    ArkPaymentState state,
    int phase,
  ) {
    if (!_current(owner, account, state) || phase != _phase) return;
    _scanIntent = null;
    if (widget.transferAmount != null) {
      Navigator.pop(context);
    } else if (state is ArkPaymentReview &&
        state.quote.account == account &&
        state.quote.kind == ArkOperationKind.payment) {
      _confirm(owner, account, state, cancel: true);
      setState(() {
        _amountStep = true;
        ++_phase;
      });
    } else if (state is ArkPaymentEditing && _amountStep) {
      owner.edit();
      setState(() {
        _amountStep = false;
        ++_phase;
      });
    } else {
      Navigator.pop(context);
    }
  }

  Future<void> _scan(
    ArkPaymentCubit owner,
    ArkAccountId account,
    ArkPaymentEditing state,
    int phase,
    Future<String?> Function() scanner,
  ) async {
    if (!_current(owner, account, state) ||
        phase != _phase ||
        _amountStep ||
        _scanInFlight != null ||
        scanner != widget.onScan) {
      return;
    }
    final token = Object();
    setState(() {
      _scanInFlight = token;
      _scanIntent = token;
      _scanFailed = false;
    });
    try {
      final value = await scanner();
      if (value == null ||
          !_owns(owner, account) ||
          phase != _phase ||
          _amountStep ||
          owner.state is! ArkPaymentEditing ||
          !identical(_scanIntent, token) ||
          scanner != widget.onScan) {
        return;
      }
      _edit(owner, account, phase, value, destination: true);
    } on Exception {
      if (_owns(owner, account) &&
          phase == _phase &&
          !_amountStep &&
          identical(_scanIntent, token) &&
          scanner == widget.onScan) {
        setState(() => _scanFailed = true);
      }
    } finally {
      if (mounted && identical(_scanInFlight, token)) {
        setState(() {
          _scanInFlight = null;
          if (identical(_scanIntent, token)) _scanIntent = null;
        });
      }
    }
  }

  bool get _hasAmount => (BigInt.tryParse(_amount.text)?.sign ?? 0) > 0;

  /// The Status | Details frame of a sent payment, with the facts its review
  /// showed as the details. Its status view is given by the caller.
  Widget _views(Widget status, ArkOperation? operation) {
    if (_animations != true) return status;
    final l10n = context.loc;
    final amount = _confirmed?.net;
    final movement = switch (widget.cubit.state) {
      ArkPaymentSubmitted(:final movement) => movement,
      _ => null,
    };
    void showStatus() {
      if (mounted) setState(() => _showDetails = false);
    }

    return ArkPaymentViews(
      title: operation?.status == ArkOperationStatus.succeeded
          ? l10n.detailsPaymentSent
          : l10n.detailsPayment,
      showingStatus: !_showDetails,
      onShowingStatus: (status) {
        if (mounted) setState(() => _showDetails = !status);
      },
      detailsBack: showStatus,
      onClose: _showTransition ? _home : null,
      details: _details(operation),
      detailsPage: movement == null
          ? null
          : ArkMovementDetailsView(
              movement: movement,
              price: widget.displayData?.price,
              onClose: _home,
              onViewStatus: showStatus,
            ),
      hero: amount == null
          ? null
          : ArkDetailsAmount(
              amount: amount,
              sign: BullAmountSign.debit,
              price: widget.displayData?.price,
            ),
      status: status,
    );
  }

  List<Widget> _details(ArkOperation? operation) {
    final l10n = context.loc;
    final quote = _confirmed;
    return [
      if (quote?.destination case final value?)
        BullDetailsTableItem(
          label: l10n.toLabel,
          mutedLabel: true,
          displayWidget: BullCopyValue(
            value: value,
            text: bullShortIdentifier(value),
            textAlign: TextAlign.end,
            copiedMessage: l10n.copied,
          ),
        ),
      ArkReviewFact(label: l10n.movementFromWallet, value: l10n.title),
      ArkReviewFact(
        label: l10n.movementStatus,
        value: operation?.status.toTranslated(context) ?? l10n.loading,
      ),
      if (quote != null && quote.fee != Sats.zero)
        ArkDetailsFee(
          breakdown: ArkFeeBreakdown([
            (kind: ArkFeeKind.network, amount: quote.fee),
          ]),
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.loc;
    final owner = widget.cubit;
    final account = owner.account;
    final state = owner.state;
    final phase = _phase;
    final transitionId = _transitionId;
    if (_showTransition && transitionId != null) {
      final operation = switch (state) {
        ArkPaymentSubmitted(:final operation)
            when operation.id == transitionId &&
                operation.kind == ArkOperationKind.payment =>
          operation,
        _ => null,
      };
      final transitionPhase = switch (operation?.status) {
        ArkOperationStatus.succeeded => BullPaymentPhase.success,
        ArkOperationStatus.failed ||
        ArkOperationStatus.conflicted => BullPaymentPhase.failed,
        _ => BullPaymentPhase.sending,
      };
      void dismiss() {
        if (_owns(owner, account) && _transitionId == transitionId) {
          setState(() => _showTransition = false);
        }
      }

      final progress = arkPaymentProgress(
        operation?.status,
        steps: [l10n.operationPending, l10n.operationCompleted],
      );
      final amount = _confirmed?.net;
      return _views(
        BullPaymentTransition(
          network: BullPaymentNetwork.ark,
          phase: transitionPhase,
          statusTag: operation?.status.toTranslated(context),
          progress: progress,
          status: transitionPhase == BullPaymentPhase.success
              ? l10n.operationCompleted
              : operation?.status.toTranslated(context) ?? l10n.loading,
          useStatusCaption: true,
          amount: amount == null
              ? null
              : BullAmount.statusHero(
                  magnitude: amount,
                  sign: BullAmountSign.none,
                  fiatEquivalent: arkFiatText(
                    context,
                    amount,
                    widget.displayData?.price,
                    approximate: true,
                  ),
                ),
          onBackdropTap: dismiss,
          onBack: _home,
          onDone: dismiss,
        ),
        operation,
      );
    }
    final editing = state is ArkPaymentEditing || state is ArkPaymentQuoting;
    final review =
        state is ArkPaymentReview &&
            state.quote.account == account &&
            state.quote.kind == ArkOperationKind.payment
        ? state
        : null;
    if (state case ArkPaymentSubmitted(:final operation)
        when operation.kind == ArkOperationKind.payment &&
            _started(operation.status)) {
      return _views(_success(account, operation), operation);
    }
    final transfer = widget.transferAmount != null;
    final localBack =
        !transfer &&
        ((state is ArkPaymentEditing && _amountStep) || review != null);
    final scanner = widget.onScan;
    void setAddress(String value) {
      final current = owner.state;
      if (current is ArkPaymentEditing) {
        _edit(owner, account, phase, value, destination: true);
      }
    }

    final step = editing && transfer
        ? ArkPaymentPageStep.submitting
        : editing
        ? (_amountStep ? ArkPaymentPageStep.amount : ArkPaymentPageStep.address)
        : state is ArkPaymentSubmitting ||
              state is ArkPaymentSubmitted ||
              state is ArkPaymentUncertain
        ? ArkPaymentPageStep.submitting
        : ArkPaymentPageStep.review;
    final price = widget.displayData?.account == account
        ? widget.displayData?.price
        : null;
    return PopScope<Object?>(
      canPop: !localBack,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back(owner, account, state, phase);
      },
      child: ArkPaymentPage(
        data: ArkPaymentData(
          step: step,
          editable: state is ArkPaymentEditing,
          unavailable: state is ArkPaymentReview && review == null,
          scanFailed: _scanFailed,
          failure: switch (state) {
            ArkPaymentEditing(:final failure?) => failure.toRequestFailure(
              context,
            ),
            _ => null,
          },
          amount: _amount,
          amountFixed: arkInvoiceAmount(_destination) != null,
          unit:
              _unit ??
              BullAmountScope.maybeOf(context)?.snapshot.unit ??
              BitcoinUnit.sats,
          currency: price == null
              ? null
              : BullAmountCurrency(
                  code: price.currency.code,
                  decimals: price.currency.decimals,
                  price: price.fiatAmount,
                  priceAt: price.fetchedAt,
                ),
          destination: _destination,
          balanceSats: widget.observedSpendable?.value,
          hidden: !arkAmountsVisible(context),
        ),
        review: review == null
            ? const []
            : arkPaymentReview(
                context,
                review.quote,
                price,
                toWallet: widget.transferWallet,
              ),
        onBack: () => _back(owner, account, state, phase),
        onRetry: owner.edit,
        onAddress: setAddress,
        onAmount: (sats) => _edit(
          owner,
          account,
          phase,
          sats?.toString() ?? '',
          destination: false,
        ),
        onUnit: (unit) => setState(() => _unit = unit),
        onPaste: () async {
          final text = (await Clipboard.getData('text/plain'))?.text;
          if (mounted && text != null) setAddress(text);
        },
        onScan: () {
          // A callback kept from an earlier frame never acts for a
          // replaced owner or scanner, or after dispose.
          if (!mounted ||
              !identical(owner, widget.cubit) ||
              !identical(scanner, widget.onScan)) {
            return;
          }
          final current = owner.state;
          if (scanner == null) {
            setState(() => _scanFailed = true);
          } else if (_scanInFlight == null && current is ArkPaymentEditing) {
            unawaited(_scan(owner, account, current, phase, scanner));
          }
        },
        onContinue: switch (step) {
          ArkPaymentPageStep.review =>
            review == null || _animations == null
                ? null
                : () => unawaited(_send(owner, account, review)),
          ArkPaymentPageStep.amount =>
            state is ArkPaymentQuoting || !_hasAmount
                ? null
                : () {
                    if (state is ArkPaymentEditing) {
                      _review(owner, account, state, phase);
                    }
                  },
          ArkPaymentPageStep.address =>
            state is! ArkPaymentEditing || _destination.trim().isEmpty
                ? null
                : () {
                    final current = owner.state;
                    if (current is ArkPaymentEditing) {
                      _advance(owner, account, current, phase);
                    }
                  },
          ArkPaymentPageStep.submitting => null,
        },
      ),
    );
  }
}
