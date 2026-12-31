import 'package:bull_exchange/src/exchange_l10n.dart';
import 'package:bull_exchange/src/sell/presentation/sell_flow.dart';
import 'package:bull_exchange/src/steps_l10n.dart';
import 'package:bull_exchange/src/amount_problem_l10n.dart';
import 'package:bull_exchange/src/exchange_amount_text.dart';
import 'package:bull_exchange/src/widgets/exchange_amount_field.dart';
import 'package:bull_ui/bull_ui.dart' show BullButton;
import 'package:exchange_pages/exchange_pages.dart'
    show
        ExchangeAmountCaption,
        ExchangeAmountPage,
        ExchangeOrderBalanceChoice,
        ExchangeOrderBalanceRole;
import 'package:exchange/exchange.dart';
import 'package:exchange/steps.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart' show BitcoinUnit, FormatAmount;

/// The amount step of the sell flow while it is editing, laid out as the buy
/// entry: the amount in fiat or in the user's bitcoin unit (Max from the
/// picked wallet), the market, and the wallet or outside rail the bitcoin
/// comes from. The step checks the amount on Continue.
class SellAmountView extends StatefulWidget {
  const SellAmountView({
    super.key,
    required this.open,
    required this.editing,
    required this.source,
    this.maxUnavailable = false,
    this.funds = const SellFundsNotChecked(),
    required this.unit,
    required this.onEvent,
  });

  final SellOpen open;
  final AmountEditing editing;
  final PayinSource? source;

  /// Max was pressed and the wallet's maximum could not be read.
  final bool maxUnavailable;

  /// The picked wallet's funds, checked on Continue.
  final SellFunds funds;

  final BitcoinUnit unit;
  final void Function(SellFlowEvent event) onEvent;

  @override
  State<SellAmountView> createState() => _SellAmountViewState();
}

class _SellAmountViewState extends State<SellAmountView> {
  late final TextEditingController _amount = TextEditingController(
    text: _fieldText,
  );
  final FocusNode _focus = FocusNode();

  String get _fieldText => ExchangeAmountText.toField(
    widget.editing.draft.text,
    widget.editing.draft.unit,
    widget.unit,
  );

  @override
  void initState() {
    super.initState();
    _amount.addListener(_typed);
  }

  @override
  void didUpdateWidget(SellAmountView oldWidget) {
    super.didUpdateWidget(oldWidget);
    final draft = widget.editing.draft;
    final shown = ExchangeAmountText.toDraft(
      _amount.text,
      draft.unit,
      widget.unit,
    );
    if (shown != draft.text) _amount.text = _fieldText;
  }

  void _typed() {
    final draft = widget.editing.draft;
    final text = ExchangeAmountText.toDraft(
      _amount.text,
      draft.unit,
      widget.unit,
    );
    if (text == draft.text) return;
    widget.onEvent(SellAmountChanged(AmountTyped(text)));
  }

  @override
  void dispose() {
    _amount.removeListener(_typed);
    _amount.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final editing = widget.editing;
    final problem = editing.problem;
    final fromAppWallet = widget.source is PayinFromAppWallet;
    return ExchangeAmountPage(
      title: context.loc.exchangeSellTitle,
      onBack: () => widget.onEvent(const SellBackPressed()),
      amount: ExchangeAmountField(
        editing: editing,
        unit: widget.unit,
        controller: _amount,
        focusNode: _focus,
        onFlip: () =>
            widget.onEvent(const SellAmountChanged(AmountUnitToggled())),
      ),
      // Max reads the picked app wallet when pressed; an outside wallet's
      // balance is unknown to the app.
      caption: ExchangeAmountCaption(
        maxLabel: context.loc.buyMax,
        onMax: fromAppWallet
            ? () => widget.onEvent(const SellMaxPressed())
            : null,
      ),
      rows: [_source(context), _currency(context, editing)],
      notices: [
        if (widget.maxUnavailable)
          ExchangeAmountProblem(context.loc.sellMaxUnavailable),
        if (widget.funds case SellFundsShort(:final availableSats))
          ExchangeAmountProblem(switch (availableSats) {
            final max? => context.loc.sellNotEnoughFunds(
              _bitcoinAmount(max, widget.unit),
            ),
            // Never "up to 0": no max can be named.
            null => context.loc.sellNotEnoughFundsForFee,
          }),
        if (problem != null)
          ExchangeAmountProblem(
            problem.toTranslated(context, editing.draft.market.currency.code),
          ),
        if (editing.quote case RateFailed(:final problem))
          ExchangeAmountProblem(problem.toTranslated(context)),
      ],
      actionLabel: context.loc.exchangeReviewButton,
      actionLoading: widget.funds is SellFundsChecking,
      onAction: widget.source == null
          ? null
          : () => widget.onEvent(
              const SellAmountChanged(AmountContinuePressed()),
            ),
      secondaryActions: [
        if (editing.quote is RateFailed)
          BullButton.secondary(
            label: context.loc.retry,
            uppercase: true,
            onPressed: () => widget.onEvent(
              const SellAmountChanged(AmountRateRetryPressed()),
            ),
          ),
      ],
    );
  }

