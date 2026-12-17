import 'package:atlas/frames/pages/sp_fixture.dart';
import 'package:flutter_test/flutter_test.dart';

const _alphabet = 'qpzry9x8gf2tvdw0s3jn54khce6mua7l';

// BIP352 and Taproot both use the BIP350 Bech32m checksum.
int _checksumResidue(String address) {
  final separator = address.lastIndexOf('1');
  final prefix = address.substring(0, separator).codeUnits;
  const generators = [
    0x3b6a57b2,
    0x26508e6d,
    0x1ea119fa,
    0x3d4233dd,
    0x2a1462b3,
  ];
  var residue = 1;
  for (final symbol in [
    for (final char in prefix) char >> 5,
    0,
    for (final char in prefix) char & 31,
    for (final char in address.substring(separator + 1).split(''))
      _alphabet.indexOf(char),
  ]) {
    final high = residue >> 25;
    residue = ((residue & 0x1ffffff) << 5) ^ symbol;
    for (final (index, generator) in generators.indexed) {
      if (((high >> index) & 1) != 0) residue ^= generator;
    }
  }
  return residue;
}

void main() {
  test('Silent Payments and Taproot demos have invalid checksums', () {
    const bech32m = 0x2bc830a3;
    // Lowercase form of the BIP350 valid checksum vector A1LQFN3A.
    expect(_checksumResidue('a1lqfn3a'), bech32m);
    for (final (address, prefix, length) in [
      (spDemoReusableAddress, 'sp1q', 116),
      for (final address in spDemoTaprootAddresses) (address, 'bc1p', 62),
    ]) {
      expect(address, matches(RegExp('^$prefix[$_alphabet]+\$')));
      expect(address, hasLength(length));
      expect(
        _checksumResidue(address),
        isNot(isIn([1, bech32m])),
        reason: 'The Atlas must never show a payable demo address.',
      );
    }
  });
}
