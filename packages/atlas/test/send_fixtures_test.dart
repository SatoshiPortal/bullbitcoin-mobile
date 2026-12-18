import 'package:atlas/frames/pages/sp_fixture.dart' show spDemoReusableAddress;
import 'package:atlas/frames/send_fixtures.dart';
import 'package:flutter_test/flutter_test.dart';

const _alphabet = 'qpzry9x8gf2tvdw0s3jn54khce6mua7l';

int _checksum(String value) {
  final split = value.lastIndexOf('1');
  final prefix = value.substring(0, split).codeUnits;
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
    for (final char in value.substring(split + 1).split(''))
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
}
