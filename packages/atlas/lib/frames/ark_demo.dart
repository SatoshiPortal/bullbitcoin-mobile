import 'package:atlas/frames/pages/receive_fixture.dart'
    show receiveInvoicePayload;
import 'package:primitives/primitives.dart' show FormatAmount;

/// Ark is only enabled on regtest. These destinations have regtest prefixes
/// and deliberately invalid checksums; they cannot be scanned and paid.
const demoArkAddress =
    'tark1pwh9vsmezqqpharv69q4z8m6x364d5m5prnmcalcalq9pdmzw0y7mpveck4pcfhezqypczkrrj3lkx5ue4qrf4jc7ztpt9htdttmh2judhqnu7aue8p0y9mqqqqqqq';
const demoArkBitcoinAddress = 'bcrt1qqszqgpqyqszqgpqyqszqgpqyqszqgpqy5dl50q';

// The regtest Bark policy rejects Ark-bound amounts below this net amount.
const demoArkMinimumNet = 330;
const demoArkLightningReceiveFee = 40;

String demoArkFiat(int sats) => FormatAmount.fiat(sats / 1000, 'USD');

String demoArkInvoice(int sats) {
  final candidate = receiveInvoicePayload(sats)
      .toLowerCase()
      .replaceFirst('lnbc', 'lnbcrt')
      .replaceFirst(RegExp(r'[^1]{6}$'), 'qqqqqq');
  final separator = candidate.lastIndexOf('1');
  final hrp = candidate.substring(0, separator).codeUnits;
  const alphabet = 'qpzry9x8gf2tvdw0s3jn54khce6mua7l';
  const generators = [
    0x3b6a57b2,
    0x26508e6d,
    0x1ea119fa,
    0x3d4233dd,
    0x2a1462b3,
  ];
  var checksum = 1;
  for (final value in [
    ...hrp.map((code) => code >> 5),
    0,
    ...hrp.map((code) => code & 31),
    ...candidate.substring(separator + 1).split('').map(alphabet.indexOf),
  ]) {
    final top = checksum >> 25;
    checksum = ((checksum & 0x1ffffff) << 5) ^ value;
    for (final (bit, generator) in generators.indexed) {
      if ((top & (1 << bit)) != 0) checksum ^= generator;
    }
  }
  // Flipping the last symbol changes the polymod by one, so a valid checksum
  // cannot survive even in the event of a coincidental match.
  return checksum == 1 || checksum == 0x2bc830a3
      ? '${candidate.substring(0, candidate.length - 1)}p'
      : candidate;
}
