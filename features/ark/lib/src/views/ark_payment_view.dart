import 'dart:async';

import 'package:ark/ark.dart';
import 'package:ark_pages/ark_pages.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:address_view/address_view.dart' show AddressViewer;
import 'package:primitives/primitives.dart' show BitcoinUnit, Sats;
import 'package:send_pages/send_pages.dart'
    show
        SendAddressInput,
        SendDestinationError,
        SendDestinationKind,
        SendLocalizations,
        SendPaymentPage;

import '../ark_amount.dart';
import '../ark_payment_progress_policy.dart';
import '../ark_payment_views.dart';
import '../ark_review.dart';
import '../domain/ark_display_data_port.dart';
import '../domain/ark_fee_breakdown.dart';
import '../presentation/ark_failure_l10n.dart';
import '../presentation/ark_operation_status_l10n.dart';
import '../presentation/ark_payment_cubit.dart';

/// The caller replaces the owner for a full config or request replacement.
/// Local navigation and scanning never request a quote or submit a payment.
class ArkPaymentView extends StatefulWidget {
  final ArkPaymentCubit cubit;
  final String initialDestination;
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
  String? _committedDestination;
  String _amount = '';
  final _amountController = TextEditingController();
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

  void _home() {
    final home = widget.onHome;
    if (home != null) {
      home();
    } else {
      unawaited(Navigator.maybePop(context));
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
    _committedDestination = _destination;
    _amountStep = _destination.trim().isNotEmpty;
    _listen();
  }

  @override
  void didUpdateWidget(ArkPaymentView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.cubit, widget.cubit)) {
      unawaited(_subscription.cancel());
      _destination = widget.initialDestination;
      _committedDestination = _destination;
      _amount = '';
      _amountController.clear();
      _unit = null;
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
    _amountController.dispose();
    super.dispose();
  }

