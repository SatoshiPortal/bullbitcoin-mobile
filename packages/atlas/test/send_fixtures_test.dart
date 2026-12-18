import 'package:atlas/frames/pages/sp_fixture.dart' show spDemoReusableAddress;
import 'package:atlas/frames/send_fixtures.dart';
import 'package:flutter_test/flutter_test.dart';

const _alphabet = 'qpzry9x8gf2tvdw0s3jn54khce6mua7l';

int _checksum(String value, {bool liquid = false}) {
  final split = value.lastIndexOf('1');
  final prefix = value.substring(0, split).codeUnits;
  const bech32 = [0x3b6a57b2, 0x26508e6d, 0x1ea119fa, 0x3d4233dd, 0x2a1462b3];
  const blech32 = [
    0x7d52fba40bd886,
    0x5e8dbf1a03950c,
    0x1c3a3c74072a18,
    0x385d72fa0e5139,
    0x7093e5a608865b,
  ];
  final generators = liquid ? blech32 : bech32;
  final shift = liquid ? 55 : 25;
  var residue = 1;
  for (final symbol in [
    for (final char in prefix) char >> 5,
    0,
    for (final char in prefix) char & 31,
    for (final char in value.substring(split + 1).split(''))
      _alphabet.indexOf(char),
  ]) {
    final high = residue >> shift;
    residue = ((residue & ((1 << shift) - 1)) << 5) ^ symbol;
    for (final (index, generator) in generators.indexed) {
      if (((high >> index) & 1) != 0) residue ^= generator;
    }
  }
  return residue;
}

void main() {
  test('all Send address and invoice fixtures have invalid checksums', () {
    const bech32m = 0x2bc830a3;
    expect(_checksum('a12uel5l'), 1);
    expect(_checksum('a1lqfn3a'), bech32m);
    for (final (value, prefix, length) in [
      (sendDemoInputAddress, 'bc1q', 42),
      (sendDemoBitcoinAddress, 'bc1q', 42),
      (sendDemoChangeAddress, 'bc1q', 42),
      (spDemoReusableAddress, 'sp1q', 116),
      (sendDemoInvoice, 'lnbc10u1', null),
    ]) {
      expect(value, matches(RegExp('^$prefix[$_alphabet]+\$')));
      if (length != null) expect(value, hasLength(length));
      expect(_checksum(value), isNot(isIn([1, bech32m])));
    }
  });

  test('Liquid recipient has Liquid shape and an invalid Blech32 checksum', () {
    expect(sendDemoLiquidAddress, matches(RegExp('^lq1q[$_alphabet]{97}\$')));
    // The Elements reference vector differs only in its last checksum digit.
    final valid = '${sendDemoLiquidAddress.substring(0, 100)}5';
    expect(_checksum(valid, liquid: true), 1);
    expect(
      _checksum(sendDemoLiquidAddress, liquid: true),
      isNot(isIn([1, 0x455972a3350f7a1])),
    );
  });
}
