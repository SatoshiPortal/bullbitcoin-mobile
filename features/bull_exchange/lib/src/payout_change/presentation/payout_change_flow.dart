import 'package:bull_exchange/src/buy/presentation/buy_flow.dart'
    show BuyPayoutOwner, BuyPayoutWallet, asksPayoutOwner, buyInvoiceProblem;
import 'package:exchange/exchange.dart';
import 'package:exchange/steps.dart';
import 'package:meta/meta.dart';
import 'package:primitives/primitives.dart' show ConvertAmount;

/// Sending the bitcoin of a bought order somewhere else: load the order and
/// the wallets → pick a wallet or enter a destination → a server write through
/// the gate → done. Opened by order id.
@immutable
sealed class PayoutChangeState {
  const PayoutChangeState();
}

@immutable
final class PayoutChangeContext {
  final BuyOrder order;
  final List<BuyPayoutWallet> wallets;

  const PayoutChangeContext(this.order, this.wallets);

  int get amountSat => ConvertAmount.btcToSats(order.payoutAmount);

  /// A Liquid wallet takes any amount a Lightning payout had.
  BuyPayoutWallet? get firstChoice =>
      wallets.where((wallet) => wallet.rail == BtcNetwork.liquid).firstOrNull ??
      wallets.firstOrNull;
}

@immutable
final class PayoutChangeDraft {
  /// The picked wallet; null sends to [entered].
  final BuyPayoutWallet? wallet;
  final Destination? entered;
  final BuyPayoutOwner owner;

  const PayoutChangeDraft({
    this.wallet,
    this.entered,
    this.owner = const BuyPayoutOwner(),
  });

  bool get asksOwner => switch (entered) {
    final entered? => wallet == null && asksPayoutOwner(entered),
    null => false,
  };
}

/// Where the exchange is asked to pay the order.
@immutable
final class PayoutChangeTarget {
  final String orderId;
  final Destination destination;

  /// Whose wallet it is; null for the user's own.
  final String? ownerName;

  const PayoutChangeTarget({
    required this.orderId,
    required this.destination,
    this.ownerName,
  });
}

const payoutChangePolicy = ServerConfirmPolicy(
  writeKind: FinancialWriteKind.payoutChange,
);

/// The re-read after a change whose outcome is unknown. An order that does not
/// show the new destination can't tell: the flow checks again and never sends
/// the change twice.
ConfirmCheck<BuyOrder> payoutChangeCheck(
  PayoutChangeTarget target,
  ExchangeRead<Order> read,
) => switch (read) {
  ReadGot(value: final BuyOrder order)
      when _destinationOf(order, target) == target.destination.address =>
    ConfirmSeenApplied(order),
  ReadGot() => const ConfirmCheckFailed(ReadProblemMissing()),
  ReadSessionRejected() => const ConfirmCheckSessionRejected(),
  ReadMissing() ||
  ReadUnreachable() ||
  ReadMalformed() => ConfirmCheckFailed(ReadProblem.of(read)!),
};

String? _destinationOf(BuyOrder order, PayoutChangeTarget target) =>
    switch (target.destination.rail) {
      BtcNetwork.bitcoin => order.bitcoinAddress,
      BtcNetwork.liquid => order.liquidAddress,
      BtcNetwork.lightning =>
        target.destination is DestinationInvoice
            ? order.lightningInvoice
            : order.lightningAddress,
    };

typedef PayoutChangeConfirm = ServerConfirmState<PayoutChangeTarget, BuyOrder>;

final class PayoutChangeLoading extends PayoutChangeState {
  /// [ContextLoading] or [ContextFailed].
  final ContextLoadState<PayoutChangeContext> load;

  const PayoutChangeLoading(this.load);
}

/// The order was claimed or paid out meanwhile.
final class PayoutChangeUnavailable extends PayoutChangeState {
  const PayoutChangeUnavailable();
}

final class PayoutChangeEditing extends PayoutChangeState {
  final PayoutChangeContext context;
  final PayoutChangeDraft draft;

  /// The picked wallet is asked for an address.
  final bool resolving;

  /// That wallet has none to give.
  final bool addressUnavailable;

  const PayoutChangeEditing(
    this.context,
    this.draft, {
    this.resolving = false,
    this.addressUnavailable = false,
  });
}

final class PayoutChangeSending extends PayoutChangeState {
  final PayoutChangeContext context;
  final PayoutChangeDraft draft;

  /// Never [ConfirmConfirmed], [ConfirmSessionEnded] or [ConfirmLeft].
  final PayoutChangeConfirm confirm;

  const PayoutChangeSending(this.context, this.draft, this.confirm);
}

final class PayoutChangeSessionEnded extends PayoutChangeState {
  const PayoutChangeSessionEnded();
}

final class PayoutChangeClosed extends PayoutChangeState {
  /// The exchange has, or may have, the new destination.
  final bool changed;

  const PayoutChangeClosed({this.changed = false});
}