  /// Get paid in (prototype `ex-sell-to`): the balance the sale credits.
  Widget _currency(BuildContext context, AmountEditing editing) {
    final markets = amountMarkets(sellAmountPolicy, editing.context);
    return ExchangeOrderBalanceChoice<String>(
      role: ExchangeOrderBalanceRole.receiveIn,
      value: editing.draft.market.currency.code,
      choices: [
        for (final market in markets)
          (
            value: market.currency.code,
            label: exchangeBalanceLabel(
              context,
              market.currency.code,
              editing.context.balanceOf(market.currency),
            ),
            subtitle: null,
            leading: null,
            dividerBefore: false,
          ),
      ],
      onChanged: (code) {
        if (ExchangeCatalog.parse(code) case KnownCurrency(:final market)) {
          widget.onEvent(SellAmountChanged(AmountMarketChosen(market)));
        }
      },
    );
  }

  /// From (prototype `ex-sell-from`): one of the user's wallets, or another
  /// wallet that pays the order's address.
  Widget _source(BuildContext context) {
    final wallets = widget.open.context.wallets;
    final sources = <String, PayinSource>{
      for (final wallet in wallets) _keyOf(wallet.source): wallet.source,
      for (final rail in BitcoinRails.all)
        if (rail.canBeExternalPayin)
          _keyOf(PayinFromExternal(rail.network)): PayinFromExternal(
            rail.network,
          ),
    };
    final selected = switch (widget.source) {
      final source? => _keyOf(source),
      null => null,
    };
    final externals = [
      for (final MapEntry(:key, value: source) in sources.entries)
        if (source case PayinFromExternal(:final rail)) (key: key, rail: rail),
    ];
    return ExchangeOrderBalanceChoice<String>(
      role: ExchangeOrderBalanceRole.from,
      // The first row: no hairline above (prototype `.list`).
      topDivider: false,
      value: sources.containsKey(selected) ? selected : null,
      hint: context.loc.sellWhichWalletQuestion,
      choices: [
        for (final wallet in wallets)
          (
            value: _keyOf(wallet.source),
            label: _walletName(context, wallet),
            subtitle: null,
            leading: ExchangeRailMarker(wallet.rail),
            dividerBefore: false,
          ),
        for (final (index, (:key, :rail)) in externals.indexed)
          (
            value: key,
            label: context.loc.sellFromExternalWallet(_railName(context, rail)),
            subtitle: null,
            leading: ExchangeRailMarker(rail),
            // Another wallet pays the order's address.
            dividerBefore: index == 0 && wallets.isNotEmpty,
          ),
      ],
      onChanged: (key) {
        if (sources[key] case final source?) {
          widget.onEvent(SellSourcePicked(source));
        }
      },
    );
  }
}

/// [sats] in the user's bitcoin [unit], with the unit: `12,000 sats`.
String _bitcoinAmount(int sats, BitcoinUnit unit) => switch (unit) {
  BitcoinUnit.sats => FormatAmount.sats(sats),
  BitcoinUnit.btc => FormatAmount.btc(sats / 100000000),
};

String _keyOf(PayinSource source) => switch (source) {
  PayinFromAppWallet(:final walletId, :final rail) =>
    'app:$walletId:${rail.name}',
  PayinFromExternal(:final rail) => 'external:${rail.name}',
};

String _walletName(BuildContext context, SellWallet wallet) {
  if (wallet.isDefault) {
    return wallet.rail == BtcNetwork.liquid
        ? context.loc.globalDefaultLiquidWalletLabel
        : context.loc.globalDefaultBitcoinWalletLabel;
  }
  return wallet.label ?? _railName(context, wallet.rail);
}

String _railName(BuildContext context, BtcNetwork network) => switch (network) {
  BtcNetwork.bitcoin => context.loc.sellBitcoinOnChain,
  BtcNetwork.liquid => context.loc.sellLiquidNetwork,
  BtcNetwork.lightning => context.loc.sellLightningNetwork,
};
