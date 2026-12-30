import 'package:bull_exchange/src/buy/presentation/buy_flow.dart'
    show BuyPayoutWallet;
import 'package:exchange/exchange.dart';
import 'package:exchange/steps.dart';
import 'package:meta/meta.dart';

/// The recurring buy (composition §5, DCA): session → account and app wallets → amount and frequency (funding detour back to the same draft) → payout (an app wallet, a Lightning address or an external Bitcoin address) → review → create (a server confirm through the write gate) → done.
@immutable
sealed class DcaFlowState {
  const DcaFlowState();

  List<Object?> get _props;

  @override
  bool operator ==(Object other) =>
      other is DcaFlowState &&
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

/// What the flow loads before the amount: the account and the app wallets the runs can pay out to.
@immutable
final class DcaContext {
  final UserSummary summary;
  final List<BuyPayoutWallet> wallets;

  const DcaContext({required this.summary, required this.wallets});

  AmountContext get amountContext => AmountContext(
    kycGroups: summary.kycGroups,
    balances: {
      for (final balance in summary.balances)
        if (ExchangeCatalog.parse(balance.currencyCode) case KnownCurrency(
          :final market,
        ))
          market.currency: balance.amount,
    },
  );

  Market? get preferredMarket => switch (summary.currency) {
    final code? => switch (ExchangeCatalog.parse(code)) {
      KnownCurrency(:final market) => market,
      UnknownCurrency() => null,
    },
    null => null,
  };

  /// The Lightning address saved for AutoBuy, offered as the default one.
  String? get defaultLightningAddress => summary.autoBuy.addresses.lightning;

  DcaContext withAccount(DcaContext loaded) =>
      DcaContext(summary: loaded.summary, wallets: wallets);

  @override
  bool operator ==(Object other) =>
      other is DcaContext &&
      other.summary == summary &&
      _listEquals(other.wallets, wallets);

  @override
  int get hashCode => Object.hash(summary, Object.hashAll(wallets));
}

@immutable
final class DcaOpen {
  final ExchangeSession session;
  final DcaContext context;

  const DcaOpen(this.session, this.context);

  @override
  bool operator ==(Object other) =>
      other is DcaOpen && other.session == session && other.context == context;

  @override
  int get hashCode => Object.hash(session, context);
}

/// Where every run pays out.
@immutable
final class DcaPayout {
  final BtcNetwork network;
  final String address;

  /// The app wallet [address] belongs to; null for an address the user entered.
  final BuyPayoutWallet? wallet;

  const DcaPayout(this.network, this.address, {this.wallet});

  @override
  bool operator ==(Object other) =>
      other is DcaPayout &&
      other.network == network &&
      other.address == address &&
      other.wallet == wallet;

  @override
  int get hashCode => Object.hash(network, address, wallet);
}

/// The recurring buy the flow creates.
@immutable
final class DcaPlan {
  final EnteredAmount amount;
  final DcaBuyFrequency frequency;
  final DcaPayout payout;

  const DcaPlan(this.amount, this.frequency, this.payout);

  double get fiat => amount.fiat;
  FiatCurrency get currency => amount.market.currency;

  @override
  bool operator ==(Object other) =>
      other is DcaPlan &&
      other.amount == amount &&
      other.frequency == frequency &&
      other.payout == payout;

  @override
  int get hashCode => Object.hash(amount, frequency, payout);
}

/// DCA amounts are fiat only, in a funded balance, at the KYC level the
/// market asks of a buy.
const dcaAmountPolicy = AmountPolicy(
  currencySource: CurrencyFromFundedBalances(),
  allowBitcoinUnit: false,
  checkBalance: true,
  onShortfall: BalanceShortfall.offerFunding,
  checkKyc: true,
  withDescription: false,
);

const dcaConfirmPolicy = ServerConfirmPolicy(
  writeKind: FinancialWriteKind.dcaCreate,
);

/// The re-read after a create whose outcome is unknown: the account's DCA
/// is active and pays out to [plan]'s address.
ConfirmCheck<DcaPlan> dcaConfirmCheck(
  DcaPlan plan,
  ExchangeRead<UserSummary> read,
) => switch (read) {
  ReadGot(value: UserSummary(:final dca))
      when dca.isActive && dca.address == plan.payout.address =>
    ConfirmSeenApplied(plan),
  ReadGot() => const ConfirmSeenNotApplied(),
  ReadSessionRejected() => const ConfirmCheckSessionRejected(),
  ReadMissing() ||
  ReadUnreachable() ||
  ReadMalformed() => ConfirmCheckFailed(ReadProblem.of(read)!),
};

typedef DcaConfirmState = ServerConfirmState<DcaPlan, DcaPlan>;
typedef DcaConfirmEvent = ServerConfirmEvent<DcaPlan, DcaPlan>;

final class DcaLoading extends DcaFlowState {
  final ExchangeSession session;

