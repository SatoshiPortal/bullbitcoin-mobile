const _alphabet = 'qpzry9x8gf2tvdw0s3jn54khce6mua7l';
const _generators = [
  0x3b6a57b2,
  0x26508e6d,
  0x1ea119fa,
  0x3d4233dd,
  0x2a1462b3,
];

/// The lowercase prefix and five-bit values of a Bech32m string of any length,
/// without its checksum. Null when the text is not valid Bech32m.
(String prefix, List<int> values)? decodeBech32m(String input) {
  final text = input.toLowerCase();
  if (input != text && input != input.toUpperCase()) return null;
  final separator = text.lastIndexOf('1');
  if (separator < 1 || separator + 7 > text.length) return null;
  final prefix = text.substring(0, separator);
  final values = [
    for (final character in text.substring(separator + 1).split(''))
      _alphabet.indexOf(character),
  ];
  if (values.contains(-1)) return null;

  var checksum = 1;
  for (final value in [
    ...prefix.codeUnits.map((unit) => unit >> 5),
    0,
    ...prefix.codeUnits.map((unit) => unit & 31),
    ...values,
  ]) {
    final top = checksum >> 25;
    checksum = ((checksum & 0x1ffffff) << 5) ^ value;
    for (var bit = 0; bit < 5; bit++) {
      if (((top >> bit) & 1) != 0) checksum ^= _generators[bit];
    }
  }
  return checksum == 0x2bc830a3
      ? (prefix, values.sublist(0, values.length - 6))
      : null;
}