  void _edit(
    ArkPaymentCubit owner,
    ArkAccountId account,
    int phase,
    String value, {
    required bool destination,
    bool committed = true,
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
        _committedDestination = committed ? value : null;
      } else {
        _amount = value;
        if (_amountController.text != value) _amountController.text = value;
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
        owner.classifyDestination(_destination) == null) {
      return;
    }
    _scanIntent = null;
    owner.edit();
    setState(() {
      _committedDestination = _destination;
      _amountStep = true;
      ++_phase;
    });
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
        _amount.isEmpty) {
      return;
    }
    unawaited(owner.review(destination: _destination, amount: _amount));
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
    if (state is ArkPaymentReview &&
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

  Sats? get _preview {
    if (!RegExp(r'^[0-9]+$').hasMatch(_amount)) return null;
    final value = BigInt.tryParse(_amount);
    return value == null || value.isNegative ? null : Sats(value);
  }

  /// The Status | Details frame of a sent payment, with the facts its review
  /// showed as the details. Its status view is given by the caller.
  Widget _views(Widget status, ArkOperation? operation) {
    if (_animations != true) return status;
    final l10n = context.loc;
    final amount = _confirmed?.net;
    return ArkPaymentViews(
      title: operation?.status == ArkOperationStatus.succeeded
          ? l10n.detailsPaymentSent
          : l10n.detailsPayment,
      showingStatus: !_showDetails,
      onShowingStatus: (status) {
        if (mounted) setState(() => _showDetails = !status);
      },
      detailsBack: () {
        if (mounted) setState(() => _showDetails = false);
      },
      details: _details(operation),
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
            copyLabel: l10n.copy,
            semanticsLabel: l10n.toLabel,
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
      final funded =
          operation?.status == ArkOperationStatus.pending ||
          operation?.status == ArkOperationStatus.succeeded;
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
                  sign: funded ? BullAmountSign.debit : BullAmountSign.none,
                  fiatEquivalent: arkFiatText(
                    context,
                    amount,
                    widget.displayData?.price,
                    approximate: true,
                  ),
                ),
          onBackdropTap: dismiss,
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
    final busy = state is ArkPaymentQuoting;
    final localBack =
        (state is ArkPaymentEditing && _amountStep) || review != null;
    final scanner = widget.onScan;
    final destination = owner.classifyDestination(_destination);
    final recognised =
        destination != null && _committedDestination == _destination;
    void commitAddress(String value) {
      final current = owner.state;
      if (current is! ArkPaymentEditing ||
          !_owns(owner, account) ||
          phase != _phase ||
          _amountStep) {
        return;
      }
      if (_destination != value) {
        _edit(owner, account, phase, value, destination: true);
      } else if (_committedDestination != value) {
        setState(() => _committedDestination = value);
      }
    }

    void scanAddress() {
      // Callbacks kept from an earlier frame cannot act for a replacement.
      if (!_owns(owner, account) ||
          phase != _phase ||
          _amountStep ||
          !identical(scanner, widget.onScan)) {
        return;
      }
      final current = owner.state;
      if (current is! ArkPaymentEditing) return;
      if (scanner == null) {
        setState(() => _scanFailed = true);
      } else if (_scanInFlight == null) {
        unawaited(_scan(owner, account, current, phase, scanner));
      }
    }

    void back() => _back(owner, account, state, phase);

    final preview = _preview;
    final price = widget.displayData?.account == account
        ? widget.displayData?.price
        : null;
    final failure = switch (state) {
      ArkPaymentEditing(:final failure?) => failure.toRequestFailure(context),
      _ => null,
    };
    final visible = arkAmountsVisible(context);
    final balance = widget.observedSpendable;
    final unit =
        _unit ??
        BullAmountScope.maybeOf(context)?.snapshot.unit ??
        BitcoinUnit.sats;
    final kind = switch (destination?.kind) {
      ArkDestinationKind.ark => SendDestinationKind.ark,
      ArkDestinationKind.bolt11 => SendDestinationKind.lightningInvoice,
      ArkDestinationKind.bitcoin || null => SendDestinationKind.bitcoin,
    };
    final Widget content;
    if (editing) {
      final entry = SendPaymentPage(
        recipient: SendAddressInput(
          value: _destination,
          enabled: !busy,
          recognised: recognised,
          recognisedDisplayValue: destination?.value,
          valueActions: recognised
              ? AddressViewer.valueActions(
                  context,
                  address: destination.value,
                  value: _destination,
                  onChain: destination.kind == ArkDestinationKind.bitcoin,
                )
              : const [],
          kind: kind,
          amountSat: null,
          helper: _scanFailed ? l10n.arkCameraUnavailable : null,
          error:
              _committedDestination == _destination &&
                  _destination.trim().isNotEmpty &&
                  destination == null
              ? SendDestinationError.invalid
              : null,
          errorMessage: !_amountStep ? failure?.text(context) : null,
          onInput: commitAddress,
          onDraftChanged: (value) => _edit(
            owner,
            account,
            phase,
            value,
            destination: true,
            committed: false,
          ),
          onScan: scanAddress,
        ),
        amount: (
          canonicalUnit: BitcoinUnit.sats,
          controller: _amountController,
          currencyCode: null,
          currencies: const [],
          isLiquid: false,
          fixedByRequest: false,
          issue: null,
          focusNode: null,
          onEntryChanged: (entry) {
            if (entry.isEdit) {
              _edit(
                owner,
                account,
                phase,
                entry.sats?.toString() ?? '',
                destination: false,
              );
            }
          },
          isMax: false,
          maxLoading: false,
          maxAmountSat: null,
        ),
        amountReadOnly: busy,
        keepAmountVisibleWithKeyboard: true,
        amountEquivalent: preview == null
            ? ''
            : arkFiat(context, preview, price)?.text(context) ?? '',
        externalIssue: !_amountStep || failure == null
            ? null
            : (
                message: failure.text(context),
                concernsAmount: failure.concernsAmount,
              ),
        balanceSat: visible ? balance?.value.toInt() : null,
        balanceText: visible && balance != null && unit != BitcoinUnit.sats
            ? null
            : formatArkObservedSats(context, balance),
        walletId: null,
        wallets: const [],
        fixedSource: (label: l10n.arkTitle, network: l10n.arkTitle),
        unit: unit,
        onUnitChanged: (value) {
          if (_owns(owner, account) && phase == _phase) {
            setState(() => _unit = value);
          }
        },
        onWalletChanged: null,
        onBack: back,
        onSettings: () {},
        onMax: null,
        maxDisabledHint: l10n.arkMaxPaymentUnavailable,
        onContinue: switch (state) {
          ArkPaymentEditing() when _amountStep && _amount.isNotEmpty =>
            () => _review(owner, account, state, phase),
          ArkPaymentEditing() when !_amountStep && destination != null => () {
            final current = owner.state;
            if (current is ArkPaymentEditing) {
              _advance(owner, account, current, phase);
            }
          },
          _ => null,
        },
        recipientReady: _amountStep,
        recipientAddress: _amountStep ? _destination : null,
        isBusy: busy,
        showMax: true,
        showSettings: false,
      );
      content =
          Localizations.of<SendLocalizations>(context, SendLocalizations) !=
              null
          ? entry
          : Localizations.override(
              context: context,
              delegates: const [SendLocalizations.delegate],
              child: entry,
            );
    } else {
      content = ArkPaymentReviewPage(
        submitting:
            state is ArkPaymentSubmitting ||
            state is ArkPaymentSubmitted ||
            state is ArkPaymentUncertain,
        unavailable: state is ArkPaymentReview && review == null,
        review: review == null
            ? const []
            : arkPaymentReview(context, review.quote, price),
        onBack: back,
        onRetry: owner.edit,
        onConfirm: review == null || _animations == null
            ? null
            : () => _confirm(owner, account, review),
      );
    }
    return PopScope<Object?>(
      canPop: !localBack,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) back();
      },
      child: content,
    );
  }
}