  /// [ContextLoading] or [ContextFailed].
  final ContextLoadState<DcaContext> load;

  const DcaLoading(this.session, this.load);

  @override
  List<Object?> get _props => [session, load];
}

/// The amount and the frequency.
final class DcaSetup extends DcaFlowState {
  /// How often a new recurring buy runs until the user picks otherwise.
  static const defaultFrequency = DcaBuyFrequency.daily;

  final DcaOpen open;

  /// Never [AmountDone] or [AmountSessionRejected].
  final AmountEntryState amount;
  final DcaBuyFrequency frequency;

  const DcaSetup(this.open, this.amount, this.frequency);

  @override
  List<Object?> get _props => [open, amount, frequency];
}

/// Where the runs pay out.
final class DcaPayoutPick extends DcaFlowState {
  final DcaOpen open;
  final EnteredAmount amount;
  final DcaBuyFrequency frequency;

  /// The app wallet whose receive address is being read.
  final BuyPayoutWallet? resolving;

  /// The last app wallet picked gave no receive address.
  final bool addressUnavailable;

  const DcaPayoutPick(
    this.open,
    this.amount,
    this.frequency, {
    this.resolving,
    this.addressUnavailable = false,
  });

  @override
  List<Object?> get _props => [
    open,
    amount,
    frequency,
    resolving,
    addressUnavailable,
  ];
}

final class DcaReview extends DcaFlowState {
  final DcaOpen open;
  final DcaPlan plan;

  const DcaReview(this.open, this.plan);

  @override
  List<Object?> get _props => [open, plan];
}

final class DcaConfirming extends DcaFlowState {
  final DcaOpen open;
  final DcaPlan plan;

  /// Never [ConfirmConfirmed], [ConfirmSessionEnded] or [ConfirmLeft].
  final DcaConfirmState confirm;

  const DcaConfirming(this.open, this.plan, this.confirm);

  @override
  List<Object?> get _props => [open, plan, confirm];
}

/// The recurring buy is active.
final class DcaDone extends DcaFlowState {
  final DcaOpen open;
  final DcaPlan plan;

  const DcaDone(this.open, this.plan);

  @override
  List<Object?> get _props => [open, plan];
}

final class DcaSessionEnded extends DcaFlowState {
  const DcaSessionEnded();

  @override
  List<Object?> get _props => const [];
}

final class DcaClosed extends DcaFlowState {
  const DcaClosed();

  @override
  List<Object?> get _props => const [];
}

@immutable
sealed class DcaFlowEvent {
  const DcaFlowEvent();
}

final class DcaContextLoaded extends DcaFlowEvent {
  final int attempt;
  final ExchangeRead<DcaContext> read;

  const DcaContextLoaded(this.attempt, this.read);
}

final class DcaRetryPressed extends DcaFlowEvent {
  const DcaRetryPressed();
}

final class DcaAmountChanged extends DcaFlowEvent {
  final AmountEntryEvent event;

  const DcaAmountChanged(this.event);
}

final class DcaFrequencyPicked extends DcaFlowEvent {
  final DcaBuyFrequency frequency;

  const DcaFrequencyPicked(this.frequency);
}

final class DcaContinuePressed extends DcaFlowEvent {
  const DcaContinuePressed();
}

/// Back from funding the account.
final class DcaFundingReturned extends DcaFlowEvent {
  const DcaFundingReturned();
}

/// Back from the KYC web view.
final class DcaKycReturned extends DcaFlowEvent {
  const DcaKycReturned();
}

final class DcaDetourLoaded extends DcaFlowEvent {
  final ExchangeRead<DcaContext> read;

