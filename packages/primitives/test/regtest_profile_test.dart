import 'dart:convert';
import 'dart:io';

import 'package:primitives/primitives.dart';
import 'package:test/test.dart';

const _explicit = {
  'BULL_REGTEST_ELECTRUM_BITCOIN': 'ssl://electrum.example:443',
  'BULL_REGTEST_ELECTRUM_LIQUID': 'tcp://electrum.example:8443',
  'BULL_REGTEST_ESPLORA_BITCOIN': 'http://esplora.example',
  'BULL_REGTEST_ESPLORA_LIQUID': 'https://liquid.example',
  'BULL_REGTEST_BOLTZ_API': 'http://boltz.example',
  'BULL_REGTEST_BOLTZ_WS': 'ws://boltz.example/v2/ws',
  'BULL_REGTEST_RECOVERBULL': 'http://keyserver.onion',
  'BULL_REGTEST_BLINDBIT': 'https://blindbit.example',
};

/// A regtest may lack these services.
const _optional = {'BULL_REGTEST_RECOVERBULL', 'BULL_REGTEST_BLINDBIT'};

RegtestProfile _profile({
  String host = '',
  Map<String, String> defines = const {},
}) => switch (RegtestProfile.forNetwork(
  NetworkEnv.regtest,
  host: host,
  defines: defines,
)) {
  final profile? => profile,
  null => throw StateError('Expected regtest profile'),
};

List<String?> _urls(RegtestProfile profile) => [
  profile.electrumBitcoin.toString(),
  profile.electrumLiquid.toString(),
  profile.esploraBitcoin.toString(),
  profile.esploraLiquid.toString(),
  profile.boltzApi.toString(),
  profile.boltzWebSocket.toString(),
  profile.recoverBull?.toString(),
  profile.blindbit?.toString(),
];

