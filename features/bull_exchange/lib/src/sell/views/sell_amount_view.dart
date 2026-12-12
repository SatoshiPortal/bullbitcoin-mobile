import 'package:bull_exchange/src/exchange_l10n.dart';
import 'package:bull_exchange/src/sell/presentation/sell_flow.dart';
import 'package:bull_exchange/src/steps_l10n.dart';
import 'package:bull_exchange/src/amount_problem_l10n.dart';
import 'package:bull_exchange/src/exchange_amount_text.dart';
import 'package:bull_exchange/src/widgets/exchange_amount_card.dart';
import 'package:bull_ui/bull_ui.dart'
    show
        BullButton,
        BullDropdown,
        BullKeyboardActions,
        BullPickerItem,
        BullScrollableColumn,
        BullTypographyX,
        Gap;
import 'package:exchange/exchange.dart';
import 'package:exchange/steps.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart' show BitcoinUnit;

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
    required this.unit,
    required this.onEvent,
  });

  final SellOpen open;
  final AmountEditing editing;
  final PayinSource? source;

  /// Max was pressed and the wallet's maximum could not be read.
  final bool maxUnavailable;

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
    return Scaffold(
      appBar: AppBar(
        title: Text(context.loc.sellTitle),
        leading: BackButton(
          onPressed: () => widget.onEvent(const SellBackPressed()),
        ),
      ),
      body: SafeArea(
        child: BullKeyboardActions(
          doneText: context.loc.doneButton,
          disableScroll: true,
          child: BullScrollableColumn(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Gap(24),
              _amountCard(context, editing),
              const Gap(16),
              _currency(context, editing),
              const Gap(16),
              _source(context),
              if (widget.maxUnavailable) ...[
                const Gap(16),
                Text(
                  context.loc.sellMaxUnavailable,
                  style: _errorStyle(context),
                ),
              ],
              const Spacer(),
              if (problem != null) ...[
                Center(
                  child: Text(
                    problem.toTranslated(
                      context,
                      editing.draft.market.currency.code,
                    ),
                    style: _errorStyle(context),
                    textAlign: TextAlign.center,
                  ),
                ),
                const Gap(16),
              ],
              if (editing.quote case RateFailed(:final problem)) ...[
                Center(
                  child: Text(
                    problem.toTranslated(context),
                    style: _errorStyle(context),
                    textAlign: TextAlign.center,
                  ),
                ),
                const Gap(8),
                BullButton.secondary(
                  label: context.loc.retry,
                  onPressed: () => widget.onEvent(
                    const SellAmountChanged(AmountRateRetryPressed()),
                  ),
                ),
                const Gap(16),
              ],
              BullButton.primary(
                label: context.loc.continueButton,
                onPressed: widget.source == null
                    ? null
                    : () => widget.onEvent(
                        const SellAmountChanged(AmountContinuePressed()),
                      ),
              ),
              const Gap(16),
            ],
          ),
        ),
      ),
    );
  }

  TextStyle _errorStyle(BuildContext context) =>
      context.bullType.body.copyWith(color: context.appColors.error);

  Widget _amountCard(BuildContext context, AmountEditing editing) {
    final currency = editing.draft.market.currency;
    final inFiat = editing.draft.unit == AmountUnit.fiat;
    final alternate = inFiat ? widget.unit.code : currency.code;
    final fromAppWallet = widget.source is PayinFromAppWallet;
    return ExchangeAmountCard(
      title: context.loc.buyEnterAmount,
      controller: _amount,
      focusNode: _focus,
      code: inFiat ? currency.code : widget.unit.code,
      decimals: inFiat ? currency.decimals : widget.unit.decimals,
      alternateCode: alternate,
      switchLabel: context.loc.exchangeAmountSwitchUnit(alternate),
      onSwitch: () =>
          widget.onEvent(const SellAmountChanged(AmountUnitToggled())),
      maxLabel: context.loc.buyMax,
      // Max reads the picked app wallet when pressed; an outside wallet's
      // balance is unknown to the app.
      onMax: fromAppWallet
          ? () => widget.onEvent(const SellMaxPressed())
          : null,
    );
  }

  Widget _currency(BuildContext context, AmountEditing editing) {
    final markets = amountMarkets(sellAmountPolicy, editing.context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          context.loc.exchangeCurrencyDropdownTitle,
          style: context.bullType.body,
        ),
        const Gap(4),
        BullDropdown<String>(
          value: editing.draft.market.currency.code,
          items: [
            for (final market in markets)
              BullPickerItem(
                value: market.currency.code,
                label: market.currency.code,
              ),
          ],
          onChanged: (code) {
            if (ExchangeCatalog.parse(code) case KnownCurrency(:final market)) {
              widget.onEvent(SellAmountChanged(AmountMarketChosen(market)));
            }
          },
        ),
      ],
    );
  }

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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(context.loc.buySelectWallet, style: context.bullType.body),
        const Gap(4),
        BullDropdown<String>(
          value: sources.containsKey(selected) ? selected : null,
          hint: context.loc.sellWhichWalletQuestion,
          items: [
            for (final wallet in wallets)
              BullPickerItem(
                value: _keyOf(wallet.source),
                label: _walletName(context, wallet),
              ),
            for (final MapEntry(:key, value: source) in sources.entries)
              if (source case PayinFromExternal(:final rail))
                BullPickerItem(
                  value: key,
                  label: context.loc.sellFromExternalWallet(
                    _railName(context, rail),
                  ),
                ),
          ],
          onChanged: (key) {
            if (sources[key] case final source?) {
              widget.onEvent(SellSourcePicked(source));
            }
          },
        ),
      ],
    );
  }
}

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
