import 'network.dart';

/// The regtest services of this build.
///
/// A build without regtest defines uses Bull Bitcoin's regtest. The defines
/// select another one: `BULL_REGTEST_HOST` names a local stack on the fixture
/// ports, and an explicit `BULL_REGTEST_<SERVICE>` URL overrides that service.
/// Without a host, the Electrum, Esplora and Boltz URLs are all required, so
/// two regtest chains are never mixed.
///
/// Explicit endpoints may use `tcp`, `http` or `ws` instead of TLS where
/// supported: the build author explicitly chooses these services.
final class RegtestProfile {
  final String? host;
  final Uri electrumBitcoin;
  final Uri electrumLiquid;
  final Uri esploraBitcoin;
  final Uri esploraLiquid;

  /// The web site of each chain's explorer, or null when this regtest has
  /// none.
  final Uri? explorerBitcoin;
  final Uri? explorerLiquid;

  /// An `http` or `https` API base, normalised to end with `/v2`.
  final Uri boltzApi;

  /// The base to which the client appends `/ws`. Explicit `ws` or `wss`
  /// defines must include that terminal `/ws`; the fixture base has no path.
  final Uri boltzWebSocket;

  /// Null when this regtest has no key server.
  final Uri? recoverBull;
  final bool recoverBullUsesLocalFixture;

  /// The exchange's API, sign-in site and web app, set together. Null when
  /// this regtest has no exchange.
  final ({Uri api, Uri accounts, Uri app})? exchange;

  /// The Silent Payments index, or null when this regtest has none.
  final Uri? blindbit;

  /// The Payjoin directory and its relay, set together. Null on a local
  /// fixture, whose Payjoin servers have a pinned certificate instead.
  final ({Uri directory, Uri relay})? payjoin;

  const RegtestProfile._({
    required this.host,
    required this.electrumBitcoin,
    required this.electrumLiquid,
    required this.esploraBitcoin,
    required this.esploraLiquid,
    required this.explorerBitcoin,
    required this.explorerLiquid,
    required this.boltzApi,
    required this.boltzWebSocket,
    required this.recoverBull,
    required this.recoverBullUsesLocalFixture,
    required this.blindbit,
    required this.payjoin,
    required this.exchange,
  });

  static const _electrumBitcoin = 'BULL_REGTEST_ELECTRUM_BITCOIN';
  static const _electrumLiquid = 'BULL_REGTEST_ELECTRUM_LIQUID';
  static const _esploraBitcoin = 'BULL_REGTEST_ESPLORA_BITCOIN';
  static const _esploraLiquid = 'BULL_REGTEST_ESPLORA_LIQUID';
  static const _explorerBitcoin = 'BULL_REGTEST_EXPLORER_BITCOIN';
  static const _explorerLiquid = 'BULL_REGTEST_EXPLORER_LIQUID';
  static const _boltzApi = 'BULL_REGTEST_BOLTZ_API';
  static const _boltzWs = 'BULL_REGTEST_BOLTZ_WS';
  static const _recoverBull = 'BULL_REGTEST_RECOVERBULL';
  static const _blindbit = 'BULL_REGTEST_BLINDBIT';
  static const _payjoinDirectory = 'BULL_REGTEST_PAYJOIN_DIRECTORY';
  static const _payjoinRelay = 'BULL_REGTEST_PAYJOIN_RELAY';
  static const _exchangeApi = 'BULL_REGTEST_EXCHANGE_API';
  static const _exchangeAccounts = 'BULL_REGTEST_EXCHANGE_ACCOUNTS';
  static const _exchangeApp = 'BULL_REGTEST_EXCHANGE_APP';

  /// Bull Bitcoin's regtest, checked by `make regtest-hosted-check`.
  static const _bullBitcoin = {
    _electrumBitcoin: 'ssl://electrum-btc.regtest.bull-wallet.com:50002',
    _electrumLiquid: 'ssl://electrum-liquid.regtest.bull-wallet.com:50003',
    _esploraBitcoin: 'https://btc.regtest.bull-wallet.com',
    _esploraLiquid: 'https://liquid.regtest.bull-wallet.com',
    _explorerBitcoin: 'https://mempool.regtest.bull-wallet.com',
    _explorerLiquid: 'https://liquid-mempool.regtest.bull-wallet.com',
    _boltzApi: 'https://boltz.regtest.bull-wallet.com/v2',
    _boltzWs: 'wss://boltz.regtest.bull-wallet.com/v2/ws',
    _recoverBull:
        'http://ait7jqiiv2gobns4t7cjg2mlalnsguxhahoeqiezux4ktajbev2uslyd.onion',
    _blindbit: 'https://blindbit.regtest.bull-wallet.com',
    _payjoinDirectory: 'https://payjoin.regtest.bull-wallet.com',
    _payjoinRelay: 'https://payjoin-relay.regtest.bull-wallet.com:8041',
    _exchangeApi: 'https://api.regtest.bull-wallet.com',
    _exchangeAccounts: 'https://accounts.regtest.bull-wallet.com',
    _exchangeApp: 'https://app.regtest.bull-wallet.com',
  };