@immutable
sealed class PayoutChangeEvent {
  const PayoutChangeEvent();
}

final class PayoutChangeLoaded extends PayoutChangeEvent {
  final int attempt;
  final ExchangeRead<PayoutChangeContext> read;

  const PayoutChangeLoaded(this.attempt, this.read);
}

final class PayoutChangeEdited extends PayoutChangeEvent {
  final PayoutChangeDraft draft;

  const PayoutChangeEdited(this.draft);
}

/// The user confirmed where the bitcoin goes.
final class PayoutChangeSubmitted extends PayoutChangeEvent {
  final DateTime at;

  const PayoutChangeSubmitted(this.at);
}

/// The receive address of the picked wallet, null when it has none.
final class PayoutChangeAddressRead extends PayoutChangeEvent {
  final String? address;

  const PayoutChangeAddressRead(this.address);
}

final class PayoutChangeAnswered extends PayoutChangeEvent {
  final ServerConfirmEvent<PayoutChangeTarget, BuyOrder> event;

  const PayoutChangeAnswered(this.event);
}

final class PayoutChangeRetryPressed extends PayoutChangeEvent {
  const PayoutChangeRetryPressed();
}

final class PayoutChangeBackPressed extends PayoutChangeEvent {
  const PayoutChangeBackPressed();
}

final class PayoutChangeSessionLost extends PayoutChangeEvent {
  const PayoutChangeSessionLost();
}

@immutable
sealed class PayoutChangeEffect {
  const PayoutChangeEffect();
}

final class PayoutChangeLoad extends PayoutChangeEffect {
  final int attempt;

  const PayoutChangeLoad(this.attempt);
}

final class PayoutChangeReadAddress extends PayoutChangeEffect {
  final BuyPayoutWallet wallet;

  const PayoutChangeReadAddress(this.wallet);
}

final class PayoutChangeWrite extends PayoutChangeEffect {
  final ServerConfirmEffect<PayoutChangeTarget> effect;

  const PayoutChangeWrite(this.effect);
}

typedef PayoutChangeNext = StepNext<PayoutChangeState, PayoutChangeEffect>;

const _ended = PayoutChangeNext(PayoutChangeSessionEnded());
const _closed = PayoutChangeNext(PayoutChangeClosed());

PayoutChangeNext payoutChangeStart({required bool signedIn}) => signedIn
    ? const PayoutChangeNext(PayoutChangeLoading(ContextLoading(1)), [
        PayoutChangeLoad(1),
      ])
    : _ended;

PayoutChangeNext transitionPayoutChange(
  PayoutChangeState state,
  PayoutChangeEvent event,
) {
  if (event is PayoutChangeSessionLost && state is! PayoutChangeClosed) {
    return _ended;
  }
  return switch (state) {
    PayoutChangeLoading() => _loading(state, event),
    PayoutChangeEditing() => _editing(state, event),
    PayoutChangeSending() => _sending(state, event),
    PayoutChangeUnavailable() || PayoutChangeSessionEnded() =>
      event is PayoutChangeBackPressed ? _closed : PayoutChangeNext.stay(state),
    PayoutChangeClosed() => PayoutChangeNext.stay(state),
  };
}

PayoutChangeNext _loading(PayoutChangeLoading state, PayoutChangeEvent event) {
  final next = switch (event) {
    PayoutChangeLoaded(:final attempt, :final read) => transitionContextLoad(
      state.load,
      ContextLoaded(attempt, read),
    ),
    PayoutChangeRetryPressed() => transitionContextLoad(
      state.load,
      const ContextRetryPressed<PayoutChangeContext>(),
    ),
    PayoutChangeEdited() ||
    PayoutChangeSubmitted() ||
    PayoutChangeAddressRead() ||
    PayoutChangeAnswered() ||
    PayoutChangeBackPressed() ||
    PayoutChangeSessionLost() => null,
  };
  if (event is PayoutChangeBackPressed) return _closed;
  if (next == null || identical(next.state, state.load)) {
    return PayoutChangeNext.stay(state);
  }
  return switch (next.state) {
    ContextReady(:final context) => PayoutChangeNext(
      context.order.canChangePayout
          ? PayoutChangeEditing(
              context,
              PayoutChangeDraft(wallet: context.firstChoice),
            )
          : const PayoutChangeUnavailable(),
    ),
    ContextSessionRejected() => _ended,
    ContextLoading() || ContextFailed() => PayoutChangeNext(
      PayoutChangeLoading(next.state),
      [
        for (final effect in next.effects)
          switch (effect) {
            ContextFetch(:final attempt) => PayoutChangeLoad(attempt),
          },
      ],
    ),
  };
}