  const DcaDetourLoaded(this.read);
}

final class DcaPayoutChosen extends DcaFlowEvent {
  final DcaPayout payout;

  const DcaPayoutChosen(this.payout);
}

/// Next with an app wallet chosen: its receive address is read first.
final class DcaWalletChosen extends DcaFlowEvent {
  final BuyPayoutWallet wallet;

  const DcaWalletChosen(this.wallet);
}

/// The receive address of [wallet]; null when it gave none.
final class DcaWalletAddressRead extends DcaFlowEvent {
  final BuyPayoutWallet wallet;
  final String? address;

  const DcaWalletAddressRead(this.wallet, this.address);
}

final class DcaConfirmPressed extends DcaFlowEvent {
  const DcaConfirmPressed();
}

final class DcaConfirmChanged extends DcaFlowEvent {
  final DcaConfirmEvent event;

  const DcaConfirmChanged(this.event);
}

final class DcaBackPressed extends DcaFlowEvent {
  const DcaBackPressed();
}

final class DcaDonePressed extends DcaFlowEvent {
  const DcaDonePressed();
}

final class DcaSessionChanged extends DcaFlowEvent {
  final ExchangeSession? session;

  const DcaSessionChanged(this.session);
}

@immutable
sealed class DcaFlowEffect {
  const DcaFlowEffect();
}

final class DcaLoadContext extends DcaFlowEffect {
  final int attempt;

  const DcaLoadContext(this.attempt);

  @override
  bool operator ==(Object other) =>
      other is DcaLoadContext && other.attempt == attempt;

  @override
  int get hashCode => Object.hash(DcaLoadContext, attempt);
}

final class DcaReloadForDetour extends DcaFlowEffect {
  const DcaReloadForDetour();

  @override
  bool operator ==(Object other) => other is DcaReloadForDetour;

  @override
  int get hashCode => (DcaReloadForDetour).hashCode;
}

final class DcaFetchRate extends DcaFlowEffect {
  final Market market;

  const DcaFetchRate(this.market);

  @override
  bool operator ==(Object other) =>
      other is DcaFetchRate && other.market == market;

  @override
  int get hashCode => Object.hash(DcaFetchRate, market);
}

final class DcaReadWalletAddress extends DcaFlowEffect {
  final BuyPayoutWallet wallet;

  const DcaReadWalletAddress(this.wallet);

  @override
  bool operator ==(Object other) =>
      other is DcaReadWalletAddress && other.wallet == wallet;

  @override
  int get hashCode => Object.hash(DcaReadWalletAddress, wallet);
}

final class DcaConfirmEffect extends DcaFlowEffect {
  final ServerConfirmEffect<DcaPlan> effect;

  const DcaConfirmEffect(this.effect);

  @override
  bool operator ==(Object other) =>
      other is DcaConfirmEffect && other.effect == effect;

  @override
  int get hashCode => Object.hash(DcaConfirmEffect, effect);
}

/// The recurring buy is active: turn the account's DCA preference on
/// (best-effort, as before).
final class DcaActivated extends DcaFlowEffect {
  const DcaActivated();

  @override
  bool operator ==(Object other) => other is DcaActivated;