  /// The services of [_bullBitcoin] behind its shared login.
  static const _behindLogin = [
    _recoverBull,
    _exchangeApi,
    _exchangeAccounts,
    _exchangeApp,
  ];

  static const _buildDefines = {
    _electrumBitcoin: String.fromEnvironment(_electrumBitcoin),
    _electrumLiquid: String.fromEnvironment(_electrumLiquid),
    _esploraBitcoin: String.fromEnvironment(_esploraBitcoin),
    _esploraLiquid: String.fromEnvironment(_esploraLiquid),
    _explorerBitcoin: String.fromEnvironment(_explorerBitcoin),
    _explorerLiquid: String.fromEnvironment(_explorerLiquid),
    _boltzApi: String.fromEnvironment(_boltzApi),
    _boltzWs: String.fromEnvironment(_boltzWs),
    _recoverBull: String.fromEnvironment(_recoverBull),
    _blindbit: String.fromEnvironment(_blindbit),
    _payjoinDirectory: String.fromEnvironment(_payjoinDirectory),
    _payjoinRelay: String.fromEnvironment(_payjoinRelay),
    _exchangeApi: String.fromEnvironment(_exchangeApi),
    _exchangeAccounts: String.fromEnvironment(_exchangeAccounts),
    _exchangeApp: String.fromEnvironment(_exchangeApp),
  };
  static final _whitespace = RegExp(r'\s');
  static final _authority = RegExp(
    r'^[^:]+://(\[[^\]]+\]|[^:/?#@\[\]]+)(?::([^/?#]*))?(?=[/?#]|$)',
  );
  static final _canonicalPort = RegExp(r'^[1-9][0-9]*$');

  bool get usesLocalFixture => host != null;

  /// Whether this regtest asks for Bull Bitcoin's regtest login.
  bool get asksForLogin =>
      [recoverBull, exchange?.api].nonNulls.any(isBehindLogin);

  /// Whether [url] is on a Bull Bitcoin server that takes the regtest login.
  /// The login goes to no other server.
  static bool isBehindLogin(Uri url) => _behindLogin
      .map((name) => Uri.tryParse(_bullBitcoin[name] ?? ''))
      .nonNulls
      .any(
        (server) =>
            url.scheme == server.scheme &&
            url.host == server.host &&
            url.port == server.port &&
            url.userInfo.isEmpty,
      );

  /// Whether this build can offer the regtest runtime: its defines are valid.
  static bool get isConfigured => fromBuildEnvironment() != null;

  /// This build's profile, or null if its defines are invalid.
  static RegtestProfile? fromBuildEnvironment() {
    try {
      return forRegtest();
    } on ArgumentError {
      return null;
    }
  }

  /// Resolves the URL of each service or throws [ArgumentError] on an invalid
  /// or incomplete selection. An explicit [defines] map replaces the
  /// build's service defines and uses the same keys.
  static RegtestProfile? forNetwork(
    NetworkEnv environment, {
    String host = const String.fromEnvironment('BULL_REGTEST_HOST'),
    Map<String, String> defines = _buildDefines,
  }) => environment == NetworkEnv.regtest
      ? forRegtest(host: host, defines: defines)
      : null;