PayoutChangeNext _editing(PayoutChangeEditing state, PayoutChangeEvent event) {
  final PayoutChangeEditing(:context, :draft) = state;
  if (event is PayoutChangeBackPressed) return _closed;
  if (state.resolving) {
    if (event is! PayoutChangeAddressRead) return PayoutChangeNext.stay(state);
    final address = event.address;
    final wallet = draft.wallet;
    if (address == null || wallet == null) {
      return PayoutChangeNext(
        PayoutChangeEditing(context, draft, addressUnavailable: true),
      );
    }
    return _send(
      context,
      draft,
      PayoutChangeTarget(
        orderId: context.order.orderId,
        destination: DestinationAppWallet(
          wallet.walletId,
          wallet.rail,
          address,
        ),
      ),
    );
  }
  switch (event) {
    case PayoutChangeEdited(:final draft):
      return PayoutChangeNext(PayoutChangeEditing(context, draft));
    case PayoutChangeSubmitted(:final at) when canSubmitPayout(state, at):
      final wallet = draft.wallet;
      if (wallet != null) {
        return PayoutChangeNext(
          PayoutChangeEditing(context, draft, resolving: true),
          [PayoutChangeReadAddress(wallet)],
        );
      }
      final entered = draft.entered;
      if (entered == null) return PayoutChangeNext.stay(state);
      return _send(
        context,
        draft,
        PayoutChangeTarget(
          orderId: context.order.orderId,
          destination: entered,
          ownerName: draft.asksOwner ? draft.owner.fullName : null,
        ),
      );
    case PayoutChangeSubmitted() ||
        PayoutChangeLoaded() ||
        PayoutChangeAddressRead() ||
        PayoutChangeAnswered() ||
        PayoutChangeRetryPressed() ||
        PayoutChangeBackPressed() ||
        PayoutChangeSessionLost():
      return PayoutChangeNext.stay(state);
  }
}

/// Whether the draft of [state] says where the bitcoin goes, and whose wallet
/// that is.
bool canSubmitPayout(PayoutChangeEditing state, DateTime now) {
  final draft = state.draft;
  if (state.resolving) return false;
  if (draft.wallet != null) return true;
  return draft.entered != null &&
      buyInvoiceProblem(draft.entered, state.context.order, now) == null &&
      (!draft.asksOwner || draft.owner.isComplete);
}

PayoutChangeNext _send(
  PayoutChangeContext context,
  PayoutChangeDraft draft,
  PayoutChangeTarget target,
) => _confirmed(
  context,
  draft,
  serverConfirmStart<PayoutChangeTarget, BuyOrder>(target),
);

PayoutChangeNext _confirmed(
  PayoutChangeContext context,
  PayoutChangeDraft draft,
  ServerConfirmNext<PayoutChangeTarget, BuyOrder> next,
) => switch (next.state) {
  ConfirmConfirmed() => const PayoutChangeNext(
    PayoutChangeClosed(changed: true),
  ),
  ConfirmSessionEnded() => _ended,
  // Back from a refused or failed change: nothing took effect.
  ConfirmLeft() => PayoutChangeNext(PayoutChangeEditing(context, draft)),
  ConfirmConfirming() ||
  ConfirmWriteRefused() ||
  ConfirmFailed() ||
  ConfirmVerifying() ||
  ConfirmUnverified() => PayoutChangeNext(
    PayoutChangeSending(context, draft, next.state),
    [
      for (final effect in next.effects) PayoutChangeWrite(effect),
      // It may be too late to change the order: read it again.
      if (next.state is ConfirmFailed) const PayoutChangeLoad(1),
    ],
  ),
};

PayoutChangeNext _sending(PayoutChangeSending state, PayoutChangeEvent event) {
  final PayoutChangeSending(:context, :draft, :confirm) = state;
  final ServerConfirmEvent<PayoutChangeTarget, BuyOrder> step;
  switch (event) {
    case PayoutChangeAnswered(:final event):
      step = event;
    case PayoutChangeRetryPressed():
      step = const ConfirmRetryPressed();
    // Nothing took effect: the form it is shown on works again.
    case PayoutChangeEdited() || PayoutChangeSubmitted()
        when confirm is ConfirmFailed || confirm is ConfirmWriteRefused:
      return _editing(PayoutChangeEditing(context, draft), event);
    case PayoutChangeBackPressed():
      // It may have gone through: leave, never back to the form.
      if (confirm is ConfirmUnverified) {
        return const PayoutChangeNext(PayoutChangeClosed(changed: true));
      }
      step = const ConfirmBackPressed();
    case PayoutChangeLoaded(read: ReadGot(:final value))
        when confirm is ConfirmFailed && !value.order.canChangePayout:
      return const PayoutChangeNext(PayoutChangeUnavailable());
    case PayoutChangeEdited() ||
        PayoutChangeSubmitted() ||
        PayoutChangeLoaded() ||
        PayoutChangeAddressRead() ||
        PayoutChangeSessionLost():
      return PayoutChangeNext.stay(state);
  }
  final next = transitionServerConfirm(confirm, step);
  if (identical(next.state, confirm) && next.effects.isEmpty) {
    return PayoutChangeNext.stay(state);
  }
  return _confirmed(context, draft, next);
}
