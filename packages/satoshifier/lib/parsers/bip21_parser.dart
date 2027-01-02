import 'package:primitives/primitives.dart' show AssetConstants;
import 'package:satoshifier/satoshifier.dart';

/// Reads payment links as BIP 321 defines them, with the `ark` field of Ark
/// wallets, the `pj` field of Payjoin and the `assetid` field of Liquid.
class Bip21Parser {
  static final _paymentLink = RegExp(
    '^(bitcoin|liquid|liquidnetwork|liquidtestnet):',
    caseSensitive: false,
  );

  /// Fields that say one thing about the payment, so two would contradict.
  static const _single = {
    'amount',
    'label',
    'message',
    'pop',
    'pj',
    'pjos',
    'assetid',
  };

  /// Fields a link may mark as required. Any other one makes it unpayable.
  static const _supported = {
    'amount',
    'label',
    'message',
    'pj',
    'pjos',
    'assetid',
    'bc',
    'tb',
    'lightning',
  };

  static bool isPaymentLink(String data) => _paymentLink.hasMatch(data);

  static Future<Satoshifier> parse(String data) async {
    if (!isPaymentLink(data)) throw 'Invalid payment link';
    final scheme = data.substring(0, data.indexOf(':'));
    final query = data.indexOf('?');
    final body = data.substring(
      scheme.length + 1,
      query < 0 ? data.length : query,
    );
    final fields = _fields(query < 0 ? '' : data.substring(query + 1));
    String field(String key) =>
        Uri.decodeQueryComponent(fields[key]?.single ?? '');

    final (address, network) = await _onChain(scheme, body, fields);
    _checkAsset(field('assetid').toLowerCase(), network);

    final ark = [
      for (final value in fields['ark'] ?? const <String>[])
        if (await ArkAddressParser.tryParse(Uri.decodeComponent(value))
            case final ArkAddress address)
          address,
    ];
    final lightning = await _lightning(fields['lightning'] ?? const []);
    if (address == null && ark.isEmpty && lightning.isEmpty) {
      throw 'Payment link without a destination';
    }

    final amount = field('amount').trim();
    final pj = _payjoinEndpoint(fields['pj']?.single ?? '');
    return Satoshifier.bip21(
      scheme: scheme,
      address: address,
      uri: _normalized(data, query, pj),
      network: network,
      label: Utils.sanitizePaymentLabel(field('label')),
      message: Utils.sanitizePaymentLabel(field('message')),
      sats: amount.isEmpty ? 0 : Utils.btcToSats(amount),
      lightning: lightning,
      ark: ark,
      pj: pj,
      pjos: field('pjos'),
    );
  }

  /// The undecoded values of each field, under its lowercase name.
  static Map<String, List<String>> _fields(String query) {
    final fields = <String, List<String>>{};
    for (final pair in query.split('&').where((pair) => pair.isNotEmpty)) {
      final equals = pair.indexOf('=');
      var key = (equals < 0 ? pair : pair.substring(0, equals)).toLowerCase();
      if (key.startsWith('req-')) {
        key = key.substring(4);
        if (!_supported.contains(key)) throw 'Unsupported required field';
      }
      final values = fields.putIfAbsent(key, () => []);
      if (values.isNotEmpty && _single.contains(key)) throw 'Repeated field';
      values.add(equals < 0 ? '' : pair.substring(equals + 1));
    }
    return fields;
  }

  /// The address of the link and its network, null when the link has none.
  /// A Bitcoin address may also be in `bc`, or in `tb` for the test networks.
  static Future<(String?, Network?)> _onChain(
    String scheme,
    String body,
    Map<String, List<String>> fields,
  ) async {
    final isBitcoin = scheme.toLowerCase() == 'bitcoin';
    final addresses = <(String, Network)>[];
    for (final (key, value) in [
      if (body.isNotEmpty) ('', body),
      if (isBitcoin)
        for (final key in ['bc', 'tb'])
          for (final value in fields[key] ?? const <String>[]) (key, value),
    ]) {
      final parsed = isBitcoin
          ? await BitcoinAddressParser.parse(value)
          : await LiquidAddressParser.parse(value);
      final (address, network) = switch (parsed) {
        BitcoinAddress(:final address, :final network) ||
        LiquidAddress(:final address, :final network) => (address, network),
        _ => throw 'Invalid address',
      };
      // The address decides the network. A scheme or a field that claims a
      // different one is refused rather than carried alongside it.
      final agrees = switch (key) {
        'bc' => network == Network.bitcoinMainnet,
        'tb' => network != Network.bitcoinMainnet,
        _ => schemeMatchesNetwork(scheme, network),
      };
      if (!agrees) throw 'The link does not match the address network';
      addresses.add((address, network));
    }
    return addresses.firstOrNull ?? (null, null);
  }