  /// Resolves a regtest profile or throws [ArgumentError].
  static RegtestProfile forRegtest({
    String host = const String.fromEnvironment('BULL_REGTEST_HOST'),
    Map<String, String> defines = _buildDefines,
  }) {
    final local = host.isEmpty ? null : _parseHost(host);
    final selected =
        local == null && defines.values.every((value) => value.isEmpty)
        ? _bullBitcoin
        : defines;

    Uri? find(
      String name,
      Set<String> schemes,
      String scheme,
      int port, {
      String? path,
      String? fixtureHost,
    }) {
      final value = selected[name];
      if (value != null && value.isNotEmpty) {
        final uri = _parseUrl(value, name, schemes);
        if (schemes.contains('tcp') && (!uri.hasPort || uri.path.isNotEmpty)) {
          throw ArgumentError.value(value, name, 'Expected tcp/ssl with port');
        }
        if (name == _boltzWs) {
          if (!uri.path.endsWith('/ws')) {
            throw ArgumentError.value(value, name, 'Expected a /ws path');
          }
          return uri.replace(
            path: uri.path.substring(0, uri.path.length - '/ws'.length),
          );
        }
        if (name == _boltzApi) {
          if (uri.path.isNotEmpty && uri.path != '/' && uri.path != '/v2') {
            throw ArgumentError.value(
              value,
              name,
              'Expected an optional /v2 path',
            );
          }
          return uri.replace(path: '/v2');
        }
        if (name == _recoverBull &&
            uri.scheme == 'http' &&
            !uri.host.endsWith('.onion')) {
          throw ArgumentError.value(value, name, 'HTTP requires an onion host');
        }
        return uri;
      }
      if (local == null) return null;
      return Uri(
        scheme: scheme,
        host: fixtureHost ?? local,
        port: port,
        path: path,
      );
    }

    Uri resolve(
      String name,
      Set<String> schemes,
      String scheme,
      int port, {
      String? path,
    }) =>
        find(name, schemes, scheme, port, path: path) ??
        (throw ArgumentError('Set BULL_REGTEST_HOST or supply $name'));

    const electrum = {'tcp', 'ssl'};
    const http = {'http', 'https'};
    return RegtestProfile._(
      host: local,
      electrumBitcoin: resolve(_electrumBitcoin, electrum, 'tcp', 50000),
      electrumLiquid: resolve(_electrumLiquid, electrum, 'tcp', 50001),
      esploraBitcoin: resolve(_esploraBitcoin, http, 'http', 3000),
      esploraLiquid: resolve(_esploraLiquid, http, 'http', 3001),
      explorerBitcoin: _siteOf(selected, _explorerBitcoin),
      explorerLiquid: _siteOf(selected, _explorerLiquid),
      boltzApi: resolve(_boltzApi, http, 'http', 9001, path: '/v2'),
      boltzWebSocket: resolve(_boltzWs, const {'ws', 'wss'}, 'ws', 9004),
      recoverBull: find(
        _recoverBull,
        http,
        'http',
        3000,
        fixtureHost: 'regtest.recoverbull.onion',
      ),
      recoverBullUsesLocalFixture:
          local != null && defines[_recoverBull]?.isNotEmpty != true,
      blindbit: find(_blindbit, http, 'http', 8000),
      payjoin: _payjoinOf(selected),
      exchange: _exchangeOf(selected),
    );
  }

  static Uri? _siteOf(Map<String, String> defines, String name) =>
      switch (defines[name]) {
        final value? when value.isNotEmpty => _parseUrl(value, name, const {
          'https',
        }),
        _ => null,
      };

  static ({Uri api, Uri accounts, Uri app})? _exchangeOf(
    Map<String, String> defines,
  ) {
    return switch ((
      _siteOf(defines, _exchangeApi),
      _siteOf(defines, _exchangeAccounts),
      _siteOf(defines, _exchangeApp),
    )) {
      (final api?, final accounts?, final app?) => (
        api: api,
        accounts: accounts,
        app: app,
      ),
      (null, null, null) => null,
      _ => throw ArgumentError(
        'Set $_exchangeApi, $_exchangeAccounts and $_exchangeApp together',
      ),
    };
  }

  static ({Uri directory, Uri relay})? _payjoinOf(Map<String, String> defines) {
    return switch ((
      _siteOf(defines, _payjoinDirectory),
      _siteOf(defines, _payjoinRelay),
    )) {
      (final directory?, final relay?) => (directory: directory, relay: relay),
      (null, null) => null,
      _ => throw ArgumentError(
        'Set both $_payjoinDirectory and $_payjoinRelay',
      ),
    };
  }

  static String _parseHost(String host) {
    final address = Uri.tryParse('regtest://$host');
    if (_whitespace.hasMatch(host) ||
        host.contains('@') ||
        host.contains(r'\') ||
        (host.contains(':') && !(host.startsWith('[') && host.endsWith(']'))) ||
        address == null ||
        address.host.isEmpty ||
        address.path.isNotEmpty ||
        address.hasQuery ||
        address.hasFragment) {
      throw ArgumentError.value(host, 'host', 'Expected a host without a port');
    }
    return address.host;
  }

  static Uri _parseUrl(String value, String name, Set<String> schemes) {
    // Uri normalizes some explicit ports and parses others only on access.
    final authority = _authority.firstMatch(value);
    final rawPort = authority?.group(2);
    final port = rawPort == null ? null : int.tryParse(rawPort);
    final uri = Uri.tryParse(value);
    if (_whitespace.hasMatch(value) ||
        authority == null ||
        value.contains(r'\') ||
        uri == null ||
        !schemes.contains(uri.scheme) ||
        uri.host.isEmpty ||
        uri.hasQuery ||
        uri.hasFragment ||
        (rawPort != null &&
            (!_canonicalPort.hasMatch(rawPort) ||
                port == null ||
                port > 65535))) {
      throw ArgumentError.value(
        value,
        name,
        'Expected ${schemes.join('|')} URL',
      );
    }
    return uri;
  }
}
