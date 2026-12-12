import 'dart:convert';

import 'package:primitives/primitives.dart'
    show AssetConstants, BitcoinUnit, NetworkEnv, Sats;
import 'package:satoshifier/payment_request.dart' show Bip21PaymentRequest;

/// Read once, then publish with fresh admission or abandon the right.
typedef IncomingRecipientClaim = ({
  String input,
  Bip21PaymentRequest? selectedRequest,
  Future<bool> Function()? recheckRail,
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
  final SilentPaymentLink? silentPayment;

  const IncomingPaymentLink._(
    this.input,
    this.scheme,
    this.invoice,
    this.assetId, [
    this.silentPayment,
  ]);

  String get identity => silentPayment?.identity ?? input;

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
    if (uri == null) return null;
    try {
      final queryIndex = payload.indexOf('?');
      if (scheme == 'bitcoin' && queryIndex >= 0) {
        final pairs = [
          for (final field in payload.substring(queryIndex + 1).split('&'))
            if (field.isNotEmpty) _bitcoinQueryPair(field),
        ];
        final keys = {for (final (key, _) in pairs) key};
        if (keys.contains('sprt')) return null;
        if (keys.contains('sp') || keys.contains('tsp')) {
          if (keys.any(
            (key) =>
                key.isEmpty ||
                key.startsWith('req-') ||
                const {'lightning', 'ark', 'tark'}.contains(key),
          )) {
            return null;
          }
          final sp = SilentPaymentLink.parse(destination, [
            for (final (key, encoded) in pairs)
              (key, Uri.decodeComponent(encoded)),
          ]);
          return sp == null
              ? null
              : IncomingPaymentLink._('', scheme, null, null, sp);
        }
      }
      // The historical BIP21 decoder uses the last literal '?' but Uri uses
      // the first. SP above never passes the original URI to that decoder.
      if (queryIndex != payload.lastIndexOf('?')) return null;
      if (!RegExp(r'^[A-Za-z0-9]+$').hasMatch(destination)) return null;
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
        _canonicalizeOrdinaryQueryKeys(input),
        scheme,
        invoice,
        parameters['assetid'],
      );
    } on FormatException {
      return null;
    }
  }

  // The ordinary detector looks up literal lowercase names. Keep the
  // original query values and unknown fields byte-for-byte.
  static String _canonicalizeOrdinaryQueryKeys(String input) {
    final queryStart = input.indexOf('?') + 1;
    if (queryStart == 0) return input;
    final fields = input.substring(queryStart).split('&');
    for (var i = 0; i < fields.length; i++) {
      final field = fields[i];
      final separator = field.indexOf('=');
      final rawName = separator < 0 ? field : field.substring(0, separator);
      final name = Uri.decodeQueryComponent(rawName).toLowerCase();
      if (const {
        'amount',
        'label',
        'message',
        'lightning',
        'pj',
        'pjos',
        'assetid',
      }.contains(name)) {
        fields[i] = separator < 0 ? name : '$name${field.substring(separator)}';
      }
    }
    return '${input.substring(0, queryStart)}${fields.join('&')}';
  }

  // BIP321 uses RFC3986, not form encoding: literal '+' is data.
  static (String, String) _bitcoinQueryPair(String field) {
    final index = field.indexOf('=');
    final key = index < 0 ? field : field.substring(0, index);
    return (
      Uri.decodeComponent(key).toLowerCase(),
      index < 0 ? '' : field.substring(index + 1),
    );
  }

  bool supports(NetworkEnv environment) {
    if (silentPayment case final sp?) return environment == sp.network;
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

/// The BIP321 envelope's rail-neutral instructions. No runtime capability is
/// needed to parse or deduplicate it.
final class SilentPaymentLink {
  final String address;
  final NetworkEnv network;
  final String? bitcoinAddress;
  final int? amountSat;
  final String label;

  const SilentPaymentLink._(
    this.address,
    this.network,
    this.bitcoinAddress,
    this.amountSat,
    this.label,
  );

  static final _bitcoinBech32Prefix = RegExp(
    r'^(?:bc1|tb1|bcrt1)',
    caseSensitive: false,
  );
  static final _silentAddress = RegExp(
    r'^(sp|tsp|sprt)1[a-z0-9]+$',
    caseSensitive: false,
  );

  String get identity => jsonEncode([
    'sp',
    address.toLowerCase(),
    switch (bitcoinAddress) {
      final body? when _bitcoinBech32Prefix.hasMatch(body) =>
        body.toLowerCase(),
      final body => body,
    },
    amountSat,
    label,
  ]);

  static SilentPaymentLink? parse(
    String destination,
    List<(String, String)> query,
  ) {
    if (!RegExp(r'^[A-Za-z0-9]*$').hasMatch(destination)) return null;
    final controls = <String, String>{};
    for (final (key, value) in query) {
      if (!const {
        'sp',
        'tsp',
        'amount',
        'label',
        'message',
        'pop',
      }.contains(key)) {
        continue;
      }
      if (controls.containsKey(key)) return null;
      controls[key] = value;
    }
    final primary = controls['sp'];
    final alias = controls['tsp'];
    if (primary != null && alias != null) return null;
    final address = primary ?? alias;
    if (address == null) return null;
    final network = switch (_silentAddress
        .firstMatch(address)
        ?.group(1)
        ?.toLowerCase()) {
      'sp' => NetworkEnv.mainnet,
      'tsp' => NetworkEnv.testnet,
      'sprt' => NetworkEnv.regtest,
      _ => null,
    };
    if (network == null || (alias != null && network != NetworkEnv.testnet)) {
      return null;
    }
    final amount = controls['amount'];
    final sats = amount == null
        ? null
        : Sats.tryParseBitcoin(amount, BitcoinUnit.btc);
    if (amount != null && (sats == null || sats.value == BigInt.zero)) {
      return null;
    }
    return SilentPaymentLink._(
      address,
      network,
      destination.isEmpty ? null : destination,
      sats?.value.toInt(),
      controls['label'] ?? '',
    );
  }
}