  /// Refuses an amount that counts something else than bitcoin.
  static void _checkAsset(String asset, Network? network) {
    if (asset.isEmpty) return;
    final isBitcoin = switch (network) {
      Network.liquidMainnet => asset == AssetConstants.lbtcMainnet,
      Network.liquidTestnet => asset == AssetConstants.lbtcTestnet,
      // Each regtest chain has its own asset, which its caller knows.
      Network.liquidRegtest => true,
      _ => false,
    };
    if (!isBitcoin) throw 'Unsupported asset';
  }

  /// The first invoice, LNURL or Lightning address among [values], or ''.
  static Future<String> _lightning(List<String> values) async {
    for (final value in values) {
      final input = Uri.decodeComponent(value);
      final parsed =
          await Bolt11Parser.tryParse(input) ??
          await LnurlParser.tryParse(input);
      if (parsed case Bolt11(:final invoice)) return invoice;
      if (parsed case Lnurl(:final address)) return address;
    }
    return '';
  }

  /// [data] as the Payjoin library reads it: field names in lowercase, the
  /// endpoint [pj], and the spaces and # of the other values escaped.
  static String _normalized(String data, int query, String pj) {
    if (query < 0) return data;
    final pairs = data.substring(query + 1).split('&').map((pair) {
      final name = pair.split('=').first;
      final key = name.toLowerCase();
      if (pj.isNotEmpty && (key == 'pj' || key == 'req-pj')) {
        return 'pj=${Uri.encodeComponent(pj.replaceAll('%23', '#'))}';
      }
      final value = pair.substring(name.length);
      return '$key${value.replaceAll('+', '%20').replaceAll('#', '%23')}';
    });
    return '${data.substring(0, query)}?${pairs.join('&')}';
  }

  /// The Payjoin library needs the fragment escaped and in capitals. What comes
  /// before it is a URL, whose path keeps its case.
  static String _payjoinEndpoint(String value) {
    final endpoint = Uri.decodeComponent(value).replaceAll('#', '%23');
    final fragment = endpoint.indexOf('%23');
    return fragment < 0
        ? endpoint
        : endpoint.substring(0, fragment) +
              endpoint.substring(fragment).toUpperCase();
  }

  /// Whether the network a URI scheme claims agrees with the network the
  /// address actually belongs to.
  ///
  /// `bitcoin:` is used for every Bitcoin chain by convention, so it only
  /// asserts that the address is a Bitcoin one; the Liquid schemes name their
  /// network and are held to it.
  static bool schemeMatchesNetwork(String scheme, Network network) {
    switch (scheme.toLowerCase()) {
      case 'bitcoin':
        return network.isBitcoin;
      case 'liquid':
      case 'liquidnetwork':
        return network == Network.liquidMainnet;
      case 'liquidtestnet':
        return network == Network.liquidTestnet;
      default:
        return false;
    }
  }

  static Future<Satoshifier?> tryParse(String data) async {
    try {
      return await parse(data);
    } catch (_) {
      return null;
    }
  }
}

extension PayableLink on Bip21 {
  /// What pays a link for wallets without Ark: the link itself when it has an
  /// address, otherwise its Lightning part. Null when it has neither, or when
  /// the link and its invoice ask for different amounts.
  Future<Satoshifier?> payable() async {
    if (address != null) return this;
    final payment = await Satoshifier.tryParse(lightning);
    return switch (payment) {
      Bolt11(sats: final invoiced) when sats != 0 && sats != invoiced => null,
      _ => payment,
    };
  }
}
