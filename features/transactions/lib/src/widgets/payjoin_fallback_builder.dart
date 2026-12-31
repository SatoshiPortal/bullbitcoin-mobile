import 'dart:async';

import 'package:transactions/src/presentation/transactions_localizations_x.dart';
import 'package:primitives/primitives.dart';
import 'package:bull_logger/bull_logger.dart';
import 'package:clock/clock.dart';
import 'package:transactions_pages/transactions_pages.dart';
import 'package:transactions/src/presentation/blocs/transaction_details/transaction_details_cubit.dart';
import 'package:bull_payjoin/bull_payjoin.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:bull_ui/bull_ui.dart' show BullSnackBar;

/// Builds with the action that settles [payjoin] as a regular payment, or null
/// while that is not possible. Status and Details pin it in their own footer.
class PayjoinFallbackBuilder extends StatefulWidget {
  final PayjoinSession? payjoin;
  final Widget Function(
    BuildContext context,
    TransactionDetailsAction? fallback,
  )
  builder;

  const PayjoinFallbackBuilder({
    required this.payjoin,
    required this.builder,
    super.key,
  });

  @override
  State<PayjoinFallbackBuilder> createState() => _PayjoinFallbackBuilderState();
}

class _PayjoinFallbackBuilderState extends State<PayjoinFallbackBuilder> {
  static const _maxRetries = 3;

  late bool _isVisible;
  var _requestId = 0;
  var _retries = 0;
  Timer? _senderWaitTimer;
  Timer? _retryTimer;

  @override
  void initState() {
    super.initState();
    _isVisible = _initiallyVisible;
    _scheduleSenderWait();
    _refreshVisibility();
  }

  bool get _initiallyVisible =>
      widget.payjoin?.canManuallyBroadcastOriginalAt(clock.now()) ?? false;

  @override
  void dispose() {
    _senderWaitTimer?.cancel();
    _retryTimer?.cancel();
    super.dispose();
  }

  void _scheduleSenderWait() {
    _senderWaitTimer?.cancel();
    if (widget.payjoin case PayjoinReceiverSession(
      isOngoing: true,
      :final fallbackAvailableAt?,
    )) {
      final remaining = fallbackAvailableAt.difference(clock.now());
      if (remaining > Duration.zero) {
        _senderWaitTimer = Timer(remaining, _refreshVisibility);
      }
    }
  }

  @override
  void didUpdateWidget(PayjoinFallbackBuilder oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_visibilityKey(oldWidget.payjoin) != _visibilityKey(widget.payjoin)) {
      _isVisible = _initiallyVisible;
      _retryTimer?.cancel();
      _retries = 0;
      _scheduleSenderWait();
      _refreshVisibility();
    }
  }

  Object? _visibilityKey(PayjoinSession? payjoin) => payjoin == null
      ? null
      : (
          payjoin.id,
          payjoin.status,
          payjoin.txId,
          payjoin.originalTxId,
          payjoin.hasProposal,
          payjoin is PayjoinReceiverSession
              ? payjoin.fallbackAvailableAt
              : null,
          payjoin is PayjoinReceiverSession && payjoin.hasOriginalTransaction,
        );

  Future<void> _refreshVisibility() async {
    final requestId = ++_requestId;
    _retryTimer?.cancel();
    if (widget.payjoin == null) return;
    final result = await context
        .read<TransactionDetailsCubit>()
        .canBroadcastPayjoinOriginalTx();
    if (!mounted || requestId != _requestId) return;
    switch (result) {
      case Ok(value: true):
        _retries = 0;
        setState(() => _isVisible = true);
      case Ok(value: false):
        setState(() => _isVisible = false);
        // "Not yet" right at the deadline: the engine's wall clock can trail
        // the timer by a moment, so ask again shortly instead of waiting for
        // the session to change.
        if (_isAroundSenderDeadline) _scheduleRetry();
      case Err():
        // The check failed, not the eligibility: a passing network error
        // must not hide the fallback until the session changes again.
        _scheduleRetry();
    }
  }

  bool get _isAroundSenderDeadline {
    if (widget.payjoin case PayjoinReceiverSession(
      :final fallbackAvailableAt?,
    )) {
      final offset = clock.now().difference(fallbackAvailableAt).abs();
      return offset <= const Duration(seconds: 5);
    }
    return false;
  }

  void _scheduleRetry() {
    final ongoing = widget.payjoin?.isOngoing ?? false;
    if (!ongoing || _retries >= _maxRetries) return;
    _retries++;
    _retryTimer = Timer(
      Duration(seconds: 1 << (_retries - 1)),
      _refreshVisibility,
    );
  }

  void _broadcast() {
    log.info('Broadcast regular transaction after payjoin abort');
    final started = context
        .read<TransactionDetailsCubit>()
        .broadcastPayjoinOriginalTx();
    if (started) {
      BullSnackBar.show(
        context,
        message: context.loc.transactionPayjoinFallbackProcessing,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final broadcasting = context.select(
      (TransactionDetailsCubit cubit) =>
          cubit.state.isBroadcastingPayjoinOriginalTx,
    );
    final payjoin = widget.payjoin;
    return widget.builder(
      context,
      payjoin == null || !_isVisible
          ? null
          : (
              kind: payjoin is PayjoinSenderSession
                  ? .sendWithoutPayjoin
                  : .receiveWithoutPayjoin,
              onPressed: broadcasting ? null : _broadcast,
            ),
    );
  }
}
