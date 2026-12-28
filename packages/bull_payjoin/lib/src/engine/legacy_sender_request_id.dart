part of 'pdk_payjoin_datasource.dart';

// The binding serializes a v2 endpoint as one canonical ShortId path segment
// followed by validated fragment fields sorted with '-' delimiters (including
// for inputs that used '+' or a different order). A v1 fragment is opaque.
final _v2EndpointWithPq = RegExp(
  r'^(/[QPZRY9X8GF2TVDW0S3JN54KHCE6MUA7L]{13}'
  r'#EX1[A-Z0-9]+-OH1[A-Z0-9]+)-PQ1[A-Z0-9]*(-RK1[A-Z0-9]+)$',
);

/// Freezes the BIP21 serialization used by Payjoin 0.26. Only call after
/// validating the original request with the protocol parser: this isn't a
/// parser and must not make an unknown required parameter optional.
String _legacySenderRequestId(String bip21, PjUri pjUri) {
  final queryStart = bip21.indexOf('?');
  final fragmentStart = bip21.indexOf('#', queryStart + 1);
  final query = bip21.substring(
    queryStart + 1,
    fragmentStart == -1 ? bip21.length : fragmentStart,
  );
  final parameters = <String, String>{};
  for (final param in query.split('&')) {
    final separator = param.indexOf('=');
    if (separator < 0) continue;
    parameters[param.substring(0, separator)] = param.substring(separator + 1);
  }
  final keys = parameters.keys.map((key) => key.toLowerCase()).toSet();
  final amount = pjUri.amountSats();
  // 0.26 ignored upper-case metadata names. Retain that identity for an old
  // `pj` request, but include the new required amount alias.
  final includeAmount =
      parameters.containsKey('amount') ||
      keys.contains('req-amount') ||
      !parameters.containsKey('pj');
  final pjos =
      parameters['pjos'] ??
      parameters.entries
          .where(
            (entry) =>
                entry.key.toLowerCase() == 'req-pjos' ||
                (!parameters.containsKey('pj') &&
                    entry.key.toLowerCase() == 'pjos'),
          )
          .firstOrNull
          ?.value;

  // The binding's endpoint getter already applies protocol normalization
  // (e.g. canonical IP and port, and the BIP77 fragment). Only the historical
  // QR rendering uppercased the scheme and authority. Don't parse with Dart
  // Uri: that would fold away an explicitly supplied default port.
  final endpoint = pjUri.pjEndpoint();
  final authorityEnd = endpoint.indexOf(
    RegExp(r'[/#?]'),
    endpoint.indexOf('://') + 3,
  );
  final split = authorityEnd == -1 ? endpoint.length : authorityEnd;
  final pathAndFragment = endpoint
      .substring(split)
      .replaceFirstMapped(
        _v2EndpointWithPq,
        (match) => '${match[1]}${match[2]}',
      );
  final renderedEndpoint =
      '${endpoint.substring(0, split).toUpperCase()}$pathAndFragment';
  final result = <String>[
    if (includeAmount && amount != null)
      'amount=${_legacyBitcoinAmount(amount)}',
    if (parameters['label'] case final label?)
      'label=${_legacyQueryEscape(_decodeQueryBytes(label))}',
    if (parameters['message'] case final message?)
      'message=${_legacyQueryEscape(_decodeQueryBytes(message))}',
    if (pjos != null && _decodeQueryBytes(pjos).singleOrNull == 0x30) 'pjos=0',
    'pj=${_legacyQueryEscape(utf8.encode(renderedEndpoint))}',
  ];
  return 'bitcoin:${pjUri.address()}?${result.join('&')}';
}

String _legacyBitcoinAmount(int sats) {
  const satsPerBitcoin = 100000000;
  final whole = sats ~/ satsPerBitcoin;
  final remainder = sats % satsPerBitcoin;
  if (remainder == 0) return '$whole';
  final fraction = '$remainder'
      .padLeft(8, '0')
      .replaceFirst(RegExp(r'0+$'), '');
  return '$whole.$fraction';
}

// Unlike a form decoder, bitcoin_uri 0.1 kept '+' as a literal. It also
// round-tripped non-UTF-8 label/message bytes.
List<int> _decodeQueryBytes(String value) {
  final bytes = utf8.encode(value);
  final decoded = <int>[];
  for (var i = 0; i < bytes.length; i++) {
    if (bytes[i] == 0x25 && i + 2 < bytes.length) {
      final hex = String.fromCharCodes(bytes, i + 1, i + 3);
      final byte = int.tryParse(hex, radix: 16);
      if (byte != null && byte >= 0) {
        decoded.add(byte);
        i += 2;
        continue;
      }
    }
    decoded.add(bytes[i]);
  }
  return decoded;
}

String _legacyQueryEscape(List<int> bytes) {
  const allowed = r"-._~!$'()*+,;:@/?";
  final result = StringBuffer();
  for (final byte in bytes) {
    final char = String.fromCharCode(byte);
    if ((byte >= 0x30 && byte <= 0x39) ||
        (byte >= 0x41 && byte <= 0x5a) ||
        (byte >= 0x61 && byte <= 0x7a) ||
        allowed.contains(char)) {
      result.write(char);
    } else {
      result.write('%${byte.toRadixString(16).toUpperCase().padLeft(2, '0')}');
    }
  }
  return result.toString();
}
