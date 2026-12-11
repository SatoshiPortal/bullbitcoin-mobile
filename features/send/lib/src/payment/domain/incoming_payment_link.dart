import 'dart:convert';

import 'package:primitives/primitives.dart' show AssetConstants, NetworkEnv;

/// Read once, then publish with fresh admission or abandon the right.
typedef IncomingRecipientClaim = ({
  String input,
  bool Function() admitPublication,
  void Function() abandon,
});

/// The OS entry envelope, not a second payment parser. Send still validates
/// the destination, amount and payment metadata through its ordinary detector.
final class IncomingPaymentLink {
  final String input;
  final String scheme;
  final String? invoice;
  final String? assetId;

  const IncomingPaymentLink._(
    this.input,
    this.scheme,
    this.invoice,
    this.assetId,
  );

  static final _invalidCharacter = RegExp(r'[\x00-\x20\x7f]');
  static final _lightningAddress = RegExp(
    r'^[a-zA-Z0-9._%+\-]+(?:@|%40)[a-zA-Z0-9.\-]+\.[a-zA-Z]{2,}$',
  );
  static final _lnurl = RegExp(r'^lnurl1[0-9a-z]+$', caseSensitive: false);
  static final _invoice = RegExp(
    r'^ln(bcrt|bc|tb)[0-9]*[munp]?1[0-9a-z]+$',
    caseSensitive: false,
  );
  static final _malformedEscape = RegExp(r'%(?![a-fA-F0-9]{2})');

  static IncomingPaymentLink? parse(String raw) {
    const maxBytes = 8 * 1024;
    if (raw.length > maxBytes ||
        utf8.encode(raw).length > maxBytes ||
        _invalidCharacter.hasMatch(raw) ||
        _malformedEscape.hasMatch(raw) ||
        // The downstream BIP21 decoder uses the last literal '?' but Uri
        // uses the first. Encoded question marks are unambiguous to both.
        raw.indexOf('?') != raw.lastIndexOf('?') ||
        raw.contains('#')) {
      return null;
    }
    final colon = raw.indexOf(':');
    if (colon < 0) return null;
    final scheme = raw.substring(0, colon).toLowerCase();
    final payload = raw.substring(colon + 1);
    if (payload.isEmpty || payload.startsWith('//')) return null;

    if (scheme == 'lightning') {
      if (_invoice.hasMatch(payload)) {
        return IncomingPaymentLink._(
          'lightning:$payload',
          scheme,
          payload,
          null,
        );
      }
      if (_lnurl.hasMatch(payload)) {
        return IncomingPaymentLink._('lightning:$payload', scheme, null, null);
      }
      if (_lightningAddress.hasMatch(payload)) {
        final address = payload.contains('@')
            ? payload
            : payload.replaceFirst(RegExp(r'%40(?=[^%]*$)'), '@');
        return IncomingPaymentLink._('lightning:$address', scheme, null, null);
      }
      return null;
    }
    if (scheme != 'bitcoin' &&
        scheme != 'liquidnetwork' &&
        scheme != 'liquidtestnet') {
      return null;
    }

    final input = '$scheme:$payload';
    final uri = Uri.tryParse(input);
    final destination = payload.split('?').first;
    if (uri == null || !RegExp(r'^[A-Za-z0-9]+$').hasMatch(destination)) {
      return null;
    }
    try {
      final parameters = <String, String>{};
      for (final entry in uri.queryParametersAll.entries) {
        final name = entry.key.toLowerCase();
        if (name.isEmpty ||
            name.startsWith('req-') ||
            entry.value.length != 1 ||
            parameters.containsKey(name)) {
          return null;
        }
        parameters[name] = entry.value.single;
      }
      final invoice = parameters['lightning'];
      if (invoice != null && !_invoice.hasMatch(invoice)) return null;
      return IncomingPaymentLink._(
        input,
        scheme,
        invoice,
        parameters['assetid'],
      );
    } on FormatException {
      return null;
    }
  }

  bool supports(NetworkEnv environment) {
    if (environment == NetworkEnv.signet) return false;
    final expectedAsset = switch (scheme) {
      'liquidnetwork' when environment == NetworkEnv.mainnet =>
        AssetConstants.lbtcMainnet,
      'liquidtestnet' when environment == NetworkEnv.testnet =>
        AssetConstants.lbtcTestnet,
      'bitcoin' || 'lightning' => null,
      _ => '',
    };
    if (expectedAsset == '' ||
        (assetId != null && assetId?.toLowerCase() != expectedAsset)) {
      return false;
    }
    final invoice = this.invoice;
    if (invoice == null) return true;
    final expectedPrefix = switch (environment) {
      NetworkEnv.mainnet => 'bc',
      NetworkEnv.testnet => 'tb',
      NetworkEnv.regtest => 'bcrt',
      NetworkEnv.signet => '',
    };
    return _invoice.firstMatch(invoice)?.group(1)?.toLowerCase() ==
        expectedPrefix;
  }
}
