import 'package:atlas/frames/pages/signers_fixture.dart';
import 'package:flutter_test/flutter_test.dart';

const _charset = 'qpzry9x8gf2tvdw0s3jn54khce6mua7l';

int _polymod(List<int> values) {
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

List<int> _expandHrp(String hrp) => [
  for (final unit in hrp.codeUnits) unit >> 5,
  0,
  for (final unit in hrp.codeUnits) unit & 31,
];

({String hrp, List<int> data}) _split(String value) {
  final separator = value.lastIndexOf('1');
  return (
    hrp: value.substring(0, separator),
    data: [
      for (final char in value.substring(separator + 1).split(''))
        _charset.indexOf(char),
    ],
  );
}

/// Whether [value] is a bech32 or bech32m string with a correct checksum.
bool _validChecksum(String value) {
  final parts = _split(value.toLowerCase());
  if (parts.data.contains(-1)) return false;
  return const [
    1,
    0x2bc830a3,
  ].contains(_polymod([..._expandHrp(parts.hrp), ...parts.data]));
}

/// The string with its last six symbols replaced by a valid bech32 checksum:
/// the control that shows the verifier accepts a correct checksum.
String _withValidChecksum(String value) {
  final parts = _split(value);
  final body = parts.data.sublist(0, parts.data.length - 6);
  final mod =
      _polymod([..._expandHrp(parts.hrp), ...body, 0, 0, 0, 0, 0, 0]) ^ 1;
  final checksum = [for (var i = 0; i < 6; i++) (mod >> 5 * (5 - i)) & 31];
  return '${parts.hrp}1${[...body, ...checksum].map((v) => _charset[v]).join()}';
}

void main() {
  test('the signer demo address never carries a valid checksum', () {
    expect(_validChecksum(signerFixtureAddress), isFalse);
  });

  test('the verifier accepts a correct checksum, so the check can fail', () {
    final valid = _withValidChecksum(
      'bc1qqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqq',
    );
    expect(_validChecksum(valid), isTrue);
    expect(_validChecksum('${valid.substring(0, valid.length - 1)}q'), isFalse);
  });
}
