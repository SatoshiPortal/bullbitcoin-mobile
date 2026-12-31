import 'package:bull_exchange/src/payin/payin_runner.dart';
import 'package:bull_exchange/src/payin/spend_options.dart';
import 'package:bull_exchange/src/sell/domain/sell_wallet_funds.dart';
import 'package:exchange/exchange.dart';
import 'package:exchange/steps.dart';
import 'package:meta/meta.dart';

/// The sell flow (composition §5, Sell column): session → account and
/// wallets load → amount (any market, fiat or BTC) with the payin source
/// picked beside it → payout (the fiat
/// balance, or an own recipient on the market's rails with its
/// requirements) → order create and quote → payin → done. Every state holds
/// the session it opened with and only the data valid in it.
@immutable
sealed class SellFlowState {
  const SellFlowState();

  List<Object?> get _props;

  @override
  bool operator ==(Object other) =>
      other is SellFlowState &&
      other.runtimeType == runtimeType &&
      _listEquals(other._props, _props);

  @override
  int get hashCode => Object.hash(runtimeType, Object.hashAll(_props));

  @override
  String toString() => '$runtimeType';
}

bool _listEquals(List<Object?> a, List<Object?> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// An app wallet a sale can pay in from: one this device signs for.
@immutable
final class SellWallet {
  final String walletId;
  final BtcNetwork rail;
  final String? label;

  /// One of the app's wallets created at setup.
  final bool isDefault;

  const SellWallet({
    required this.walletId,
    required this.rail,
    this.label,
    this.isDefault = false,
  });

  PayinFromAppWallet get source =>
      PayinFromAppWallet(walletId, rail, label: label, isDefault: isDefault);

  @override
  bool operator ==(Object other) =>
      other is SellWallet &&
      other.walletId == walletId &&
      other.rail == rail &&
      other.label == label &&
      other.isDefault == isDefault;

  @override
  int get hashCode => Object.hash(walletId, rail, label, isDefault);
}

/// The account and the wallets a sale can pay in from.
@immutable
final class SellContext {
  final UserSummary summary;

  /// The order limits the exchange answered in this flow, per currency:
  /// the amount step checks them before the next order.
  final Map<FiatCurrency, AmountLimits> limits;

  final List<SellWallet> wallets;

  const SellContext(
    this.summary, {
    this.limits = const {},
    this.wallets = const [],
  });

  SellWallet? walletOf(PayinSource? source) {
    if (source case PayinFromAppWallet(:final walletId, :final rail)) {
      for (final wallet in wallets) {
        if (wallet.walletId == walletId && wallet.rail == rail) return wallet;
      }
    }
    return null;
  }

  /// The source picked when the flow opens: the one Liquid wallet created
  /// at setup, else the first wallet; none when several Liquid setup
  /// wallets conflict, or there is no wallet.
  PayinSource? get initialSource {
    final liquidDefaults = [
      for (final wallet in wallets)
        if (wallet.isDefault && wallet.rail == BtcNetwork.liquid) wallet,
    ];
    return switch (liquidDefaults) {
      [final wallet] => wallet.source,
      [] => wallets.isEmpty ? null : wallets.first.source,
      [_, _, ...] => null,
    };
  }

  AmountContext get amountContext => AmountContext(
    kycGroups: summary.kycGroups,
    balances: {
      for (final balance in summary.balances)
        if (ExchangeCatalog.parse(balance.currencyCode) case KnownCurrency(
          :final market,
        ))
          market.currency: balance.amount,
    },
    limits: limits,
  );

  /// This context, knowing the order limit the exchange refused for.
  SellContext withExchangeLimit(ExchangeOrderLimit limit) => SellContext(
    summary,
    limits: amountContext.withExchangeLimit(limit).limits,
    wallets: wallets,
  );

  /// [loaded] (a reload), keeping the limits this flow learned.
  SellContext withAccount(SellContext loaded) =>
      SellContext(loaded.summary, limits: limits, wallets: loaded.wallets);

  Market? get preferredMarket => switch (summary.currency) {
    final code? => switch (ExchangeCatalog.parse(code)) {
      KnownCurrency(:final market) => market,
      UnknownCurrency() => null,
    },
    null => null,
  };

  @override
  bool operator ==(Object other) =>
      other is SellContext &&
      other.summary == summary &&
      _sameLimits(other.limits, limits) &&
      _listEquals(other.wallets, wallets);

  @override
  int get hashCode => Object.hash(summary, Object.hashAll(wallets));
}

@immutable
final class SellOpen {
  final ExchangeSession session;
  final SellContext context;

  const SellOpen(this.session, this.context);

  @override
  bool operator ==(Object other) =>
      other is SellOpen && other.session == session && other.context == context;

  @override
  int get hashCode => Object.hash(session, context);
}

/// Where the sale's fiat goes.
@immutable
sealed class SellPayout {
  const SellPayout();
}

/// The account's fiat balance in the amount's currency.
final class SellToBalance extends SellPayout {
  const SellToBalance();

  @override
  bool operator ==(Object other) => other is SellToBalance;

  @override
  int get hashCode => (SellToBalance).hashCode;
}

/// An own recipient on the market's rails, its requirements met: the order
/// is a payment order to it, with its payout params (Interac answer
/// included when the rail asks for one).
final class SellToRecipient extends SellPayout {
  final ReadyRecipient recipient;

  const SellToRecipient(this.recipient);

  @override
  bool operator ==(Object other) =>
      other is SellToRecipient && other.recipient == recipient;

  @override
  int get hashCode => Object.hash(SellToRecipient, recipient);
}

/// What the payout page offers: the balance, or a recipient (then picked).
enum SellPayoutChoice { balance, recipient }

/// The order create: the entered amount, paid in from [source], to [payout].
@immutable
final class SellRequest {
  final EnteredAmount amount;
  final PayinSource source;
  final SellPayout payout;

  const SellRequest(this.amount, this.source, this.payout);

  /// The amount as the user entered it.
  OrderAmount get orderAmount => switch (amount.enteredIn) {
    AmountUnit.fiat => FiatAmount(amount.fiat),
    AmountUnit.bitcoin => BitcoinAmount(amount.sats / 100000000),
  };

  OrderCreateSent get sent => switch (payout) {
    SellToBalance() => OrderCreateSent(
      type: OrderType.sell,
      amount: orderAmount,
      currency: amount.market.currency,
    ),
    SellToRecipient(:final recipient) => OrderCreateSent(
      type: OrderType.fiatPayment,
      amount: orderAmount,
      currency: amount.market.currency,
      recipientId: recipient.orderParams.recipientId,
    ),
  };

  @override
  bool operator ==(Object other) =>
      other is SellRequest &&
      other.amount == amount &&
      other.source == source &&
      other.payout == payout;

  @override
  int get hashCode => Object.hash(amount, source, payout);
}

/// Sell's amount policy: any market, fiat or BTC, the KYC level checked
/// against the market's limits; the bitcoin comes from a wallet, so there
/// is no fiat balance to check.
const sellAmountPolicy = AmountPolicy(
  currencySource: CurrencyPicker(ExchangeCatalog.markets),
  allowBitcoinUnit: true,
  checkBalance: false,
  onShortfall: BalanceShortfall.block,
  checkKyc: true,
  withDescription: false,
);

String _orderId(Order order) => order.orderId;

/// A sell or payment order holds a price lock until its deadline.
const sellOrderPolicy = OrderPolicy<Order>(idOf: _orderId, locks: true);

const sellRequirementsPolicy = RequirementsPolicy();

/// The order watch after the payin: bounded, as every watch.
const sellPayinPolicy = PayinPolicy(
  maxPolls: 120,
  maxDuration: Duration(minutes: 10),
  maxUnreadable: 5,
);

/// The recipients a sale may pay: the user's own, on the market's rails.
RecipientFilter sellRecipientFilter(Market market) =>
    RecipientFilter(rails: market.payoutRails, owner: RecipientOwnership.own);

/// Whether [source] can pay in: an app wallet on a rail the app can spend
/// from, or any rail that can be paid from outside.
bool sellSourceAllowed(PayinSource source) => switch (source) {
  PayinFromAppWallet(:final rail) => rail.rail.canBeAppWallet,
  PayinFromExternal(:final rail) => rail.rail.canBeExternalPayin,
};

typedef SellOrderState = OrderStepState<SellRequest, Order>;
typedef SellOrderEvent = OrderStepEvent<SellRequest, Order>;
typedef SellPayinState = PayinState<PayinSpend>;
typedef SellPayinEvent = PayinEvent<PayinSpend>;

final class SellLoading extends SellFlowState {
  final ExchangeSession session;

  /// [ContextLoading] or [ContextFailed].
  final ContextLoadState<SellContext> load;

  const SellLoading(this.session, this.load);

  @override
  List<Object?> get _props => [session, load];
}

/// The amount and, beside it, the wallet (or outside rail) that pays the
/// bitcoin in; Continue needs both.
final class SellAmount extends SellFlowState {
  final SellOpen open;

  /// Never [AmountDone] or [AmountSessionRejected].
  final AmountEntryState amount;

  final PayinSource? source;

  /// Max was pressed and the wallet's maximum could not be read.
  final bool maxUnavailable;

  /// The picked app wallet's funds, checked against the amount on Continue.
  final SellFunds funds;

  const SellAmount(
    this.open,
    this.amount, [
    this.source,
    this.maxUnavailable = false,
    this.funds = const SellFundsNotChecked(),
  ]);

  @override
  List<Object?> get _props => [open, amount, source, maxUnavailable, funds];
}

/// What the amount step knows of the picked app wallet's funds: Continue
/// reads them before the order, so a sale the wallet cannot pay is caught
/// on the amount and not after the order is placed.
@immutable
sealed class SellFunds {
  const SellFunds();
}

final class SellFundsNotChecked extends SellFunds {
  const SellFundsNotChecked();

  @override
  bool operator ==(Object other) => other is SellFundsNotChecked;

  @override
  int get hashCode => (SellFundsNotChecked).hashCode;
}

/// Continue was pressed with [amount]: the wallet is being read.
final class SellFundsChecking extends SellFunds {
  final EnteredAmount amount;

  const SellFundsChecking(this.amount);

  @override
  bool operator ==(Object other) =>
      other is SellFundsChecking && other.amount == amount;

  @override
  int get hashCode => Object.hash(SellFundsChecking, amount);
}

/// The wallet can't pay the amount and a fee: Max would sell
/// [availableSats]; null when no max can be named (the fee reserve takes
/// everything, or the fee rate is unknown).
final class SellFundsShort extends SellFunds {
  final int? availableSats;

  const SellFundsShort(this.availableSats);

  @override
  bool operator ==(Object other) =>
      other is SellFundsShort && other.availableSats == availableSats;

  @override
  int get hashCode => Object.hash(SellFundsShort, availableSats);
}

/// The fiat balance or a recipient.
final class SellPayoutPick extends SellFlowState {
  final SellOpen open;
  final EnteredAmount amount;
  final PayinSource source;

  const SellPayoutPick(this.open, this.amount, this.source);

  @override
  List<Object?> get _props => [open, amount, source];
}

/// Picking one of the user's own recipients on the market's rails.
final class SellRecipient extends SellFlowState {
  final SellOpen open;
  final EnteredAmount amount;
  final PayinSource source;
  final Recipient? refused;

  const SellRecipient(this.open, this.amount, this.source, {this.refused});

  RecipientFilter get filter => sellRecipientFilter(amount.market);

  @override
  List<Object?> get _props => [open, amount, source, refused];
}

final class SellRequirements extends SellFlowState {
  final SellOpen open;
  final EnteredAmount amount;
  final PayinSource source;
  final RequirementsRunning requirements;

  const SellRequirements(
    this.open,
    this.amount,
    this.source,
    this.requirements,
  );

  @override
  List<Object?> get _props => [open, amount, source, requirements];
}

/// Creating the order and holding its quote; [OrderQuoted] is the review
/// with Confirm (live quote only).
final class SellOrdering extends SellFlowState {
  final SellOpen open;
  final SellRequest request;

  /// Never [OrderPlaced], [OrderCommitted], [OrderLeft] or
  /// [OrderSessionEnded].
  final SellOrderState order;

  /// How the payin will be built, chosen on the review.
  final SpendOptionsState spend;

  const SellOrdering(this.open, this.request, this.order, this.spend);

  @override
  List<Object?> get _props => [open, request, order, spend];
}

/// Paying the committed order in.
final class SellPaying extends SellFlowState {
  final SellOpen open;
  final SellRequest request;
  final QuotedOrder<Order> quoted;

  /// Never [PayinCompleted], [PayinQuoteLapsed], [PayinLeft],
  /// [PayinLeftPending] or [PayinSessionEnded].
  final SellPayinState payin;

  /// The options the payin started with; Back to the review keeps them.
  final SpendOptionsState spend;

  const SellPaying(
    this.open,
    this.request,
    this.quoted,
    this.payin,
    this.spend,
  );

  @override
  List<Object?> get _props => [open, request, quoted, payin, spend];
}

/// The exchange received the payin (under review included). Says "payment
/// received", not "order completed" (SELL-11).
final class SellDone extends SellFlowState {
  final SellOpen open;
  final Order order;
  final String? txid;

  const SellDone(this.open, this.order, this.txid);

  @override
  List<Object?> get _props => [open, order.orderId, txid];
}

final class SellSessionEnded extends SellFlowState {
  const SellSessionEnded();

  @override
  List<Object?> get _props => const [];
}

final class SellClosed extends SellFlowState {
  const SellClosed();

  @override
  List<Object?> get _props => const [];
}

@immutable
sealed class SellFlowEvent {
  const SellFlowEvent();
}

final class SellContextLoaded extends SellFlowEvent {
  final int attempt;
  final ExchangeRead<SellContext> read;

  const SellContextLoaded(this.attempt, this.read);
}

final class SellRetryPressed extends SellFlowEvent {
  const SellRetryPressed();
}

final class SellAmountChanged extends SellFlowEvent {
  final AmountEntryEvent event;

  const SellAmountChanged(this.event);
}

/// Back from the KYC detour; the account is read again.
final class SellKycReturned extends SellFlowEvent {
  const SellKycReturned();
}

final class SellDetourLoaded extends SellFlowEvent {
  final ExchangeRead<SellContext> read;

  const SellDetourLoaded(this.read);
}

/// Max: read what the picked app wallet can sell, now.
final class SellMaxPressed extends SellFlowEvent {
  const SellMaxPressed();
}

/// What [source] can sell, in sats; null when it could not be read. [draft]
/// is the amount Max was pressed on: the answer lands only while it is
/// still the one being edited.
final class SellMaxRead extends SellFlowEvent {
  final PayinFromAppWallet source;
  final AmountDraft draft;
  final int? sats;

  const SellMaxRead(this.source, this.draft, this.sats);
}

/// What [source] holds, read for the Continue on [amount].
final class SellFundsRead extends SellFlowEvent {
  final PayinFromAppWallet source;
  final EnteredAmount amount;
  final SellWalletFunds funds;

  const SellFundsRead(this.source, this.amount, this.funds);
}

final class SellSourcePicked extends SellFlowEvent {
  final PayinSource source;

  const SellSourcePicked(this.source);
}

final class SellPayoutPicked extends SellFlowEvent {
  final SellPayoutChoice choice;

  const SellPayoutPicked(this.choice);
}

final class SellRecipientPicked extends SellFlowEvent {
  final Recipient recipient;

  const SellRecipientPicked(this.recipient);
}

final class SellRequirementsChanged extends SellFlowEvent {
  final RequirementsEvent event;

  const SellRequirementsChanged(this.event);
}

final class SellOrderChanged extends SellFlowEvent {
  final SellOrderEvent event;

  const SellOrderChanged(this.event);
}

/// Confirm on a live quote, [at] the time pressed (the payin checks the
/// order's deadline against it).
final class SellConfirmPressed extends SellFlowEvent {
  final DateTime at;

  const SellConfirmPressed(this.at);
}

/// A change of the review's spend options (or one of their answers).
final class SellSpendChanged extends SellFlowEvent {
  final SpendOptionsEvent event;

  const SellSpendChanged(this.event);
}

final class SellPayinChanged extends SellFlowEvent {
  final SellPayinEvent event;

  const SellPayinChanged(this.event);
}

final class SellBackPressed extends SellFlowEvent {
  const SellBackPressed();
}

final class SellDonePressed extends SellFlowEvent {
  const SellDonePressed();
}

final class SellVisibilityChanged extends SellFlowEvent {
  final bool visible;

  const SellVisibilityChanged({required this.visible});
}

final class SellSessionChanged extends SellFlowEvent {
  final ExchangeSession? session;

  const SellSessionChanged(this.session);
}

@immutable
sealed class SellFlowEffect {
  const SellFlowEffect();

  Object get _value;

  @override
  bool operator ==(Object other) =>
      other is SellFlowEffect &&
      other.runtimeType == runtimeType &&
      other._value == _value;

  @override
  int get hashCode => Object.hash(runtimeType, _value);

  @override
  String toString() => '$runtimeType($_value)';
}

final class SellLoadContext extends SellFlowEffect {
  final int attempt;

  const SellLoadContext(this.attempt);

  @override
  Object get _value => attempt;
}

/// Read the account again after the KYC detour.
final class SellReloadForDetour extends SellFlowEffect {
  const SellReloadForDetour();

  @override
  Object get _value => 0;
}

final class SellFetchRate extends SellFlowEffect {
  final Market market;

  const SellFetchRate(this.market);

  @override
  Object get _value => market;
}

/// Read the maximum [source] can sell: its coins less a fee reserve.
/// Answer [SellMaxRead] with the same [draft].
final class SellReadMax extends SellFlowEffect {
  final PayinFromAppWallet source;
  final AmountDraft draft;

  const SellReadMax(this.source, this.draft);

  @override
  Object get _value => (source, draft);
}

/// Read what [source] can sell, for the Continue on [amount]. Answer
/// [SellFundsRead] with the same [amount].
final class SellCheckFunds extends SellFlowEffect {
  final PayinFromAppWallet source;
  final EnteredAmount amount;

  const SellCheckFunds(this.source, this.amount);

  @override
  Object get _value => (source, amount);
}

final class SellRequirementsEffect extends SellFlowEffect {
  final RequirementsEffect effect;

  const SellRequirementsEffect(this.effect);

  @override
  Object get _value => effect;
}

final class SellOrderEffect extends SellFlowEffect {
  final OrderStepEffect<SellRequest> effect;

  const SellOrderEffect(this.effect);

  @override
  Object get _value => effect;
}

final class SellSpendEffect extends SellFlowEffect {
  final SpendOptionsEffect effect;

  const SellSpendEffect(this.effect);

  @override
  Object get _value => effect;
}

final class SellPayinEffect extends SellFlowEffect {
  final PayinEffect<PayinSpend> effect;

  const SellPayinEffect(this.effect);

  @override
  Object get _value => effect;
}

typedef SellFlowNext = StepNext<SellFlowState, SellFlowEffect>;

const _ended = SellFlowNext(SellSessionEnded());
const _closed = SellFlowNext(SellClosed());

SellFlowNext sellFlowStart(ExchangeSession? session) => switch (session) {
  final session? => SellFlowNext(
    SellLoading(session, const ContextLoading(1)),
    [const SellLoadContext(1)],
  ),
  null => _ended,
};

SellFlowNext transitionSellFlow(SellFlowState state, SellFlowEvent event) {
  if (event case SellSessionChanged(:final session)) {
    final current = _sessionOf(state);
    return current != null && current != session
        ? SellFlowNext(const SellSessionEnded(), _stopAll(state))
        : SellFlowNext.stay(state);
  }
  return switch (state) {
    SellLoading() => _loading(state, event),
    SellAmount() => _amount(state, event),
    SellPayoutPick() => _payout(state, event),
    SellRecipient() => _recipient(state, event),
    SellRequirements() => _requirements(state, event),
    SellOrdering() => _ordering(state, event),
    SellPaying() => _paying(state, event),
    SellDone() => _terminal(state, event),
    SellSessionEnded() => _terminal(state, event),
    SellClosed() => SellFlowNext.stay(state),
  };
}

ExchangeSession? _sessionOf(SellFlowState state) => switch (state) {
  SellLoading(:final session) => session,
  SellAmount(:final open) ||
  SellPayoutPick(:final open) ||
  SellRecipient(:final open) ||
  SellRequirements(:final open) ||
  SellOrdering(:final open) ||
  SellPaying(:final open) ||
  SellDone(:final open) => open.session,
  SellSessionEnded() || SellClosed() => null,
};

/// What a session change stops: the quote timers of a held order, the
/// payjoin watch and order watch of a payin, the requirement polls.
List<SellFlowEffect> _stopAll(SellFlowState state) => switch (state) {
  SellOrdering(order: OrderQuoted(:final quoted)) => [
    SellOrderEffect(OrderStopTimers(quoted.id)),
  ],
  SellPaying(:final quoted, :final payin) => [
    if (payin
        case PayinPayjoinNegotiating(:final sessionId) ||
            PayinPayjoinPaused(:final sessionId))
      SellPayinEffect(PayinStopPayjoin(sessionId)),
    SellPayinEffect(PayinWatchEffect(WatchStop(quoted.id))),
  ],
  // Requirement polls are bounded by their deadlines; their late answers
  // find no Requirements state and are dropped.
  SellLoading() ||
  SellRequirements() ||
  SellAmount() ||
  SellPayoutPick() ||
  SellRecipient() ||
  SellOrdering() ||
  SellDone() ||
  SellSessionEnded() ||
  SellClosed() => const [],
};

/// A step's answer to the flow: a stay of the step is a stay of the flow.
SellFlowNext _stepped<S, F>(
  SellFlowState flow,
  StepNext<S, F> next,
  S current,
  SellFlowNext Function(StepNext<S, F> next) map,
) => identical(next.state, current) && next.effects.isEmpty
    ? SellFlowNext.stay(flow)
    : map(next);

SellFlowNext _loading(SellLoading state, SellFlowEvent event) {
  final ContextLoadEvent<SellContext> loadEvent;
  switch (event) {
    case SellContextLoaded(:final attempt, :final read):
      loadEvent = ContextLoaded(attempt, read);
    case SellRetryPressed():
      loadEvent = const ContextRetryPressed();
    case SellBackPressed() || SellDonePressed():
      return _closed;
    case SellAmountChanged() ||
        SellKycReturned() ||
        SellDetourLoaded() ||
        SellSourcePicked() ||
        SellPayoutPicked() ||
        SellRecipientPicked() ||
        SellRequirementsChanged() ||
        SellOrderChanged() ||
        SellConfirmPressed() ||
        SellPayinChanged() ||
        SellSpendChanged() ||
        SellVisibilityChanged() ||
        SellMaxPressed() ||
        SellMaxRead() ||
        SellFundsRead() ||
        SellSessionChanged():
      return SellFlowNext.stay(state);
  }
  final next = transitionContextLoad(state.load, loadEvent);
  if (identical(next.state, state.load)) return SellFlowNext.stay(state);
  return switch (next.state) {
    ContextReady(:final context) => _amountNext(
      SellOpen(state.session, context),
      amountEntryStart(
        sellAmountPolicy,
        context.amountContext,
        preferred: context.preferredMarket,
      ),
      context.initialSource,
    ),
    ContextSessionRejected() => _ended,
    ContextLoading() || ContextFailed() => SellFlowNext(
      SellLoading(state.session, next.state),
      [
        for (final effect in next.effects)
          switch (effect) {
            ContextFetch(:final attempt) => SellLoadContext(attempt),
          },
      ],
    ),
  };
}

SellFlowNext _amountNext(
  SellOpen open,
  AmountEntryNext next,
  PayinSource? source,
) => switch (next.state) {
  AmountDone(:final amount) => switch (source) {
    final source? => SellFlowNext(SellPayoutPick(open, amount, source)),
    // Continue waits for a source; never leave the amount without one.
    null => _amountNext(
      open,
      transitionAmountEntry(
        sellAmountPolicy,
        next.state,
        const AmountEditRequested(),
      ),
      null,
    ),
  },
  AmountSessionRejected() => _ended,
  AmountNoMarket() ||
  AmountEditing() ||
  AmountKycDetour() ||
  AmountFundingDetour() => SellFlowNext(SellAmount(open, next.state, source), [
    for (final effect in next.effects)
      ...switch (effect) {
        AmountFetchRate(:final market) => [SellFetchRate(market)],
        // The detour page opens KYC; its return is SellKycReturned.
        // Sell offers no funding (no fiat balance is spent).
        AmountOpenKyc() || AmountOpenFunding() => const <SellFlowEffect>[],
      },
  ]),
};

SellFlowNext _amount(SellAmount state, SellFlowEvent event) => switch (event) {
  // Continue waits for the source the bitcoin comes from.
  SellAmountChanged(event: AmountContinuePressed()) when state.source == null =>
    SellFlowNext.stay(state),
  // An edit while the funds are read makes their answer stale; a second
  // Continue waits for it.
  SellAmountChanged(event: AmountContinuePressed())
      when state.funds is SellFundsChecking =>
    SellFlowNext.stay(state),
  SellAmountChanged(:final event) => _stepped(
    state,
    transitionAmountEntry(sellAmountPolicy, state.amount, event),
    state.amount,
    (next) => switch ((next.state, state.source)) {
      // An app wallet pays the order: its funds are read before going on.
      (AmountDone(:final amount), final PayinFromAppWallet source) =>
        SellFlowNext(
          SellAmount(
            state.open,
            state.amount,
            source,
            false,
            SellFundsChecking(amount),
          ),
          [SellCheckFunds(source, amount)],
        ),
      // Nothing to read: an outside wallet pays, or the step is not done.
      (AmountDone(), PayinFromExternal() || null) ||
      (
        AmountNoMarket() ||
            AmountEditing() ||
            AmountKycDetour() ||
            AmountFundingDetour() ||
            AmountSessionRejected(),
        PayinFromAppWallet() || PayinFromExternal() || null,
      ) => _amountNext(state.open, next, state.source),
    },
  ),
  // Only the answer for the Continue being checked lands: an edit, another
  // wallet or Back since then made it stale.
  SellFundsRead(:final source, :final amount, :final funds)
      when source == state.source && state.funds == SellFundsChecking(amount) =>
    switch (funds) {
      // A wallet that could not be read does not hold the sale up: the
      // payin says so later, as before this check.
      SellWalletUnreadable() => SellFlowNext(
        SellPayoutPick(state.open, amount, source),
      ),
      final SellWalletBalance balance when balance.canPay(amount.sats) =>
        SellFlowNext(SellPayoutPick(state.open, amount, source)),
      // The wallet can't pay it: it says what Max would sell, when it can.
      SellWalletBalance(:final maxSats) => SellFlowNext(
        SellAmount(
          state.open,
          state.amount,
          source,
          false,
          // No max to name when the reserve takes everything or the fee
          // rate is unknown: never "up to 0".
          SellFundsShort(maxSats == null || maxSats <= 0 ? null : maxSats),
        ),
      ),
    },
  SellSourcePicked(:final source) =>
    sellSourceAllowed(source) && source != state.source
        ? _sourceChanged(state, source)
        : SellFlowNext.stay(state),
  SellMaxPressed() => switch ((state.source, state.amount)) {
    (final PayinFromAppWallet source, AmountEditing(:final draft)) =>
      SellFlowNext(SellAmount(state.open, state.amount, source), [
        SellReadMax(source, draft),
      ]),
    (PayinFromAppWallet(), AmountNoMarket()) ||
    (PayinFromAppWallet(), AmountKycDetour()) ||
    (PayinFromAppWallet(), AmountFundingDetour()) ||
    (PayinFromAppWallet(), AmountDone()) ||
    (PayinFromAppWallet(), AmountSessionRejected()) ||
    (PayinFromExternal(), AmountEntryState()) ||
    (null, AmountEntryState()) => SellFlowNext.stay(state),
  },
  // A late answer never replaces what was typed, or the currency or wallet
  // picked, since Max was pressed.
  SellMaxRead(:final source, :final draft, :final sats)
      when source == state.source && _editing(state.amount) == draft =>
    switch (sats) {
      final sats? => _enterMax(state, sats),
      null => SellFlowNext(
        SellAmount(state.open, state.amount, state.source, true),
      ),
    },
  SellKycReturned() => switch (state.amount) {
    AmountKycDetour() => SellFlowNext(state, const [SellReloadForDetour()]),
    AmountNoMarket() ||
    AmountEditing() ||
    AmountFundingDetour() ||
    AmountDone() ||
    AmountSessionRejected() => SellFlowNext.stay(state),
  },
  SellDetourLoaded(:final read) => switch (state.amount) {
    AmountKycDetour() => switch (read) {
      ReadGot(value: final context) => _detourReturned(state, context),
      ReadSessionRejected() => _ended,
      // The detour page stays; returning again reads again.
      ReadMissing() ||
      ReadUnreachable() ||
      ReadMalformed() => SellFlowNext.stay(state),
    },
    AmountNoMarket() ||
    AmountEditing() ||
    AmountFundingDetour() ||
    AmountDone() ||
    AmountSessionRejected() => SellFlowNext.stay(state),
  },
  SellBackPressed() => _closed,
  SellContextLoaded() ||
  SellRetryPressed() ||
  SellPayoutPicked() ||
  SellRecipientPicked() ||
  SellRequirementsChanged() ||
  SellOrderChanged() ||
  SellConfirmPressed() ||
  SellPayinChanged() ||
  SellSpendChanged() ||
  SellDonePressed() ||
  SellVisibilityChanged() ||
  SellMaxRead() ||
  SellFundsRead() ||
  SellSessionChanged() => SellFlowNext.stay(state),
};

/// Another source: the amount typed stays, as the user meant it; whether
/// the new wallet can pay it is checked on Continue.
SellFlowNext _sourceChanged(SellAmount state, PayinSource source) =>
    SellFlowNext(SellAmount(state.open, state.amount, source));

/// The draft being edited, if [amount] is editing one.
AmountDraft? _editing(AmountEntryState amount) =>
    amount is AmountEditing ? amount.draft : null;

/// Back from the KYC detour with the account read again. An app wallet
/// that is no longer listed gives way to the initial source, so the amount
/// is never continued from a wallet the picker does not show.
SellFlowNext _detourReturned(SellAmount state, SellContext context) {
  final reopened = state.open.context.withAccount(context);
  final source = state.source;
  final kept = source is PayinFromAppWallet && reopened.walletOf(source) == null
      ? reopened.initialSource
      : source;
  return _amountNext(
    SellOpen(state.open.session, reopened),
    transitionAmountEntry(
      sellAmountPolicy,
      state.amount,
      AmountDetourReturned(context.amountContext),
    ),
    kept,
  );
}

/// Max read [sats]: the amount becomes that much bitcoin, in the unit the
/// user is typing in. In fiat it is converted at the shown rate and rounded
/// down, so it never asks for more than the wallet holds at that rate; with
/// no rate yet it falls back to bitcoin.
SellFlowNext _enterMax(SellAmount state, int sats) {
  var next = SellFlowNext(SellAmount(state.open, state.amount, state.source));
  final effects = <SellFlowEffect>[];
  void apply(AmountEntryEvent event) {
    final stepped = transitionSellFlow(next.state, SellAmountChanged(event));
    effects.addAll(stepped.effects);
    next = stepped;
  }

  final amount = state.amount;
  if (amount is AmountEditing && amount.draft.unit == AmountUnit.fiat) {
    final draft = amount.draft;
    final quote = amount.quote;
    if (quote is RateReady && quote.market == draft.market) {
      apply(
        AmountTyped(_fiatText(sats, quote.rate.fiatPerBitcoin, draft.market)),
      );
    } else {
      apply(const AmountUnitToggled());
      apply(AmountTyped(_bitcoinText(sats)));
    }
  } else {
    apply(AmountTyped(_bitcoinText(sats)));
  }
  return SellFlowNext(next.state, effects);
}

/// [sats] at [fiatPerBitcoin], rounded down to [market]'s decimals.
String _fiatText(int sats, double fiatPerBitcoin, Market market) {
  final decimals = market.currency.decimals;
  var scale = 1;
  for (var i = 0; i < decimals; i++) {
    scale *= 10;
  }
  final units = (sats * fiatPerBitcoin * scale / 100000000).floor();
  return (units / scale).toStringAsFixed(decimals);
}

/// [sats] as the BTC text the amount's draft holds.
String _bitcoinText(int sats) {
  final text = (sats / 100000000).toStringAsFixed(8);
  return text.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
}

/// The exchange refused [request]'s amount for [limit]: back to the amount
/// with the draft, the limit known to the step from now on.
SellFlowNext _amountRefused(
  SellOpen open,
  SellRequest request,
  ExchangeOrderLimit limit,
) {
  final learned = SellOpen(open.session, open.context.withExchangeLimit(limit));
  return _amountNext(
    learned,
    transitionAmountEntry(
      sellAmountPolicy,
      AmountDone(request.amount, learned.context.amountContext),
      AmountLimitRefused(limit),
    ),
    request.source,
  );
}

/// Back to the amount with the entered draft and the source kept.
SellFlowNext _editAmount(
  SellOpen open,
  EnteredAmount amount,
  PayinSource source,
) => _amountNext(
  open,
  transitionAmountEntry(
    sellAmountPolicy,
    AmountDone(amount, open.context.amountContext),
    const AmountEditRequested(),
  ),
  source,
);

SellFlowNext _payout(SellPayoutPick state, SellFlowEvent event) =>
    switch (event) {
      SellPayoutPicked(choice: SellPayoutChoice.balance) => _startOrder(
        state.open,
        SellRequest(state.amount, state.source, const SellToBalance()),
      ),
      SellPayoutPicked(choice: SellPayoutChoice.recipient) => SellFlowNext(
        SellRecipient(state.open, state.amount, state.source),
      ),
      SellBackPressed() => _editAmount(state.open, state.amount, state.source),
      SellContextLoaded() ||
      SellRetryPressed() ||
      SellAmountChanged() ||
      SellKycReturned() ||
      SellDetourLoaded() ||
      SellSourcePicked() ||
      SellRecipientPicked() ||
      SellRequirementsChanged() ||
      SellOrderChanged() ||
      SellConfirmPressed() ||
      SellPayinChanged() ||
      SellSpendChanged() ||
      SellDonePressed() ||
      SellVisibilityChanged() ||
      SellMaxPressed() ||
      SellMaxRead() ||
      SellFundsRead() ||
      SellSessionChanged() => SellFlowNext.stay(state),
    };

SellFlowNext _recipient(SellRecipient state, SellFlowEvent event) =>
    switch (event) {
      SellRecipientPicked(:final recipient) => switch (state.filter.choose(
        recipient,
      )) {
        final chosen? => _requirementsNext(
          state.open,
          state.amount,
          state.source,
          requirementsStart(sellRequirementsPolicy, chosen, PayoutPurpose.sell),
        ),
        null => SellFlowNext(
          SellRecipient(
            state.open,
            state.amount,
            state.source,
            refused: recipient,
          ),
        ),
      },
      SellBackPressed() => SellFlowNext(
        SellPayoutPick(state.open, state.amount, state.source),
      ),
      SellContextLoaded() ||
      SellRetryPressed() ||
      SellAmountChanged() ||
      SellKycReturned() ||
      SellDetourLoaded() ||
      SellSourcePicked() ||
      SellPayoutPicked() ||
      SellRequirementsChanged() ||
      SellOrderChanged() ||
      SellConfirmPressed() ||
      SellPayinChanged() ||
      SellSpendChanged() ||
      SellDonePressed() ||
      SellVisibilityChanged() ||
      SellMaxPressed() ||
      SellMaxRead() ||
      SellFundsRead() ||
      SellSessionChanged() => SellFlowNext.stay(state),
    };

SellFlowNext _requirementsNext(
  SellOpen open,
  EnteredAmount amount,
  PayinSource source,
  RequirementsNext next,
) => switch (next.state) {
  RequirementsReady(:final ready) => _startOrder(
    open,
    SellRequest(amount, source, SellToRecipient(ready)),
  ),
  RequirementsCancelled() => SellFlowNext(SellRecipient(open, amount, source)),
  RequirementsSessionEnded() => _ended,
  final RequirementsRunning running => SellFlowNext(
    SellRequirements(open, amount, source, running),
    [for (final effect in next.effects) SellRequirementsEffect(effect)],
  ),
};

SellFlowNext _requirements(SellRequirements state, SellFlowEvent event) {
  final RequirementsEvent stepEvent;
  switch (event) {
    case SellRequirementsChanged(:final event):
      stepEvent = event;
    case SellBackPressed():
      stepEvent = const RequirementsCancelPressed();
    case SellVisibilityChanged(:final visible):
      final visibility = requirementsVisibility(state.requirements, visible);
      if (visibility == null) return SellFlowNext.stay(state);
      stepEvent = visibility;
    case SellContextLoaded() ||
        SellRetryPressed() ||
        SellAmountChanged() ||
        SellKycReturned() ||
        SellDetourLoaded() ||
        SellSourcePicked() ||
        SellPayoutPicked() ||
        SellRecipientPicked() ||
        SellOrderChanged() ||
        SellConfirmPressed() ||
        SellPayinChanged() ||
        SellSpendChanged() ||
        SellDonePressed() ||
        SellMaxPressed() ||
        SellMaxRead() ||
        SellFundsRead() ||
        SellSessionChanged():
      return SellFlowNext.stay(state);
  }
  return _stepped(
    state,
    transitionRequirements(
      sellRequirementsPolicy,
      state.requirements,
      stepEvent,
    ),
    state.requirements,
    (next) => _requirementsNext(state.open, state.amount, state.source, next),
  );
}

/// The visibility event of the requirement being met, if it watches.
RequirementsEvent? requirementsVisibility(
  RequirementsRunning running,
  bool visible,
) => switch (running.current) {
  InteracStep() => null,
  VirtualIbanStep() => RequirementVirtualIbanEvent(
    VibanVisibilityChanged(visible: visible),
  ),
  VirtualPayeeStep() => RequirementVirtualPayeeEvent(
    PayeeVisibilityChanged(visible: visible),
  ),
};

/// Where Back from the order step returns: the payout pick (balance) or the
/// recipients (a recipient), the order released.
SellFlowNext _orderLeft(SellOpen open, SellRequest request) =>
    switch (request.payout) {
      SellToBalance() => SellFlowNext(
        SellPayoutPick(open, request.amount, request.source),
      ),
      SellToRecipient() => SellFlowNext(
        SellRecipient(open, request.amount, request.source),
      ),
    };

/// The order step of a new order: the spend options start beside it.
SellFlowNext _startOrder(SellOpen open, SellRequest request) {
  final spend = spendOptionsStart(request.source);
  final next = _order(
    open,
    request,
    spend.state,
    orderCreateStart<SellRequest, Order>(request),
  );
  return SellFlowNext(next.state, [
    ...next.effects,
    for (final effect in spend.effects) SellSpendEffect(effect),
  ]);
}

/// The order step in [order]; a quote points the spend options' previews at
/// its deposit and amount.
SellFlowNext _review(
  SellOpen open,
  SellRequest request,
  SellOrderState order,
  SpendOptionsState spend,
  List<SellFlowEffect> effects,
) {
  if (order case OrderQuoted(:final quoted)) {
    final synced = spendTargetFor(spend, quoted.order, request.source);
    return SellFlowNext(SellOrdering(open, request, order, synced.state), [
      ...effects,
      for (final effect in synced.effects) SellSpendEffect(effect),
    ]);
  }
  return SellFlowNext(SellOrdering(open, request, order, spend), effects);
}

SellFlowNext _order(
  SellOpen open,
  SellRequest request,
  SpendOptionsState spend,
  OrderStepNext<SellRequest, Order> next, [
  ({DateTime at, PayinSpendOptions? options})? commit,
]) {
  final effects = [for (final effect in next.effects) SellOrderEffect(effect)];
  return switch (next.state) {
    OrderCommitted(:final quoted) ||
    OrderPlaced(placed: final quoted) => switch (commit) {
      (:final at, :final options)? => _payin(
        open,
        request,
        quoted,
        spend,
        payinStart<PayinSpend>(
          sellPayinPolicy,
          order: quoted.order,
          source: request.source,
          now: at,
          options: options,
        ),
        effects,
      ),
      // Only Confirm commits (sellOrderPolicy locks), and it carries
      // its time; keep the review otherwise.
      null => _review(
        open,
        request,
        OrderQuoted<SellRequest, Order>(quoted, const QuoteLive()),
        spend,
        const [],
      ),
    },
    OrderLeft() => SellFlowNext(_orderLeft(open, request).state, effects),
    // Retry would send the same amount: back to it, with the limit shown.
    OrderAmountRefused(:final limit) => _amountRefused(open, request, limit),
    OrderSessionEnded() => SellFlowNext(const SellSessionEnded(), effects),
    OrderCreating() ||
    OrderWriteRefused() ||
    OrderCreateFailed() ||
    OrderVerifying() ||
    OrderUnverified() ||
    OrderQuoted() => _review(open, request, next.state, spend, effects),
  };
}

SellFlowNext _ordering(SellOrdering state, SellFlowEvent event) {
  final SellOrderEvent stepEvent;
  ({DateTime at, PayinSpendOptions? options})? commit;
  switch (event) {
    case SellOrderChanged(:final event):
      stepEvent = event;
    case SellSpendChanged(:final event):
      var spend = transitionSpendOptions(state.spend, event);
      if (state.order case OrderQuoted(:final quoted)) {
        final synced = spendTargetFor(
          spend.state,
          quoted.order,
          state.request.source,
        );
        spend = SpendOptionsNext(synced.state, [
          ...spend.effects,
          ...synced.effects,
        ]);
      }
      if (spend.state == state.spend && spend.effects.isEmpty) {
        return SellFlowNext.stay(state);
      }
      return SellFlowNext(
        SellOrdering(state.open, state.request, state.order, spend.state),
        [for (final effect in spend.effects) SellSpendEffect(effect)],
      );
    case SellRetryPressed():
      stepEvent = const OrderRetryPressed();
    // Confirm needs the spend options: never a default fee.
    case SellConfirmPressed(:final at):
      switch (spendOptionsChosen(state.spend)) {
        case SpendNotChosen():
          return SellFlowNext.stay(state);
        case SpendChosen(:final options):
          commit = (at: at, options: options);
      }
      stepEvent = const OrderCommitPressed();
    case SellBackPressed():
      stepEvent = const OrderBackPressed();
    case SellContextLoaded() ||
        SellAmountChanged() ||
        SellKycReturned() ||
        SellDetourLoaded() ||
        SellSourcePicked() ||
        SellPayoutPicked() ||
        SellRecipientPicked() ||
        SellRequirementsChanged() ||
        SellPayinChanged() ||
        SellDonePressed() ||
        SellVisibilityChanged() ||
        SellMaxPressed() ||
        SellMaxRead() ||
        SellFundsRead() ||
        SellSessionChanged():
      return SellFlowNext.stay(state);
  }
  return _stepped(
    state,
    transitionOrderStep(sellOrderPolicy, state.order, stepEvent),
    state.order,
    (next) => _order(state.open, state.request, state.spend, next, commit),
  );
}

/// The flow after the payin answered [next]; [before] are effects of the
/// step that handed over (the quote timers' stop).
SellFlowNext _payin(
  SellOpen open,
  SellRequest request,
  QuotedOrder<Order> quoted,
  SpendOptionsState spend,
  PayinNext<PayinSpend> next, [
  List<SellFlowEffect> before = const [],
]) {
  final effects = [
    ...before,
    for (final effect in next.effects) SellPayinEffect(effect),
  ];
  return switch (next.state) {
    PayinCompleted(:final order, :final txid) => SellFlowNext(
      SellDone(open, order, txid),
      effects,
    ),
    // The deadline passed with nothing sent: refresh the quote; Confirm
    // comes back only once it is live again.
    PayinQuoteLapsed(:final order) => SellFlowNext(
      SellOrdering(
        open,
        request,
        OrderQuoted<SellRequest, Order>(
          QuotedOrder(order.orderId, order),
          const QuoteRefreshing(0),
        ),
        spend,
      ),
      [...effects, SellOrderEffect(OrderRefresh<SellRequest>(order.orderId))],
    ),
    // Nothing was sent: back to the review, the quote refreshed first.
    PayinLeft() => SellFlowNext(
      SellOrdering(
        open,
        request,
        OrderQuoted<SellRequest, Order>(quoted, const QuoteRefreshing(0)),
        spend,
      ),
      [...effects, SellOrderEffect(OrderRefresh<SellRequest>(quoted.id))],
    ),
    PayinLeftPending() => SellFlowNext(const SellClosed(), effects),
    PayinSessionEnded() => SellFlowNext(const SellSessionEnded(), effects),
    PayinBuilding() ||
    PayinBroadcasting() ||
    PayinWriteRefused() ||
    PayinSendFailed() ||
    PayinRechecking() ||
    PayinRecheckFailed() ||
    PayinPayjoinNegotiating() ||
    PayinPayjoinPaused() ||
    PayinVerifying() ||
    PayinUnseen() ||
    PayinUnverified() ||
    PayinWatching() ||
    PayinExternal() ||
    PayinExternalLeaving() ||
    PayinRefusedByExchange() ||
    PayinOrderEnded() ||
    PayinDepositRefused() => SellFlowNext(
      SellPaying(open, request, quoted, next.state, spend),
      effects,
    ),
  };
}

SellFlowNext _paying(SellPaying state, SellFlowEvent event) {
  final SellPayinEvent stepEvent;
  switch (event) {
    case SellPayinChanged(:final event):
      stepEvent = event;
    case SellRetryPressed():
      stepEvent = const PayinRetryPressed();
    case SellBackPressed():
      // The payin's own ends (refused, order ended, deposit refused) are
      // terminal there: Back leaves the flow, never offers a new send.
      switch (state.payin) {
        case PayinRefusedByExchange() ||
            PayinOrderEnded() ||
            PayinDepositRefused():
          return _closed;
        case PayinBuilding() ||
            PayinBroadcasting() ||
            PayinWriteRefused() ||
            PayinSendFailed() ||
            PayinRechecking() ||
            PayinRecheckFailed() ||
            PayinPayjoinNegotiating() ||
            PayinPayjoinPaused() ||
            PayinVerifying() ||
            PayinUnseen() ||
            PayinUnverified() ||
            PayinWatching() ||
            PayinExternal() ||
            PayinExternalLeaving() ||
            PayinCompleted() ||
            PayinQuoteLapsed() ||
            PayinLeft() ||
            PayinLeftPending() ||
            PayinSessionEnded():
          stepEvent = const PayinBackPressed();
      }
    case SellDonePressed():
      switch (state.payin) {
        case PayinRefusedByExchange() ||
            PayinOrderEnded() ||
            PayinDepositRefused():
          return _closed;
        case PayinBuilding() ||
            PayinBroadcasting() ||
            PayinWriteRefused() ||
            PayinSendFailed() ||
            PayinRechecking() ||
            PayinRecheckFailed() ||
            PayinPayjoinNegotiating() ||
            PayinPayjoinPaused() ||
            PayinVerifying() ||
            PayinUnseen() ||
            PayinUnverified() ||
            PayinWatching() ||
            PayinExternal() ||
            PayinExternalLeaving() ||
            PayinCompleted() ||
            PayinQuoteLapsed() ||
            PayinLeft() ||
            PayinLeftPending() ||
            PayinSessionEnded():
          return SellFlowNext.stay(state);
      }
    case SellVisibilityChanged(:final visible):
      stepEvent = PayinWatchEvent(WatchVisibilityChanged(visible: visible));
    case SellContextLoaded() ||
        SellAmountChanged() ||
        SellKycReturned() ||
        SellDetourLoaded() ||
        SellSourcePicked() ||
        SellPayoutPicked() ||
        SellRecipientPicked() ||
        SellRequirementsChanged() ||
        SellOrderChanged() ||
        SellConfirmPressed() ||
        SellSpendChanged() ||
        SellMaxPressed() ||
        SellMaxRead() ||
        SellFundsRead() ||
        SellSessionChanged():
      return SellFlowNext.stay(state);
  }
  return _stepped(
    state,
    transitionPayin(sellPayinPolicy, state.payin, stepEvent),
    state.payin,
    (next) =>
        _payin(state.open, state.request, state.quoted, state.spend, next),
  );
}

SellFlowNext _terminal(SellFlowState state, SellFlowEvent event) =>
    switch (event) {
      SellDonePressed() || SellBackPressed() => _closed,
      SellContextLoaded() ||
      SellRetryPressed() ||
      SellAmountChanged() ||
      SellKycReturned() ||
      SellDetourLoaded() ||
      SellSourcePicked() ||
      SellPayoutPicked() ||
      SellRecipientPicked() ||
      SellRequirementsChanged() ||
      SellOrderChanged() ||
      SellConfirmPressed() ||
      SellPayinChanged() ||
      SellSpendChanged() ||
      SellVisibilityChanged() ||
      SellMaxPressed() ||
      SellMaxRead() ||
      SellFundsRead() ||
      SellSessionChanged() => SellFlowNext.stay(state),
    };

bool _sameLimits(
  Map<FiatCurrency, AmountLimits> a,
  Map<FiatCurrency, AmountLimits> b,
) => a.length == b.length && a.entries.every((e) => b[e.key] == e.value);
