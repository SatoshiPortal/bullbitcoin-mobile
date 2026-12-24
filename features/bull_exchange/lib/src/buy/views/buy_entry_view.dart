import 'package:bull_exchange/src/widgets/exchange_no_balance.dart';

import 'dart:async';

import 'package:bull_exchange/src/buy/presentation/buy_flow.dart';
import 'package:bull_exchange/src/buy/buy_payout_method_label.dart';
import 'package:bull_exchange/src/exchange_amount_text.dart';
import 'package:bull_exchange/src/exchange_l10n.dart';
import 'package:bull_exchange/src/exchange_payout_field.dart';
import 'package:bull_exchange/src/funding/fund_exchange_router.dart';
import 'package:bull_exchange/src/steps_l10n.dart';
import 'package:bull_exchange/src/amount_problem_l10n.dart';
import 'package:bull_exchange/src/widgets/exchange_amount_field.dart';
import 'package:bull_ui/bull_ui.dart'
    show
        BullButton,
        BullDropdown,
        BullIcon,
        BullListRow,
        BullListRowDensity,
        BullNotice,
        BullNoticeTone,
        BullPageShell,
        BullPickerItem,
        BullShimmerLine,
        BullSpacing,
        BullSwitch,
        Gap;
import 'package:exchange_pages/exchange_pages.dart'
    show ExchangeAmountCaption, ExchangeAmountPage;
import 'package:exchange/exchange.dart';
import 'package:exchange/steps.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart' show BitcoinUnit, FormatAmount;

/// The buy entry: the amount in a funded balance's currency (fiat or the
/// user's bitcoin unit), the payout wallet or an external address, and the
/// payjoin switch. The amount is checked live for the KYC level and the
/// balance, as before; every button is an event of the flow.
class BuyEntryView extends StatefulWidget {
  const BuyEntryView({
    super.key,
    required this.entry,
    required this.unit,
    required this.payoutField,
    required this.onEvent,
  });

  final BuyEntry entry;
  final BitcoinUnit unit;
  final ExchangePayoutField payoutField;
  final void Function(BuyFlowEvent event) onEvent;

  @override
  State<BuyEntryView> createState() => _BuyEntryViewState();
}

class _BuyEntryViewState extends State<BuyEntryView> {
  late final TextEditingController _amount = TextEditingController(
    text: _fieldText,
  );
  final FocusNode _focus = FocusNode();
  String _address = '';

  AmountEditing? get _editing => switch (widget.entry.amount) {
    final AmountEditing editing => editing,
    AmountNoMarket() ||
    AmountKycDetour() ||
    AmountFundingDetour() ||
    AmountDone() ||
    AmountSessionRejected() => null,
  };

  String get _fieldText => switch (_editing) {
    final editing? => ExchangeAmountText.toField(
      editing.draft.text,
      editing.draft.unit,
      widget.unit,
    ),
    null => '',
  };

  @override
  void initState() {
    super.initState();
    _amount.addListener(_typed);
    if (widget.entry.destination case PickChosen(
      value: DestinationAddress(:final address),
    )) {
      _address = address;
    }
  }

  @override
  void didUpdateWidget(BuyEntryView oldWidget) {
    super.didUpdateWidget(oldWidget);
    final editing = _editing;
    if (editing == null) return;
    final shown = ExchangeAmountText.toDraft(
      _amount.text,
      editing.draft.unit,
      widget.unit,
    );
    if (shown != editing.draft.text) _amount.text = _fieldText;
  }

  void _typed() {
    final editing = _editing;
    if (editing == null) return;
    final text = ExchangeAmountText.toDraft(
      _amount.text,
      editing.draft.unit,
      widget.unit,
    );
    if (text == editing.draft.text) return;
    widget.onEvent(BuyAmountChanged(AmountTyped(text)));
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
    final entry = widget.entry;
    final editing = _editing;
    if (editing == null) {
      return _NoFundedBalance(onEvent: widget.onEvent);
    }
    final currency = editing.draft.market.currency;
    final balance = editing.context.balanceOf(currency);
    final check = checkAmount(
      buyAmountPolicy,
      editing.draft,
      editing.quote,
      editing.context,
    );
    final chosen = entry.destination is PickChosen;
    // Prototype `ex-buy`: why the amount cannot go on sits in red under it,
    // and the amount turns red.
    final error = switch ((editing.problem, check)) {
      (final problem?, _) => problem.toTranslated(context, currency.code),
      (null, AmountCheckShortfall(:final available)) =>
        context.loc.exchangeAmountOverBalance(
          FormatAmount.fiat(available, currency.code, simpleFormat: true),
        ),
      _ => null,
    };
    void next() => widget.onEvent(const BuyContinuePressed());
    return ExchangeAmountPage(
      title: context.loc.exchangeBuyTitle,
      onBack: () => widget.onEvent(const BuyBackPressed()),
      amount: ExchangeAmountField(
        editing: editing,
        unit: widget.unit,
        controller: _amount,
        focusNode: _focus,
        onFlip: () =>
            widget.onEvent(const BuyAmountChanged(AmountUnitToggled())),
        error: error != null,
      ),
      caption: ExchangeAmountCaption(
        error: error,
        maxLabel: context.loc.buyMax,
        // The balance in the unit being typed in; in bitcoin before the rate
        // is known, the balance in fiat.
        onMax: () {
          final max = maxDraftText(balance, editing.draft, editing.quote);
          if (max == null) {
            widget.onEvent(const BuyAmountChanged(AmountUnitToggled()));
          }
          widget.onEvent(
            BuyAmountChanged(
              AmountTyped(max ?? balance.toStringAsFixed(currency.decimals)),
            ),
          );
        },
      ),
      rows: [
        _paymentMethod(context, editing),
        ..._destination(context, entry),
        if (entry.offersPayjoin)
          BullListRow(
            title: context.loc.payjoinUseToggle,
            density: BullListRowDensity.compact,
            trailing: BullSwitch(
              value: entry.payjoin,
              semanticLabel: context.loc.payjoinUseToggle,
              onChanged: (enabled) =>
                  widget.onEvent(BuyPayjoinToggled(enabled)),
            ),
          ),
      ],
      notices: [
        if (editing.quote case RateFailed(:final problem))
          ExchangeAmountProblem(problem.toTranslated(context)),
        ...switch (check) {
          AmountCheckKycRequired() => [
            BullNotice(
              title: context.loc.buyInputKycPending,
              body: context.loc.buyInputKycMessage,
              tone: BullNoticeTone.error,
            ),
          ],
          AmountCheckShortfall() ||
          AmountCheckPassed() ||
          AmountCheckRefused() => const <Widget>[],
        },
      ],
      actionLabel: switch (check) {
        AmountCheckKycRequired() => context.loc.buyInputCompleteKyc,
        AmountCheckShortfall() => context.loc.buyInputFundAccount,
        AmountCheckPassed() ||
        AmountCheckRefused() => context.loc.exchangeReviewButton,
      },
      onAction: switch (check) {
        AmountCheckKycRequired() || AmountCheckShortfall() => next,
        AmountCheckPassed() || AmountCheckRefused() => chosen ? next : null,
      },
      secondaryActions: [
        if (editing.quote is RateFailed)
          BullButton.secondary(
            label: context.loc.retry,
            onPressed: () => widget.onEvent(
              const BuyAmountChanged(AmountRateRetryPressed()),
            ),
          ),
      ],
    );
  }

