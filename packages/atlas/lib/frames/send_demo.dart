import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/wallet_demo.dart';
import 'package:bull_ui/bull_ui.dart' show BullAmountCurrency;
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart' show Outpoint, SendRouteArgs;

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

final sendDemoCurrencies = List<BullAmountCurrency>.unmodifiable([
  for (final currency in demoWalletCurrencies)
    BullAmountCurrency(
      code: currency.code,
      decimals: currency.code == 'COP' ? 0 : 2,
      price: demoWalletPrice(currency.code),
      priceAt: DateTime.utc(2026, 12, 16),
    ),
]);

bool demoSendUsesClassicAddress(SendRouteArgs<DemoWallet> args) =>
    args.isSpMode ||
    args.isSweep ||
    args.selectedOutpoints.isNotEmpty ||
    args.wallet?.liquid == true;
