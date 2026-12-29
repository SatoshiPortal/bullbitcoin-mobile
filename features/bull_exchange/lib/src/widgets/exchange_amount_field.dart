import 'package:bull_exchange/src/exchange_balance_display.dart';
import 'package:bull_exchange/src/exchange_l10n.dart';
import 'package:bull_ui/bull_ui.dart'
    show BullIcon, BullIcons, BullSpacing, BullThemeX, BullTypographyX;
import 'package:exchange/exchange.dart' show BtcNetwork;
import 'package:exchange/steps.dart';
import 'package:exchange_pages/exchange_pages.dart'
    show ExchangeOrderAmountInput;
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart' show BitcoinUnit, FormatAmount;

/// The amount of an exchange order being entered (prototype `ex-buy`): typed
/// in the market's currency or the user's bitcoin unit, with what it comes to
/// in the other at the market rate, and the flip between the two.
class ExchangeAmountField extends StatelessWidget {
  const ExchangeAmountField({
    super.key,
    required this.editing,
    required this.unit,
    required this.controller,
    required this.focusNode,
    required this.onFlip,
    this.error = false,
    this.onCurrencyTap,
  });

  final AmountEditing editing;
  final BitcoinUnit unit;
  final TextEditingController controller;
  final FocusNode focusNode;

  /// Null for an amount typed only in fiat.
  final VoidCallback? onFlip;

  /// Turns the amount red while the step refuses it.
  final bool error;

  /// Makes the currency a button, such as one that opens the balances.
  final VoidCallback? onCurrencyTap;

  @override
  Widget build(BuildContext context) {
    final currency = editing.draft.market.currency;
    final inFiat = editing.draft.unit == AmountUnit.fiat;
    final alternate = inFiat ? unit.code : currency.code;
    return ExchangeOrderAmountInput(
      controller: controller,
      focusNode: focusNode,
      code: inFiat ? currency.code : unit.code,
      decimals: inFiat ? currency.decimals : unit.decimals,
      equivalent: exchangeAmountEquivalent(editing, unit),
      alternateCode: alternate,
      // The line is kept from the start, so the amount never moves when the
      // rate (and with it the line) arrives.
      reserveEquivalent: true,
      equivalentLoading: editing.quote is RateLoading,
      onFlip: onFlip,
      error: error,
      onCurrencyTap: onCurrencyTap,
    );
  }
}

/// What [editing]'s amount comes to in the other unit, such as
/// `≈ 55,919 sats`; null without an amount or a rate.
String? exchangeAmountEquivalent(AmountEditing editing, BitcoinUnit unit) {
  // An empty amount still shows what nothing comes to once the rate is in,
  // as the prototype's `≈ 0 sats` under the hero.
  final value = switch ((editing.draft.text.isEmpty, editing.quote)) {
    (true, RateReady()) => 0.0,
    _ => double.tryParse(convertedDraftText(editing.draft, editing.quote)),
  };
  if (value == null) return null;
  return switch (editing.draft.unit) {
    AmountUnit.fiat => switch (unit) {
      BitcoinUnit.sats => '≈ ${FormatAmount.sats((value * 1e8).round())}',
      BitcoinUnit.btc => '≈ ${FormatAmount.btc(value)}',
    },
    AmountUnit.bitcoin =>
      '≈ ${FormatAmount.fiat(value, editing.draft.market.currency.code, simpleFormat: true)}',
  };
}

/// Why the amount step cannot go on, in red under the amount's rows, as
/// elsewhere in the app's flows.
class ExchangeAmountProblem extends StatelessWidget {
  const ExchangeAmountProblem(this.message, {super.key});

  final String message;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: BullSpacing.xxs),
      child: Text(
        message,
        textAlign: TextAlign.center,
        style: context.bullType.body.copyWith(color: context.bull.error),
      ),
    ),
  );
}

/// A neutral status line under an amount, announced when it appears: work the
/// user started is still running, so it reads as muted body text, never as an
/// error.
class ExchangeProgressNotice extends StatelessWidget {
  const ExchangeProgressNotice(this.message, {super.key});

  final String message;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: BullSpacing.xxs),
      child: Text(
        message,
        textAlign: TextAlign.center,
        style: context.bullType.body.copyWith(color: context.bull.textMuted),
      ),
    ),
  );
}

/// The coin of a bitcoin rail, beside a wallet or a rail in a picker, as in
/// the Send wallet picker.
class ExchangeRailIcon extends StatelessWidget {
  const ExchangeRailIcon(this.rail, {super.key});

  final BtcNetwork rail;

  @override
  Widget build(BuildContext context) => BullIcon(
    exchangeRailIconData(rail),
    size: 22,
    color: rail.color(context),
  );
}

/// The glyph of a bitcoin rail.
IconData exchangeRailIconData(BtcNetwork rail) => switch (rail) {
  BtcNetwork.bitcoin => BullIcons.currencyBitcoin,
  BtcNetwork.liquid => BullIcons.waterDrop,
  BtcNetwork.lightning => Icons.bolt,
};

extension ExchangeRailColor on BtcNetwork {
  /// The colour of the rail's glyph.
  Color color(BuildContext context) => switch (this) {
    BtcNetwork.bitcoin => context.bull.bitcoinOrange,
    BtcNetwork.liquid => context.bull.liquidTeal,
    BtcNetwork.lightning => context.bull.text,
  };
}

/// A fiat balance as a choice, such as `USD balance · $120.50`.
String exchangeBalanceLabel(
  BuildContext context,
  String currency,
  double balance,
) {
  final label = context.loc.exchangeBalanceOf(currency);
  if (context.exchangeBalancesHidden) return label;
  return '$label · ${context.formatExchangeBalance(balance, currency)}';
}