  @override
  int get hashCode => (DcaActivated).hashCode;
}

typedef DcaFlowNext = StepNext<DcaFlowState, DcaFlowEffect>;

const _ended = DcaFlowNext(DcaSessionEnded());
const _closed = DcaFlowNext(DcaClosed());

DcaFlowNext dcaFlowStart(ExchangeSession? session) => switch (session) {
  final session? => DcaFlowNext(DcaLoading(session, const ContextLoading(1)), [
    const DcaLoadContext(1),
  ]),
  null => _ended,
};

DcaFlowNext transitionDcaFlow(DcaFlowState state, DcaFlowEvent event) {
  if (event case DcaSessionChanged(:final session)) {
    final current = switch (state) {
      DcaLoading(:final session) => session,
      DcaSetup(:final open) ||
      DcaPayoutPick(:final open) ||
      DcaReview(:final open) ||
      DcaConfirming(:final open) ||
      DcaDone(:final open) => open.session,
      DcaSessionEnded() || DcaClosed() => null,
    };
    return current != null && current != session
        ? _ended
        : DcaFlowNext.stay(state);
  }
  return switch (state) {
    DcaLoading() => _loading(state, event),
    DcaSetup() => _setup(state, event),
    DcaPayoutPick() => _payout(state, event),
    DcaReview() => _review(state, event),
    DcaConfirming() => _confirming(state, event),
    DcaDone() || DcaSessionEnded() => switch (event) {
      DcaBackPressed() || DcaDonePressed() => _closed,
      DcaContextLoaded() ||
      DcaRetryPressed() ||
      DcaAmountChanged() ||
      DcaFrequencyPicked() ||
      DcaContinuePressed() ||
      DcaFundingReturned() ||
      DcaKycReturned() ||
      DcaDetourLoaded() ||
      DcaPayoutChosen() ||
      DcaWalletChosen() ||
      DcaWalletAddressRead() ||
      DcaConfirmPressed() ||
      DcaConfirmChanged() ||
      DcaSessionChanged() => DcaFlowNext.stay(state),
    },
    DcaClosed() => DcaFlowNext.stay(state),
  };
}

DcaFlowNext _loading(DcaLoading state, DcaFlowEvent event) {
  final ContextLoadEvent<DcaContext> loadEvent;
  switch (event) {
    case DcaContextLoaded(:final attempt, :final read):
      loadEvent = ContextLoaded(attempt, read);
    case DcaRetryPressed():
      loadEvent = const ContextRetryPressed();
    case DcaBackPressed() || DcaDonePressed():
      return _closed;
    case DcaAmountChanged() ||
        DcaFrequencyPicked() ||
        DcaContinuePressed() ||
        DcaFundingReturned() ||
        DcaKycReturned() ||
        DcaDetourLoaded() ||
        DcaPayoutChosen() ||
        DcaWalletChosen() ||
        DcaWalletAddressRead() ||
        DcaConfirmPressed() ||
        DcaConfirmChanged() ||
        DcaSessionChanged():
      return DcaFlowNext.stay(state);
  }
  final next = transitionContextLoad(state.load, loadEvent);
  if (identical(next.state, state.load)) return DcaFlowNext.stay(state);
  return switch (next.state) {
    ContextReady(:final context) => _setupOf(
      DcaOpen(state.session, context),
      amountEntryStart(
        dcaAmountPolicy,
        context.amountContext,
        preferred: context.preferredMarket,
      ),
      DcaSetup.defaultFrequency,
    ),
    ContextSessionRejected() => _ended,
    ContextLoading() || ContextFailed() => DcaFlowNext(
      DcaLoading(state.session, next.state),
      [
        for (final effect in next.effects)
          switch (effect) {
            ContextFetch(:final attempt) => DcaLoadContext(attempt),
          },
      ],
    ),
  };
}

/// The setup after its amount answered [amount]; an amount that is done
/// goes on to the payout with [frequency].
DcaFlowNext _setupOf(
  DcaOpen open,
  AmountEntryNext amount,
  DcaBuyFrequency frequency,
) {
  final effects = <DcaFlowEffect>[
    for (final effect in amount.effects)
      ...switch (effect) {
        AmountFetchRate(:final market) => [DcaFetchRate(market)],
        // The shell opens KYC and funding on the detour states; their
        // return is DcaKycReturned / DcaFundingReturned.
        AmountOpenKyc() || AmountOpenFunding() => const <DcaFlowEffect>[],
      },
  ];
  return switch (amount.state) {
    AmountSessionRejected() => _ended,
    AmountDone(amount: final entered) => DcaFlowNext(
      DcaPayoutPick(open, entered, frequency),
      effects,
    ),
    AmountNoMarket() ||
    AmountEditing() ||
    AmountKycDetour() ||
    AmountFundingDetour() => DcaFlowNext(
      DcaSetup(open, amount.state, frequency),
      effects,
    ),
  };
}

AmountEditing _editing(DcaOpen open, EnteredAmount entered) => AmountEditing(
  draft: entered.draft,
  quote: RateReady(entered.rate),
  context: open.context.amountContext,
);

DcaFlowNext _stepped(
  DcaSetup state,
  AmountEntryNext next,
  DcaBuyFrequency frequency,
) => identical(next.state, state.amount) && next.effects.isEmpty
    ? DcaFlowNext.stay(state)
    : _setupOf(state.open, next, frequency);

DcaFlowNext _setup(DcaSetup state, DcaFlowEvent event) => switch (event) {
  DcaAmountChanged(event: AmountContinuePressed()) ||
  DcaContinuePressed() => _stepped(
    state,
    transitionAmountEntry(
      dcaAmountPolicy,
      state.amount,
      const AmountContinuePressed(),
    ),
    state.frequency,
  ),
  DcaAmountChanged(:final event) => _stepped(
    state,
    transitionAmountEntry(dcaAmountPolicy, state.amount, event),
    state.frequency,
  ),
  DcaFrequencyPicked(:final frequency) =>
    frequency == state.frequency
        ? DcaFlowNext.stay(state)
        : DcaFlowNext(DcaSetup(state.open, state.amount, frequency)),
  DcaFundingReturned() => switch (state.amount) {
    AmountFundingDetour() || AmountNoMarket() => DcaFlowNext(
      DcaSetup(state.open, state.amount, state.frequency),
      const [DcaReloadForDetour()],
    ),
    AmountKycDetour() ||
    AmountEditing() ||
    AmountDone() ||
    AmountSessionRejected() => DcaFlowNext.stay(state),
  },
  DcaKycReturned() => switch (state.amount) {
    AmountKycDetour() => DcaFlowNext(
      DcaSetup(state.open, state.amount, state.frequency),
      const [DcaReloadForDetour()],
    ),
    AmountFundingDetour() ||
    AmountNoMarket() ||
    AmountEditing() ||
    AmountDone() ||
    AmountSessionRejected() => DcaFlowNext.stay(state),
  },
  DcaDetourLoaded(:final read) => switch (state.amount) {
    AmountFundingDetour() ||
    AmountNoMarket() ||
    AmountKycDetour() => switch (read) {
      ReadGot(value: final loaded) => _detourReturned(
        state,
        DcaOpen(state.open.session, state.open.context.withAccount(loaded)),
      ),
      ReadSessionRejected() => _ended,
      ReadMissing() ||
      ReadUnreachable() ||
      ReadMalformed() => DcaFlowNext.stay(state),
    },
    AmountEditing() ||
    AmountDone() ||
    AmountSessionRejected() => DcaFlowNext.stay(state),
  },
  DcaBackPressed() => switch (state.amount) {
    AmountFundingDetour() ||
    AmountKycDetour() => _detourReturned(state, state.open),
    AmountNoMarket() ||
    AmountEditing() ||
    AmountDone() ||
    AmountSessionRejected() => _closed,
  },
  DcaContextLoaded() ||
  DcaRetryPressed() ||
  DcaPayoutChosen() ||
  DcaWalletChosen() ||
  DcaWalletAddressRead() ||
  DcaConfirmPressed() ||
  DcaConfirmChanged() ||
  DcaDonePressed() ||
  DcaSessionChanged() => DcaFlowNext.stay(state),
};

DcaFlowNext _detourReturned(DcaSetup state, DcaOpen open) => _setupOf(
  open,
  transitionAmountEntry(
    dcaAmountPolicy,
    state.amount,
    AmountDetourReturned(open.context.amountContext),
  ),
  state.frequency,
);

/// Back to the setup with the draft and the frequency kept.
DcaSetup dcaSetupUnder(DcaOpen open, EnteredAmount amount, DcaBuyFrequency f) =>
    DcaSetup(open, _editing(open, amount), f);

DcaFlowNext _payout(DcaPayoutPick state, DcaFlowEvent event) => switch (event) {
  DcaPayoutChosen(:final payout) when state.resolving == null => _reviewOf(
    state,
    payout,
  ),
  DcaWalletChosen(:final wallet)
      when state.resolving == null &&
          state.open.context.wallets.contains(wallet) =>
    DcaFlowNext(
      DcaPayoutPick(
        state.open,
        state.amount,
        state.frequency,
        resolving: wallet,
      ),
      [DcaReadWalletAddress(wallet)],
    ),
  DcaWalletAddressRead(:final wallet, :final address)
      when wallet == state.resolving =>
    address == null
        ? DcaFlowNext(
            DcaPayoutPick(
              state.open,
              state.amount,
              state.frequency,
              addressUnavailable: true,
            ),
          )
        : _reviewOf(state, DcaPayout(wallet.rail, address, wallet: wallet)),
  DcaBackPressed() => DcaFlowNext(
    dcaSetupUnder(state.open, state.amount, state.frequency),
  ),
  DcaPayoutChosen() ||
  DcaWalletChosen() ||
  DcaWalletAddressRead() ||
  DcaContextLoaded() ||
  DcaRetryPressed() ||
  DcaAmountChanged() ||
  DcaFrequencyPicked() ||
  DcaContinuePressed() ||
  DcaFundingReturned() ||
  DcaKycReturned() ||
  DcaDetourLoaded() ||
  DcaConfirmPressed() ||
  DcaConfirmChanged() ||
  DcaDonePressed() ||
  DcaSessionChanged() => DcaFlowNext.stay(state),
};

DcaFlowNext _reviewOf(DcaPayoutPick state, DcaPayout payout) => DcaFlowNext(
  DcaReview(state.open, DcaPlan(state.amount, state.frequency, payout)),
);

DcaFlowNext _review(DcaReview state, DcaFlowEvent event) => switch (event) {
  DcaConfirmPressed() => _confirmNext(
    state.open,
    state.plan,
    serverConfirmStart<DcaPlan, DcaPlan>(state.plan),
  ),
  DcaBackPressed() => DcaFlowNext(
    DcaPayoutPick(state.open, state.plan.amount, state.plan.frequency),
  ),
  DcaContextLoaded() ||
  DcaRetryPressed() ||
  DcaAmountChanged() ||
  DcaFrequencyPicked() ||
  DcaContinuePressed() ||
  DcaFundingReturned() ||
  DcaKycReturned() ||
  DcaDetourLoaded() ||
  DcaPayoutChosen() ||
  DcaWalletChosen() ||
  DcaWalletAddressRead() ||
  DcaConfirmChanged() ||
  DcaDonePressed() ||
  DcaSessionChanged() => DcaFlowNext.stay(state),
};

DcaFlowNext _confirmNext(
  DcaOpen open,
  DcaPlan plan,
  ServerConfirmNext<DcaPlan, DcaPlan> next,
) => switch (next.state) {
  ConfirmConfirmed(:final confirmed) => DcaFlowNext(
    DcaDone(open, confirmed),
    const [DcaActivated()],
  ),
  ConfirmSessionEnded() => _ended,
  // Back from a refused or failed create: nothing took effect.
  ConfirmLeft() => DcaFlowNext(DcaReview(open, plan)),
  ConfirmConfirming() ||
  ConfirmWriteRefused() ||
  ConfirmFailed() ||
  ConfirmVerifying() ||
  ConfirmUnverified() => DcaFlowNext(DcaConfirming(open, plan, next.state), [
    for (final effect in next.effects) DcaConfirmEffect(effect),
  ]),
};

DcaFlowNext _confirming(DcaConfirming state, DcaFlowEvent event) {
  final DcaConfirmEvent stepEvent;
  switch (event) {
    case DcaConfirmChanged(:final event):
      stepEvent = event;
    case DcaConfirmPressed():
      stepEvent = const ConfirmCommitPressed();
    case DcaRetryPressed():
      stepEvent = const ConfirmRetryPressed();
    case DcaBackPressed():
      // A create that may have gone through: leave, never back to Confirm.
      if (state.confirm is ConfirmUnverified) return _closed;
      stepEvent = const ConfirmBackPressed();
    case DcaContextLoaded() ||
        DcaAmountChanged() ||
        DcaFrequencyPicked() ||
        DcaContinuePressed() ||
        DcaFundingReturned() ||
        DcaKycReturned() ||
        DcaDetourLoaded() ||
        DcaPayoutChosen() ||
        DcaWalletChosen() ||
        DcaWalletAddressRead() ||
        DcaDonePressed() ||
        DcaSessionChanged():
      return DcaFlowNext.stay(state);
  }
  final next = transitionServerConfirm(state.confirm, stepEvent);
  if (identical(next.state, state.confirm) && next.effects.isEmpty) {
    return DcaFlowNext.stay(state);
  }
  return _confirmNext(state.open, state.plan, next);
}
