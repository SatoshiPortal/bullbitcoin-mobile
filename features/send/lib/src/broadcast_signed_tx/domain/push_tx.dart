import 'dart:convert';

import 'package:convert/convert.dart';
import 'package:crypto/crypto.dart';

/// A PushTx URI whose fragment contains a checksum-verified raw transaction.
final class PushTx {
  final Uri uri;
  final String transactionHex;

  const PushTx._(this.uri, this.transactionHex);

  static PushTx? tryParse(Uri? uri) {
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty) {
      return null;
    }

    try {
      final parameters = <String, String>{};
      for (final pair in uri.fragment.split('&')) {
        final separator = pair.indexOf('=');
        if (separator < 1) return null;
        final key = Uri.decodeQueryComponent(pair.substring(0, separator));
        final value = Uri.decodeQueryComponent(pair.substring(separator + 1));
        if (value.isEmpty || parameters.containsKey(key)) return null;
        parameters[key] = value;
      }
      final payload = parameters['t'];
      final checksum = parameters['c'];
      if (payload == null || checksum == null) return null;

      final bytes = _decodeBase64Url(payload);
      final checksumBytes = _decodeBase64Url(checksum);
      if (checksumBytes.length != 4) return null;

      final digest = sha256.convert(bytes).bytes;
      for (var i = 0; i < checksumBytes.length; i++) {
        if (checksumBytes[i] != digest[i]) return null;
      }
      return PushTx._(uri, hex.encode(bytes));
    } on FormatException {
      return null;
    }
  }

  static List<int> _decodeBase64Url(String value) {
    final bytes = base64Url.decode(base64Url.normalize(value));
    final canonical = base64Url.encode(bytes);
    if (value != canonical && value != canonical.replaceAll('=', '')) {
      throw const FormatException('Non-canonical PushTx base64url');
    }
    return bytes;
  }
}
