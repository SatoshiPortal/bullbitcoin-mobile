import 'package:atlas/frames/pages/swap_quote_fixture.dart';
import 'package:flutter_test/flutter_test.dart';

const _alphabet = 'qpzry9x8gf2tvdw0s3jn54khce6mua7l';

int _polymod(String address, {required bool confidential}) {
  final separator = address.lastIndexOf('1');
  final prefix = address.substring(0, separator).codeUnits;
  // BIP173/BIP350 and rust-elements' Blech32 variants expand the prefix
  // identically; their generator polynomials and checksum widths differ.
  final generators = confidential
      ? const [
          0x7d52fba40bd886,
          0x5e8dbf1a03950c,
          0x1c3a3c74072a18,
          0x385d72fa0e5139,
          0x7093e5a608865b,
        ]
      : const [0x3b6a57b2, 0x26508e6d, 0x1ea119fa, 0x3d4233dd, 0x2a1462b3];
  final shift = confidential ? 55 : 25;
  final mask = (1 << shift) - 1;
  var residue = 1;
  for (final symbol in [
    for (final char in prefix) char >> 5,
    0,
    for (final char in prefix) char & 31,
    for (final char in address.substring(separator + 1).split(''))
      _alphabet.indexOf(char),
  ]) {
    final high = residue >> shift;
    residue = ((residue & mask) << 5) ^ symbol;
    for (final (position, generator) in generators.indexed) {
      if ((high >> position) & 1 == 1) residue ^= generator;
    }
  }
  return residue;
}

void main() {
  for (final (fromLiquid, prefix, length, alternativeResidue) in [
    (true, 'bc', 42, 0x2bc830a3),
    (false, 'lq', 101, 0x455972a3350f7a1),
  ]) {
    test('allowlisted $prefix destination has an invalid checksum', () {
      final address = SwapQuoteFixture.address(fromLiquid);
      expect(address, matches(RegExp('^${prefix}1q[$_alphabet]+\$')));
      expect(address, hasLength(length));
      expect(
        _polymod(address, confidential: !fromLiquid),
        isNot(isIn([1, alternativeResidue])),
        reason: 'Atlas must never display a payable fixture address.',
      );
    });
  }
}