  /// Pay with (prototype `ex-buy-paywith`): a funded balance; the amount
  /// switches to its currency.
  Widget _paymentMethod(BuildContext context, AmountEditing editing) {
    final markets = amountMarkets(buyAmountPolicy, editing.context);
    return BullDropdown<String>(
      caption: context.loc.exchangePayWith,
      sheetTitle: context.loc.exchangePayWith,
      // The first row: no hairline above (prototype `.list`).
      topDivider: false,
      value: editing.draft.market.currency.code,
      items: [
        for (final market in markets)
          BullPickerItem(
            value: market.currency.code,
            label: exchangeBalanceLabel(
              context,
              market.currency.code,
              editing.context.balanceOf(market.currency),
            ),
          ),
      ],
      onChanged: (code) {
        if (ExchangeCatalog.parse(code) case KnownCurrency(:final market)) {
          widget.onEvent(BuyAmountChanged(AmountMarketChosen(market)));
        }
      },
    );
  }

  /// Send to (prototype `ex-buy-sendto`): one of the user's wallets, or an
  /// address somewhere else.
  List<Widget> _destination(BuildContext context, BuyEntry entry) {
    final wallets = entry.open.context.wallets;
    final selected = entry.selectedWallet;
    final destination = entry.destination;
    return [
      BullDropdown<String?>(
        caption: context.loc.exchangeSendTo,
        sheetTitle: context.loc.exchangeSendBitcoinTo,
        value: selected?.walletId,
        items: [
          for (final wallet in wallets)
            BullPickerItem<String?>(
              value: wallet.walletId,
              label: wallet.displayLabel(context),
              subtitle: buyPayoutMethodLabel(
                context,
                isLiquid: wallet.rail == BtcNetwork.liquid,
              ),
              leading: ExchangeRailIcon(wallet.rail),
            ),
          BullPickerItem<String?>(
            value: null,
            label: context.loc.buyConfirmExternalWallet,
            leading: const BullIcon(Icons.content_paste),
            dividerBefore: true,
          ),
        ],
        onChanged: (walletId) => widget.onEvent(
          BuyDestinationPicked(
            walletId == null
                ? null
                : entry.open.context.walletOf(walletId)?.option,
          ),
        ),
      ),
      if (destination case PickChoosing(problem: PickResolveFailed()))
        ExchangeAmountProblem(context.loc.buyPayoutAddressUnavailable),
      if (destination is PickResolving<DestinationOption, Destination>)
        const BullShimmerLine(height: 14, width: 160),
      if (selected == null) ...[
        const Gap(BullSpacing.xs),
        widget.payoutField(
          value: _address,
          label: context.loc.buyEnterBitcoinAddress,
          hint: context.loc.buyBitcoinAddressHint,
          type: BtcNetwork.bitcoin,
          enabled: true,
          onChanged: (value) {
            setState(() => _address = value);
            widget.onEvent(BuyAddressTyped(value));
          },
          onValidated: (address) {
            if (address != null) widget.onEvent(BuyAddressTyped(address));
          },
        ),
      ],
    ];
  }
}

/// No balance can fund a buy: the user funds the account and comes back to
/// the flow, which reads the account again.
class _NoFundedBalance extends StatelessWidget {
  const _NoFundedBalance({required this.onEvent});

  final void Function(BuyFlowEvent event) onEvent;

  @override
  Widget build(BuildContext context) => BullPageShell(
    title: context.loc.exchangeBuyTitle,
    onBack: () => onEvent(const BuyBackPressed()),
    body: const SizedBox.shrink(),
    footer: ExchangeNoBalance(
      title: context.loc.buyInputInsufficientBalance,
      message: context.loc.buyInputInsufficientBalanceMessage,
      fundLabel: context.loc.buyInputFundAccount,
      onFund: () => unawaited(
        context
            .push<void>(FundExchangeRoute.fundExchange.path)
            .then((_) => onEvent(const BuyFundingReturned())),
      ),
    ),
  );
}
