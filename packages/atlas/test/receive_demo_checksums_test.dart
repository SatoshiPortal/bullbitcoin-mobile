import 'package:atlas/frames/pages/receive_fixture.dart';
import 'package:flutter_test/flutter_test.dart';

const _charset = 'qpzry9x8gf2tvdw0s3jn54khce6mua7l';

/// A bech32-family code: the checksum length and polynomial differ between
/// Bitcoin (bech32 and bech32m) and Liquid confidential addresses (blech32
/// and blech32m, from Elements' blech32.cpp).
class _Code {
  final int checksumLength;
  final int Function(List<int>) polymod;
  final List<int> constants;

  const _Code(this.checksumLength, this.polymod, this.constants);
}

int _bech32Polymod(List<int> values) {
  const generators = [
    0x3b6a57b2,
    0x26508e6d,
    0x1ea119fa,
    0x3d4233dd,
    0x2a1462b3,
  ];
  var check = 1;
  for (final value in values) {
    final top = check >> 25;
    check = ((check & 0x1ffffff) << 5) ^ value;
    for (var bit = 0; bit < 5; bit++) {
      if ((top >> bit) & 1 == 1) check ^= generators[bit];
    }
  }
  return check;
}

int _blech32Polymod(List<int> values) {
  const generators = [
    0x7d52fba40bd886,
    0x5e8dbf1a03950c,
    0x1c3a3c74072a18,
    0x385d72fa0e5139,
    0x7093e5a608865b,
  ];
  var check = 1;
  for (final value in values) {
    final top = check >> 55;
    check = ((check & 0x7fffffffffffff) << 5) ^ value;
    for (var bit = 0; bit < 5; bit++) {
      if ((top >> bit) & 1 == 1) check ^= generators[bit];
    }
  }
  return check;
}

const _bech32 = _Code(6, _bech32Polymod, [1, 0x2bc830a3]);
const _blech32 = _Code(12, _blech32Polymod, [1, 0x455972a3350f7a1]);

List<int> _expandHrp(String hrp) => [
  for (final unit in hrp.codeUnits) unit >> 5,
  0,
  for (final unit in hrp.codeUnits) unit & 31,
];

({String hrp, List<int> data}) _split(String value) {
  final text = value.toLowerCase();
  final separator = text.lastIndexOf('1');
  return (
    hrp: text.substring(0, separator),
    data: [
      for (final char in text.substring(separator + 1).split(''))
        _charset.indexOf(char),
    ],
  );
}

bool _validChecksum(String value, _Code code) {
  final parts = _split(value);
  if (parts.data.contains(-1)) return false;
  return code.constants.contains(
    code.polymod([..._expandHrp(parts.hrp), ...parts.data]),
  );
}

/// The valid string that ends with a checksum of the given kind: the control
/// that shows the verifier accepts a correct checksum.
String _withValidChecksum(String value, _Code code, int constant) {
  final parts = _split(value);
  final body = parts.data.sublist(0, parts.data.length - code.checksumLength);
  final padded = [
    ..._expandHrp(parts.hrp),
    ...body,
    ...List.filled(code.checksumLength, 0),
  ];
  final mod = code.polymod(padded) ^ constant;
  final checksum = [
    for (var i = 0; i < code.checksumLength; i++)
      (mod >> (5 * (code.checksumLength - 1 - i))) & 31,
  ];
  return '${parts.hrp}1${[
    for (final v in [...body, ...checksum]) _charset[v],
  ].join()}';
}

void main() {
  test('the verifier accepts a string whose checksum was computed', () {
    for (final (demo, code, constant) in [
      (receiveBitcoinAddresses.first, _bech32, 1),
      (receiveInvoicePayload(25000), _bech32, 1),
      (receiveLiquidAddresses.first, _blech32, 0x455972a3350f7a1),
      (receiveLiquidAddresses.first, _blech32, 1),
    ]) {
      expect(
        _validChecksum(_withValidChecksum(demo, code, constant), code),
        isTrue,
      );
    }
  });

  test('the demo Bitcoin addresses have an invalid checksum', () {
    for (final address in receiveBitcoinAddresses) {
      expect(address, startsWith('bc1q'));
      expect(_validChecksum(address, _bech32), isFalse, reason: address);
    }
  });

  test('the demo Liquid addresses have an invalid checksum', () {
    for (final address in receiveLiquidAddresses) {
      expect(address, startsWith('lq1'));
      expect(_validChecksum(address, _blech32), isFalse, reason: address);
    }
  });

  test('every demo invoice has an invalid checksum', () {
    for (final sats in [500, 1000, 25000, 2000000]) {
      final invoice = receiveInvoicePayload(sats);
      expect(invoice.toLowerCase(), startsWith('lnbc'));
      expect(_validChecksum(invoice, _bech32), isFalse, reason: invoice);
    }
  });
}
