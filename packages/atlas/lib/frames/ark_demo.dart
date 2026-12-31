import 'package:ark_pages/ark_pages.dart' show ArkFiat;

/// Ark is only enabled on regtest. These destinations have regtest prefixes
/// and deliberately invalid checksums; they cannot be scanned and paid.
const demoArkAddress =
    'tark1pwh9vsmezqqpharv69q4z8m6x364d5m5prnmcalcalq9pdmzw0y7mpveck4pcfhezqypczkrrj3lkx5ue4qrf4jc7ztpt9htdttmh2judhqnu7aue8p0y9mqqqqqqq';
const demoArkBitcoinAddress = 'bcrt1qqszqgpqyqszqgpqyqszqgpqyqszqgpqy5dl50q';

// The regtest Bark policy rejects Ark-bound amounts below this net amount.
const demoArkMinimumNet = 330;
const demoArkLightningReceiveFee = 40;

const demoArkBoardAvailable = 250000;
const demoArkBoardMinimum = 1000;
const demoArkBoardMinerFee = 500;
const demoArkBoardArkFee = 40;
const demoArkBoardAmount = 25000;
const demoArkBoardBelowMinimum = 999;
const demoArkBoardFee = 540;
const demoArkBoardNet = 24960;
const demoArkBoardDebit = 25500;
const demoArkBoardLargeAmount = 100000;
const demoArkBoardLargeNet = 99960;
const demoArkBoardLargeDebit = 100500;
const demoArkBoardAboveAvailable = 300000;
final demoArkExitSats = BigInt.from(25000);
final demoArkExitFee = BigInt.from(1200);
final demoArkExitBroadcastFee = BigInt.from(800);
final demoArkExitClaimFee = BigInt.from(400);
final demoArkExitNet = BigInt.from(149600);
final demoArkVtxoSats = BigInt.from(150000);
final demoArkOtherVtxoSats = BigInt.from(12345);
const demoArkOtherVtxo =
    '3b1c0f5de27a8c9e46d1a05f7b28c4e9d36a1f08b57c2e94d0a6f13b8c75e2a4:1';
final demoArkVtxoCreatedAt = DateTime.utc(2026, 7, 14, 9, 30);

/// A 25,000 sats invoice less its fee.
const demoArkReceiveNet = 24960;

/// A 100,000 sats invoice less its fee.
const demoArkLargeReceiveNet = 99960;
const demoArkPaymentAmount = 25000;
const demoArkPaymentRejectedAmount = 329;
const demoArkPaymentFee = 40;
const demoArkPaymentDebit = 25040;
const demoArkPaymentLargeAmount = 100000;
const demoArkPaymentLargeDebit = 100040;
const demoArkPaymentOverBalance = 175000;
const demoArkPaymentMinimumDebit = 370;

/// Today at [hour]:[minute], so a fixture movement reads as Today.
DateTime demoArkToday(int hour, int minute) {
  final now = DateTime.now();
  return DateTime(now.year, now.month, now.day, hour, minute);
}

/// Regtest invoices of the amounts the routes show, with deliberately invalid
/// checksums so that they cannot be paid. A test checks both properties.
const demoArkInvoice25000 =
    'lnbcrt250000n1p59tufasp53yuqahahgct058zglxvhezp9nyz5fvt2kn2lsl6mg9qgsts8c72spp56hym2dpcyy0878h7q5h4t30cwclp9vd0tqpn4dns0a3mmspzkh9qdqqxqyp2xqcqz95rzjqg2n4jluz7ty6mn96krzje43zm7ylttjvcccg99tmm30s6lm4d6zzxeyqq28qqqqqqqqqqqqqqq9gq2y9qyysgqpmw883kkclyxpr2u8mg9pl47909yhtt83pjvt3qz3s9puyf39vdp4ar7zu47r4mfawkc2s99vm292udx9n3s5fnrjyngnsxkxn2l60qpqqqqqq';
const demoArkInvoice370 =
    'lnbcrt3700n1p59tufasp53yuqahahgct058zglxvhezp9nyz5fvt2kn2lsl6mg9qgsts8c72spp56hym2dpcyy0878h7q5h4t30cwclp9vd0tqpn4dns0a3mmspzkh9qdqqxqyp2xqcqz95rzjqg2n4jluz7ty6mn96krzje43zm7ylttjvcccg99tmm30s6lm4d6zzxeyqq28qqqqqqqqqqqqqqq9gq2y9qyysgqpmw883kkclyxpr2u8mg9pl47909yhtt83pjvt3qz3s9puyf39vdp4ar7zu47r4mfawkc2s99vm292udx9n3s5fnrjyngnsxkxn2l60qpqqqqqq';
const demoArkInvoice100000 =
    'lnbcrt1000000n1p59tufasp53yuqahahgct058zglxvhezp9nyz5fvt2kn2lsl6mg9qgsts8c72spp56hym2dpcyy0878h7q5h4t30cwclp9vd0tqpn4dns0a3mmspzkh9qdqqxqyp2xqcqz95rzjqg2n4jluz7ty6mn96krzje43zm7ylttjvcccg99tmm30s6lm4d6zzxeyqq28qqqqqqqqqqqqqqq9gq2y9qyysgqpmw883kkclyxpr2u8mg9pl47909yhtt83pjvt3qz3s9puyf39vdp4ar7zu47r4mfawkc2s99vm292udx9n3s5fnrjyngnsxkxn2l60qpqqqqqq';

/// The USD equivalent of each amount the routes show, at 1 USD per 1,000
/// sats. A test checks every entry against that rate.
const _demoArkFiat = <int, double>{
  329: 0.329,
  330: 0.33,
  369: 0.369,
  370: 0.37,
  999: 0.999,
  24960: 24.96,
  25000: 25,
  99960: 99.96,
  100000: 100,
  demoArkPaymentOverBalance: 175,
  250000: 250,
  300000: 300,
};

/// The fiat equivalent of [sats], one of the amounts the routes show.
/// Another amount has no registered equivalent: it fails loudly.
ArkFiat demoArkFiatValue(int sats) => ArkFiat(
  value:
      _demoArkFiat[sats] ??
      (throw ArgumentError.value(sats, 'sats', 'no registered fiat value')),
  currencyCode: 'USD',
);
