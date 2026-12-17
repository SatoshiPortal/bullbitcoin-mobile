import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/atlas_wallet_session.dart';
import 'package:atlas/frames/wallet_demo.dart';
import 'package:bull_ui/bull_ui.dart'
    show BullAmountCurrency, BullUiLocalizations;
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart'
    show
        BitcoinUnit,
        ConvertAmount,
        FormatAmount,
        Outpoint,
        Sats,
        SendRouteArgs;

void openDemoSend(BuildContext context, SendRouteArgs<DemoWallet> args) =>
    context.push<void>(AtlasLink.locationOf('send-payment'), extra: args);

Outpoint demoSendOutpoint(DemoCoin coin) => (
  txId: coin.id.codeUnits
      .map((code) => code.toRadixString(16).padLeft(2, '0'))
      .join()
      .padRight(64, '0'),
  vout: 0,
);

// Intentionally invalid checksums. The Atlas recognizes only these samples.
const sendDemoBitcoinAddress = 'bc1qw508d6qejxtdg4y5r3zarvary0c5xw7kv8f3tq';
const sendDemoInputAddress = 'bc1qqyqszqgpqyqszqgpqyqszqgpqyqszqgpyfl4fq';
const sendDemoChangeAddress = 'bc1qqcrqvpsxqcrqvpsxqcrqvpsxqcrqvpsxyecswq';
const sendDemoInvoice =
    'lnbc10u1p59tufasp53yuqahahgct058zglxvhezp9nyz5fvt2kn2lsl6mg9qgsts8c72spp56hym2dpcyy0878h7q5h4t30cwclp9vd0tqpn4dns0a3mmspzkh9qdqqxqyp2xqcqz95rzjqg2n4jluz7ty6mn96krzje43zm7ylttjvcxcccg99tmm30s6lm4d6zzxeyqq28qqqqqqqqqqqqqqq9gq2y9qyysgqpmw883kkclyxpr2u8mg9pl47909yhtt83pjvt3qz3s9puyf39vdp4ar7zu47r4mfawkc2s99vm292udx9n3s5fnrjyngnsxkxn2l60qpn65s0q';
const sendDemoInvoiceSats = 1000;

const sendDemoAmount = 250000;
const sendDemoFee = 1240;
const sendDemoTotalDebit = sendDemoAmount + sendDemoFee;
const sendDemoExplorerUrl =
    'https://explorer.invalid/address/$sendDemoBitcoinAddress';
const sendDemoSignedTransaction = 'atlas-demo-signed-transaction';
const sendDemoInvalidTransaction =
    "This doesn't look like a valid signed transaction. Make sure you pasted the full PSBT or transaction.";

const _amountSourceIds = [demoBitcoinWalletId, demoLiquidWalletId];
const _fixedInvoiceSourceIds = [demoBitcoinWalletId, demoLiquidWalletId];

/// The authored source list for each preview, independent of demo balances.
List<DemoWallet> demoSendWalletChoices({required bool invoice}) => [
  for (final id in invoice ? _fixedInvoiceSourceIds : _amountSourceIds)
    ?demoWallet(id),
];

String demoSendMagnitude(BuildContext context, int sats, BitcoinUnit unit) =>
    unit == BitcoinUnit.sats
    ? MaterialLocalizations.of(context).formatDecimal(sats.abs())
    : Sats.fromInt(sats.abs()).toBitcoinText(unit);

/// Review heroes follow the selected unit; monetary detail rows stay in sats.
final class DemoSendReviewMoney {
  final BuildContext context;
  final AtlasWalletSession session;

  DemoSendReviewMoney(this.context) : session = AtlasWalletScope.of(context);

  bool get hidden => session.hideAmounts;
  BitcoinUnit get unit => session.unit;
  String get unitTooltip => unit == BitcoinUnit.btc
      ? 'Show this amount in sats'
      : 'Show this amount in BTC';

  void toggleUnit() => session.unit = unit == BitcoinUnit.btc
      ? BitcoinUnit.sats
      : BitcoinUnit.btc;

  String _magnitude(int sats, BitcoinUnit unit) => hidden
      ? BullUiLocalizations.of(context).amountHidden
      : demoSendMagnitude(context, sats, unit);

  String hero(int sats) => _magnitude(sats, unit);

  String sats(int value, {bool debit = false}) =>
      '${debit && !hidden ? '−' : ''}${_magnitude(value, BitcoinUnit.sats)} sats';

  String? fiat(int sats) {
    if (hidden) return null;
    final currency = session.currency;
    final fiat = ConvertAmount.satsToFiat(sats, demoWalletPrice(currency));
    return '≈ ${FormatAmount.fiat(fiat, currency)}';
  }
}

final sendDemoCurrencies = List<BullAmountCurrency>.unmodifiable([
  for (final currency in demoWalletCurrencies)
    BullAmountCurrency(
      code: currency.code,
      decimals: currency.code == 'COP' ? 0 : 2,
      price: demoWalletPrice(currency.code),
      priceAt: DateTime.utc(2026, 12, 16),
    ),
]);

/// The Instant payments fixture is the explicit Liquid address preview.
bool demoSendUsesClassicAddress(SendRouteArgs<DemoWallet> args) =>
    args.isSpMode ||
    args.isSweep ||
    args.selectedOutpoints.isNotEmpty ||
    args.wallet?.id == demoLiquidWalletId;
