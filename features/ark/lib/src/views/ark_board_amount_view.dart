import 'package:ark/ark.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:ark_pages/ark_pages.dart'
    show ArkBoardAmountCopy, ArkBoardAmountData, ArkBoardAmountPage;
import 'package:primitives/primitives.dart';

import '../domain/ark_display_data_port.dart';
import '../domain/ark_failure.dart';
import '../presentation/ark_failure_l10n.dart';
import '../ark_amount.dart';

import '../presentation/ark_l10n.dart';

/// Input handoff only; no source wallet, fee estimate or funding authority.
class ArkBoardAmountView extends StatefulWidget {
  final ArkAccountConfig config;
  final void Function(ArkAccountConfig config, Sats amount)? onReviewRequest;
  final ArkDisplayData? displayData;
  final ArkFailure? failure;

  /// The server's minimum Board amount, when an observation provides it.
  final Sats? minimumBoard;

  /// The review is being prepared: the amount stays, nothing is editable.
  final bool busy;
  const ArkBoardAmountView({
    super.key,
    this.displayData,
    this.failure,
    this.minimumBoard,
    this.busy = false,
    required this.config,
    this.onReviewRequest,
  });
  @override
  State<ArkBoardAmountView> createState() => _ArkBoardAmountViewState();
}

class _ArkBoardAmountViewState extends State<ArkBoardAmountView> {
  /// The balance last shown for this account. Preparing a board reserves its
  /// coin, which makes the live balance unknown; until the review opens the
  /// screen keeps what the user saw when they pressed Continue.
  Sats? _shownAvailable;

  String _amount = '';
  int _epoch = 0;
  Object? _inputToken;
  bool _consumed = false;

  Object _binding(ArkAccountConfig c) => (
    c.id,
    c.arkUrl,
    c.primaryEsploraUrl,
    c.fallbackEsploraUrl,
    c.renewalThresholdBlocks,
  );
  bool _current(ArkBoardAmountView rendered, int epoch) =>
      mounted &&
      !_consumed &&
      epoch == _epoch &&
      _binding(rendered.config) == _binding(widget.config) &&
      identical(rendered.onReviewRequest, widget.onReviewRequest);

  Sats? _parse(String raw) {
    if (raw.isEmpty || raw.codeUnits.any((unit) => unit < 48 || unit > 57)) {
      return null;
    }
    final value = BigInt.tryParse(raw);
    if (value == null ||
        value <= BigInt.zero ||
        value > BigInt.from(2100000000000000)) {
      return null;
    }
    return Sats(value);
  }

  @override
  void didUpdateWidget(ArkBoardAmountView oldWidget) {
    super.didUpdateWidget(oldWidget);
    final changedConfig = _binding(oldWidget.config) != _binding(widget.config);
    if (changedConfig ||
        !identical(oldWidget.onReviewRequest, widget.onReviewRequest)) {
      ++_epoch;
      _inputToken = null;
      if (changedConfig) _amount = '';
      // Never clear consumption: replacement is not evidence of no effect.
    }
  }

  @override
  void dispose() {
    _inputToken = null;
    super.dispose();
  }

  void _edit(ArkBoardAmountView rendered, Object token, String value) {
    if (!identical(token, _inputToken) || !_current(rendered, _epoch)) return;
    setState(() {
      ++_epoch;
      _amount = value;
    });
  }

  void _review(ArkBoardAmountView rendered, int epoch, String raw) {
    if (!_current(rendered, epoch) || _amount != raw) return;
    final delegate = rendered.onReviewRequest;
    final amount = _parse(raw);
    if (delegate == null || amount == null) return;
    final display = widget.displayData;
    final available = display?.account == widget.config.id
        ? display?.available
        : null;
    if (available != null && amount.value > available.value) return;
    final minimum = rendered.minimumBoard;
    if (minimum != null && amount.value < minimum.value) return;
    setState(() => _consumed = true);
    _inputToken = null;
    delegate(rendered.config, amount); // A throw is not permission to retry.
  }

  @override
  Widget build(BuildContext context) {
    final token = Object();
    _inputToken = token;
    final rendered = widget;
    final epoch = _epoch;
    final raw = _amount;
    final l10n = context.loc;
    final id = rendered.config.id;
    final display = rendered.displayData;
    final source = display?.account == id ? display : null;
    final live = source?.available;
    // While the Board is prepared its coins get reserved, and the live
    // amount drops: keep showing what was available when Continue was
    // pressed, until the Board is ready or refused.
    final available = rendered.busy ? (_shownAvailable ?? live) : live;
    if (!rendered.busy) _shownAvailable = live;
    final amount = _parse(raw);
    final insufficient =
        amount != null && available != null && amount.value > available.value;
    final failure = rendered.failure;
    // Amount refusals read as field help; anything else stays a warning bar.
    final amountFailure = switch (failure) {
      ArkBoardBelowMinimumFailure() ||
      ArkPaymentInsufficientFundsFailure() ||
      ArkInvalidRequestFailure() => failure,
      _ => null,
    };
    final otherFailure = amountFailure == null ? failure : null;
    final minimum = rendered.minimumBoard;
    // Checked while typing; the server re-checks its current minimum anyway.
    final belowMinimum =
        amount != null && minimum != null && amount.value < minimum.value;
    final refusedBelowMinimum = failure is ArkBoardBelowMinimumFailure;
    final String? amountError = raw.isNotEmpty && amount == null
        ? l10n.boardAmountInvalid
        : insufficient
        ? l10n.insufficient
        : belowMinimum || refusedBelowMinimum
        ? null // The minimum line below turns red instead.
        : amountFailure?.toTranslated(context);
    final minimumText = switch ((minimum, failure)) {
      (final minimum?, _) => l10n.boardMinimum(minimum.value.toInt()),
      (null, ArkBoardBelowMinimumFailure(:final minimum)) => l10n.boardMinimum(
        minimum.value.toInt(),
      ),
      _ => null,
    };
    final minimumMissed =
        belowMinimum || (refusedBelowMinimum && amount == null);
    final enabled =
        !rendered.busy &&
        !_consumed &&
        rendered.onReviewRequest != null &&
        amount != null &&
        !insufficient &&
        !belowMinimum;
    return ArkBoardAmountPage(
      data: ArkBoardAmountData(
        available: formatArkObservedSats(context, available),
        amount: raw,
        amountError: amountError,
        minimumText: minimumText,
        minimumMissed: minimumMissed,
        failure: otherFailure?.toTranslated(context),
        busy: rendered.busy,
        inputDisabled: _consumed || rendered.busy,
        unavailable: rendered.onReviewRequest == null,
      ),
      copy: ArkBoardAmountCopy(
        continueAction: l10n.continueAction,
        boardToArk: l10n.boardToArk,
        boardIntro: l10n.boardIntro,
        availableOnchain: l10n.availableOnchain,
        amountToMove: l10n.amountToMove,
        satsUnit: l10n.satsUnit,
        maxAmount: l10n.maxAmount,
        nativeUnavailable: l10n.nativeUnavailable,
        loadingLabel: l10n.loading,
      ),
      fiat: amount == null
          ? null
          : ArkFiatAmount(amount: amount, price: source?.price),
      onBack: () => Navigator.pop(context),
      onEdit: (value) => _edit(rendered, token, value),
      onContinue: enabled ? () => _review(rendered, epoch, raw) : null,
    );
  }
}