void main() {
  test('without defines, a build uses the Bull Bitcoin regtest', () {
    for (final profile in [
      _profile(),
      _profile(defines: {for (final key in _explicit.keys) key: ''}),
    ]) {
      expect(profile.host, isNull);
      expect(profile.usesLocalFixture, isFalse);
      expect(profile.recoverBullUsesLocalFixture, isFalse);
      expect(_urls(profile), [
        'ssl://electrum-btc.regtest.bull-wallet.com:50002',
        'ssl://electrum-liquid.regtest.bull-wallet.com:50003',
        'https://btc.regtest.bull-wallet.com',
        'https://liquid.regtest.bull-wallet.com',
        'https://boltz.regtest.bull-wallet.com/v2',
        'wss://boltz.regtest.bull-wallet.com/v2',
        'http://ait7jqiiv2gobns4t7cjg2mlalnsguxhahoeqiezux4ktajbev2uslyd.onion',
        'https://blindbit.regtest.bull-wallet.com',
      ]);
    }
  });

  test('only the built-in key server and exchange take the login', () {
    final server = Uri.parse(
      'http://ait7jqiiv2gobns4t7cjg2mlalnsguxhahoeqiezux4ktajbev2uslyd.onion',
    );
    expect(_profile().asksForLogin, isTrue);
    for (final site in ['api', 'accounts', 'app']) {
      expect(
        RegtestProfile.isBehindLogin(
          Uri.parse('https://$site.regtest.bull-wallet.com'),
        ),
        isTrue,
      );
    }
    expect(_profile(defines: _explicit).asksForLogin, isFalse);
    expect(_profile(host: 'localhost').asksForLogin, isFalse);
    expect(RegtestProfile.isBehindLogin(server), isTrue);
    expect(RegtestProfile.isBehindLogin(server.resolve('/info')), isTrue);
    for (final other in [
      server.replace(scheme: 'https'),
      server.replace(port: 8080),
      server.replace(host: 'www.${server.host}'),
      server.replace(userInfo: 'someone'),
      Uri.parse('https://api.bullbitcoin.com'),
      Uri.parse('https://btc.regtest.bull-wallet.com'),
      Uri.parse('http://api.regtest.bull-wallet.com'),
      Uri.parse('https://api.regtest.bull-wallet.com.example.invalid'),
      Uri(),
    ]) {
      expect(RegtestProfile.isBehindLogin(other), isFalse, reason: '$other');
    }
  });

  test('an exchange needs all three addresses, over HTTPS', () {
    const exchange = {
      'BULL_REGTEST_EXCHANGE_API': 'https://api.example.invalid',
      'BULL_REGTEST_EXCHANGE_ACCOUNTS': 'https://accounts.example.invalid',
      'BULL_REGTEST_EXCHANGE_APP': 'https://app.example.invalid',
    };
    expect(_profile().exchange?.api.host, 'api.regtest.bull-wallet.com');
    expect(_profile(defines: _explicit).exchange, isNull);
    expect(_profile(host: 'localhost').exchange, isNull);
    expect(
      _profile(defines: {..._explicit, ...exchange}).exchange?.app.host,
      'app.example.invalid',
    );
    for (final name in exchange.keys) {
      expect(
        () => _profile(defines: {..._explicit, ...exchange, name: ''}),
        throwsArgumentError,
      );
      expect(
        () => _profile(
          defines: {..._explicit, ...exchange, name: 'http://example.invalid'},
        ),
        throwsArgumentError,
      );
    }
  });

  test('Payjoin needs a directory and a relay, over HTTPS', () {
    const payjoin = {
      'BULL_REGTEST_PAYJOIN_DIRECTORY': 'https://directory.example.invalid',
      'BULL_REGTEST_PAYJOIN_RELAY': 'https://relay.example.invalid:8041',
    };
    expect(
      _profile().payjoin?.directory.host,
      'payjoin.regtest.bull-wallet.com',
    );
    expect(_profile(defines: _explicit).payjoin, isNull);
    expect(_profile(host: 'localhost').payjoin, isNull);
    expect(
      _profile(defines: {..._explicit, ...payjoin}).payjoin?.relay.port,
      8041,
    );
    for (final name in payjoin.keys) {
      expect(
        () => _profile(defines: {..._explicit, ...payjoin, name: ''}),
        throwsArgumentError,
      );
      expect(
        () => _profile(
          defines: {..._explicit, ...payjoin, name: 'http://example.invalid'},
        ),
        throwsArgumentError,
      );
    }
  });

  test('only the built-in regtest has explorers unless they are set', () {
    expect(
      _profile().explorerBitcoin,
      Uri.parse('https://mempool.regtest.bull-wallet.com'),
    );
    expect(
      _profile().explorerLiquid,
      Uri.parse('https://liquid-mempool.regtest.bull-wallet.com'),
    );
    for (final other in [
      _profile(defines: _explicit),
      _profile(host: 'localhost'),
    ]) {
      expect(other.explorerBitcoin, isNull);
      expect(other.explorerLiquid, isNull);
    }
    Uri? withExplorer(String url) =>
        _profile(defines: {..._explicit, 'BULL_REGTEST_EXPLORER_BITCOIN': url})
            .explorerBitcoin;
    expect(
      withExplorer('https://explorer.example.invalid')?.host,
      'explorer.example.invalid',
    );
    expect(
      () => withExplorer('http://explorer.example.invalid'),
      throwsArgumentError,
    );
  });

  test('isConfigured never throws when reading this build', () {
    expect(() => RegtestProfile.isConfigured, returnsNormally);
    if (const bool.fromEnvironment('EXPECT_INVALID_REGTEST_PROFILE')) {
      expect(RegtestProfile.isConfigured, isFalse);
      expect(
        () => RegtestProfile.forNetwork(NetworkEnv.regtest),
        throwsArgumentError,
      );
    }
  });

  test('a host supplies all fixture endpoints, including IPv6', () {
    final profile = _profile(host: 'Regtest.Example');
    expect(profile.host, 'regtest.example');
    expect(profile.usesLocalFixture, isTrue);
    expect(profile.recoverBullUsesLocalFixture, isTrue);
    expect(_urls(profile), [
      'tcp://regtest.example:50000',
      'tcp://regtest.example:50001',
      'http://regtest.example:3000',
      'http://regtest.example:3001',
      'http://regtest.example:9001/v2',
      'ws://regtest.example:9004',
      'http://regtest.recoverbull.onion:3000',
      'http://regtest.example:8000',
    ]);
    final ipv6 = _profile(host: '[::1]');
    expect(ipv6.host, '::1');
    expect(ipv6.electrumBitcoin.toString(), 'tcp://[::1]:50000');
    expect(ipv6.electrumLiquid.toString(), 'tcp://[::1]:50001');
  });

  test('both regtest chains share the captured host', () {
    for (final network in <Network>[
      BitcoinNetwork.regtest,
      LiquidNetwork.regtest,
    ]) {
      expect(
        RegtestProfile.forNetwork(
          network.env,
          host: 'regtest.example',
          defines: const {},
        )?.host,
        'regtest.example',
      );
    }
  });

  test('other environments ignore regtest configuration', () {
    for (final environment in NetworkEnv.values) {
      if (environment == NetworkEnv.regtest) continue;
      expect(
        RegtestProfile.forNetwork(
          environment,
          host: 'local.example',
          defines: _explicit,
        ),
        isNull,
      );
      expect(
        RegtestProfile.forNetwork(
          environment,
          host: 'http://invalid/',
          defines: const {'BULL_REGTEST_ELECTRUM_BITCOIN': 'invalid'},
        ),
        isNull,
      );
    }
  });

  test('explicit URLs configure a profile without a host', () {
    final profile = _profile(defines: _explicit);
    expect(profile.host, isNull);
    expect(profile.usesLocalFixture, isFalse);
    expect(profile.recoverBullUsesLocalFixture, isFalse);
    expect(_urls(profile), [
      'ssl://electrum.example:443',
      'tcp://electrum.example:8443',
      'http://esplora.example',
      'https://liquid.example',
      'http://boltz.example/v2',
      'ws://boltz.example/v2',
      'http://keyserver.onion',
      'https://blindbit.example',
    ]);
  });

  test('each explicit URL wins independently over the host fixture', () {
    final fixture = _profile(host: 'localhost');
    final explicit = _profile(defines: _explicit);
    for (final (index, entry) in _explicit.entries.indexed) {
      final mixed = _profile(
        host: 'localhost',
        defines: {entry.key: entry.value},
      );
      final expected = _urls(fixture)..[index] = _urls(explicit)[index];
      expect(mixed.host, 'localhost');
      expect(mixed.usesLocalFixture, isTrue);
      expect(
        mixed.recoverBullUsesLocalFixture,
        entry.key != 'BULL_REGTEST_RECOVERBULL',
      );
      expect(_urls(mixed), expected);
    }
    expect(
      _urls(_profile(host: 'localhost', defines: _explicit)),
      _urls(explicit),
    );
    expect(
      _urls(
        _profile(
          host: 'localhost',
          defines: const {'BULL_REGTEST_BOLTZ_WS': ''},
        ),
      ),
      _urls(fixture),
    );
  });

  test('a regtest without a key server or Blindbit is complete', () {
    final profile = _profile(
      defines: {..._explicit}..removeWhere((key, _) => _optional.contains(key)),
    );
    expect(profile.recoverBull, isNull);
    expect(profile.recoverBullUsesLocalFixture, isFalse);
    expect(profile.blindbit, isNull);
  });

  test('one explicit URL never completes itself from the built-in regtest', () {
    for (final MapEntry(:key, :value) in _explicit.entries) {
      expect(() => _profile(defines: {key: value}), throwsArgumentError);
    }
  });

  for (final key in _explicit.keys.toSet().difference(_optional)) {
    test('without a host, $key cannot be missing or empty', () {
      expect(
        () => _profile(defines: {..._explicit}..remove(key)),
        throwsArgumentError,
      );
      expect(
        () => _profile(defines: {..._explicit, key: ''}),
        throwsArgumentError,
      );
    });
  }

  for (final host in [
    ' localhost',
    'local host',
    'http://localhost',
    'localhost:80',
    'localhost:',
    r'local\host',
    '127.0.0.1:0',
    'localhost:9001',
    'localhost/',
    'user@localhost',
    '@localhost',
    'localhost?query',
    'localhost#fragment',
    '::1',
  ]) {
    test('refuses invalid host $host even with all overrides', () {
      expect(() => _profile(host: host), throwsArgumentError);
      expect(
        () => _profile(host: host, defines: _explicit),
        throwsArgumentError,
      );
    });
  }

  for (final (service, url) in [
    ('ELECTRUM_BITCOIN', 'http://electrum.example:1'),
    ('ELECTRUM_BITCOIN', 'ssl://electrum.example:0'),
    ('ELECTRUM_BITCOIN', 'tcp://electrum.example:65536'),
    ('ELECTRUM_BITCOIN', 'tcp://h:99999999999999999999'),
    ('ELECTRUM_BITCOIN', 'tcp://h:+1'),
    ('ELECTRUM_BITCOIN', 'tcp://h:01'),
    ('ELECTRUM_LIQUID', 'ssl://electrum.example'),
    ('ELECTRUM_LIQUID', 'ssl://electrum.example:1/x'),
    ('ESPLORA_BITCOIN', 'ftp://esplora.example'),
    ('ESPLORA_BITCOIN', 'https://e .example'),
    ('ESPLORA_BITCOIN', r'http://h\other/path'),
    ('ESPLORA_BITCOIN', 'http://h:99999999999999999999'),
    ('ESPLORA_BITCOIN', 'http://h:'),
    ('ESPLORA_BITCOIN', 'http://h:0'),
    ('ESPLORA_BITCOIN', 'http://h:080'),
    ('ESPLORA_LIQUID', 'https://u@l.example'),
    ('ESPLORA_LIQUID', 'https://@l.example'),
    ('ESPLORA_LIQUID', 'https:///missing-host'),
    ('BOLTZ_API', 'https://boltz.example:99999'),
    ('BOLTZ_API', 'https://boltz.example/v2?x'),
    ('BOLTZ_API', 'https://boltz.example/v2/deeper'),
    ('BOLTZ_WS', 'https://boltz.example/ws'),
    ('BOLTZ_WS', 'wss://boltz.example'),
    ('BOLTZ_WS', 'wss://boltz.example/ws/'),
    ('BOLTZ_WS', 'wss://boltz.example/ws#'),
    ('RECOVERBULL', 'http://keyserver.example'),
    ('BLINDBIT', 'ftp://blindbit.example'),
  ]) {
    test('refuses $service URL $url even with a host fallback', () {
      final key = 'BULL_REGTEST_$service';
      expect(
        () => _profile(defines: {..._explicit, key: url}),
        throwsArgumentError,
      );
      expect(
        () => _profile(host: 'localhost', defines: {key: url}),
        throwsArgumentError,
      );
    });
  }

  test('strips exactly one terminal /ws from explicit Boltz stream paths', () {
    for (final (path, base) in [
      ('/ws', ''),
      ('/v2/ws', '/v2'),
      ('/ws/ws', '/ws'),
    ]) {
      final websocket = _profile(
        host: 'localhost',
        defines: {'BULL_REGTEST_BOLTZ_WS': 'wss://boltz.example$path'},
      ).boltzWebSocket;
      expect(websocket.path, base);
      expect('${websocket.path}/ws', path);
    }
    expect(_profile(host: 'localhost').boltzWebSocket.path, isEmpty);
  });

  test('accepts RecoverBull over HTTPS on clearnet', () {
    final profile = _profile(
      host: 'localhost',
      defines: const {'BULL_REGTEST_RECOVERBULL': 'https://keyserver.example'},
    );
    expect(profile.recoverBull?.host, 'keyserver.example');
    expect(profile.recoverBullUsesLocalFixture, isFalse);
  });

  test('the checked deployment is the built-in one', () {
    const path = 'tools/regtest/hosted.json';
    final fromRoot = File(path);
    final file = fromRoot.existsSync() ? fromRoot : File('../../$path');
    final defines = (jsonDecode(file.readAsStringSync()) as Map)
        .cast<String, String>();
    expect(_urls(_profile(defines: defines)), _urls(_profile()));
  });
}
