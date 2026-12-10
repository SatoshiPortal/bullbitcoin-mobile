import 'package:wallet_import/src/domain/scan_mnemonic_usecase.dart';
import 'package:wallet_import/src/domain/import_failure.dart';

import 'dart:async';
import 'dart:io';

import 'package:bull_logger/bull_logger.dart';

import 'package:preferences/preferences.dart';
import 'package:wallet_import/src/domain/check_wallet_status_usecase.dart';
import 'package:bip39_mnemonic/bip39_mnemonic.dart' as bip39;
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:primitives/primitives.dart' as primitives;
import 'package:primitives/primitives.dart'
    show BitcoinNetwork, BitcoinUnit, Err, Ok, ScriptType;
import 'package:secrets/secrets.dart';
import 'package:secrets/testing.dart';
import 'package:sync/sync.dart' as sync;
import 'package:electrum/electrum.dart';
import 'package:electrum/setup.dart';
import 'package:electrum/testing.dart' show runElectrumFallback;

class _MockSettingsRepository extends Mock implements Preferences {}

class _MockPrescan extends Mock {
  Future<({BigInt satoshis, int transactions})> dryScan({
    required String? externalDescriptor,
    required String? internalDescriptor,
    required BitcoinNetwork? network,
    required ElectrumConnection? electrumServer,
  }) => super.noSuchMethod(
    Invocation.method(#dryScan, [], {
      #externalDescriptor: externalDescriptor,
      #internalDescriptor: internalDescriptor,
      #network: network,
      #electrumServer: electrumServer,
    }),
  ) as Future<({BigInt satoshis, int transactions})>;
}

class _FakeConnection extends ElectrumConnection {
  const _FakeConnection()
    : super(
        url: 'ssl://electrum.example:50002',
        retry: 1,
        timeout: 5,
        stopGap: 20,
        validateDomain: true,
        isCustom: false,
      );
}

class _FakeServersPort implements ElectrumServersPort {
  @override
  Future<bool> hasCustomServers({
    required ElectrumServerNetwork network,
  }) async => false;

  final networks = <ElectrumServerNetwork>[];
  final connection = _FakeConnection();

  @override
  Future<T> runWithFallback<T>({
    required ElectrumServerNetwork network,
    required Future<T> Function(ElectrumConnection connection) operation,
    bool Function(Object error)? isTransient,
  }) {
    networks.add(network);
    return operation(connection);
  }
}

class _TwoServerFallbackPort implements ElectrumServersPort {
  _TwoServerFallbackPort(this.connections);

  final List<ElectrumConnection> connections;

  @override
  Future<bool> hasCustomServers({
    required ElectrumServerNetwork network,
  }) async => false;

  @override
  Future<T> runWithFallback<T>({
    required ElectrumServerNetwork network,
    required Future<T> Function(ElectrumConnection connection) operation,
    bool Function(Object error)? isTransient,
  }) => runElectrumFallback<ElectrumConnection, T>(
    servers: connections,
    urlOf: (c) => c.url,
    isCustomOf: (c) => c.isCustom,
    operation: operation,
    isTransient: isTransient,
  );
}

void main() {
  const words = [
    'abandon', 'abandon', 'abandon', 'abandon', 'abandon', 'abandon', //
    'abandon', 'abandon', 'abandon', 'abandon', 'abandon', 'about',
  ];

  late _MockSettingsRepository settings;
  late _FakeServersPort servers;
  late _MockPrescan wallets;
  late Secrets secrets;
  late FakeSecureStoragePlatform storage;

  CheckWalletStatusUsecase usecase() => CheckWalletStatusUsecase(
    settings,
    servers,
    secrets,
    prescan: wallets.dryScan,
  );

  void environment(Environment environment) =>
      when(() => settings.fetch()).thenAnswer(
        (_) async => Ok(
          SettingsEntity(
            environment: environment,
            bitcoinUnit: BitcoinUnit.sats,
            currencyCode: 'USD',
          ),
        ),
      );

  setUpAll(() {
    registerFallbackValue(_FakeConnection());
    registerFallbackValue(BitcoinNetwork.mainnet);
  });

  late Directory logDirectory;
  tearDown(() async {
    await log.flush();
    await logDirectory.delete(recursive: true);
  });

  setUp(() async {
    logDirectory = await Directory.systemTemp.createTemp('scan-log-');
    log = Logger.replace(directory: logDirectory);
    storage = FakeSecureStoragePlatform()..install();
    secrets = Secrets(
      authority: unlockedSessionAuthority(),
      scratchDirectory: () async => '/tmp',
    );
    settings = _MockSettingsRepository();
    servers = _FakeServersPort();
    wallets = _MockPrescan();
    when(
      () => wallets.dryScan(
        externalDescriptor: any(named: 'externalDescriptor'),
        internalDescriptor: any(named: 'internalDescriptor'),
        network: any(named: 'network'),
        electrumServer: any(named: 'electrumServer'),
      ),
    ).thenAnswer((_) async => (satoshis: BigInt.from(1234), transactions: 2));
  });

  for (final (env, network, legacy) in [
    (
      Environment.mainnet,
      BitcoinNetwork.mainnet,
      ElectrumServerNetwork.bitcoinMainnet,
    ),
    (
      Environment.testnet,
      BitcoinNetwork.testnet,
      ElectrumServerNetwork.bitcoinTestnet,
    ),
  ]) {
    test('$env: scans the public descriptors secrets derives', () async {
      environment(env);

      final scans = await usecase().execute(
        words: words,
        language: bip39.Language.english,
        passphrase: 'TREZOR',
        scriptTypes: {ScriptType.bip49},
      );

      expect(scans.keys, [ScriptType.bip49]);
      expect(await scans[ScriptType.bip49], (
        satoshis: BigInt.from(1234),
        transactions: 2,
      ));
      final expected =
          switch (await secrets.preview.bitcoinDescriptors(
            words: words,
            passphrase: 'TREZOR',
            network: network,
            scriptTypes: {primitives.ScriptType.bip49},
            language: bip39.Language.english,
          )) {
            Ok(:final value) => value[primitives.ScriptType.bip49],
            _ => null,
          } ??
          fail('preview failed');
      verify(
        () => wallets.dryScan(
          externalDescriptor: expected.external,
          internalDescriptor: expected.internal,
          network: network,
          electrumServer: servers.connection,
        ),
      ).called(1);
      expect(servers.networks, [legacy]);
      final messages = (await log.readLogs())
          .map((row) => row.split('\t')[2])
          .toList();
      expect(messages, [
        'Import scan started network=${network.env.name} script=bip49',
        matches(
          '^Import scan finished network=${network.env.name} script=bip49 outcome=history tx_count=2 duration_ms=[0-9]+\$',
        ),
      ]);
      // A scan before import stores nothing.
      expect(storage.entries, isEmpty);
    });
  }

  for (final script in [ScriptType.bip44, ScriptType.bip49]) {
    test(
      'real regtest $script scan preserves unsupported failure without IO',
      () async {
        environment(Environment.regtest);
        final scans = ScanMnemonicUsecase(checkWalletStatus: usecase()).execute(
          words: words,
          language: bip39.Language.english,
          passphrase: '',
          scriptTypes: {script},
        );
        expect(
          await scans[script],
          isA<primitives.Err<Object, ImportMnemonicScanFailure>>().having(
            (result) => result.failure,
            'failure',
            isA<ImportMnemonicScanUnsupportedFailure>(),
          ),
        );
        expect(servers.networks, isEmpty);
        verifyZeroInteractions(wallets);
        expect(storage.entries, isEmpty);
      },
    );
  }

  test('invalid words never reach the wallet package', () async {
    environment(Environment.mainnet);

    await expectLater(
      usecase().execute(
        words: [...words.take(11), 'abandon'],
        language: bip39.Language.english,
        passphrase: '',
        scriptTypes: {ScriptType.bip84},
      ),
      throwsA(
        isA<CheckWalletStatusInvalidMnemonicException>().having(
          (e) => e.message,
          'message',
          isNot(contains('abandon')),
        ),
      ),
    );
    verifyNever(
      () => wallets.dryScan(
        externalDescriptor: any(named: 'externalDescriptor'),
        internalDescriptor: any(named: 'internalDescriptor'),
        network: any(named: 'network'),
        electrumServer: any(named: 'electrumServer'),
      ),
    );
    expect(servers.networks, isEmpty);
  });

  test(
    'derives once and scans each script type with its own descriptors',
    () async {
      environment(Environment.mainnet);
      // The bip49 scan fails; the other two still report.
      when(
        () => wallets.dryScan(
          externalDescriptor: any(
            named: 'externalDescriptor',
            that: startsWith('sh('),
          ),
          internalDescriptor: any(named: 'internalDescriptor'),
          network: any(named: 'network'),
          electrumServer: any(named: 'electrumServer'),
        ),
      ).thenThrow(Exception('unreachable server'));

      final scans = await usecase().execute(
        words: words,
        language: bip39.Language.english,
        passphrase: '',
        scriptTypes: {ScriptType.bip84, ScriptType.bip49, ScriptType.bip44},
      );

      expect(scans.keys, [
        ScriptType.bip84,
        ScriptType.bip49,
        ScriptType.bip44,
      ]);
      expect(await scans[ScriptType.bip84], (
        satoshis: BigInt.from(1234),
        transactions: 2,
      ));
      expect(await scans[ScriptType.bip44], (
        satoshis: BigInt.from(1234),
        transactions: 2,
      ));
      await expectLater(
        scans[ScriptType.bip49],
        throwsA(isA<CheckWalletStatusException>()),
      );

      final expected = switch (await secrets.preview.bitcoinDescriptors(
        words: words,
        network: BitcoinNetwork.mainnet,
        scriptTypes: primitives.ScriptType.values.toSet(),
        language: bip39.Language.english,
      )) {
        Ok(:final value) => value,
        _ => fail('preview failed'),
      };
      for (final pair in expected.values) {
        verify(
          () => wallets.dryScan(
            externalDescriptor: pair.external,
            internalDescriptor: pair.internal,
            network: BitcoinNetwork.mainnet,
            electrumServer: servers.connection,
          ),
        ).called(1);
      }
      expect(
        servers.networks,
        List.filled(3, ElectrumServerNetwork.bitcoinMainnet),
      );
    },
  );
  test('a scan error keeps its type, never its message', () async {
    environment(Environment.mainnet);
    when(
      () => wallets.dryScan(
        externalDescriptor: any(named: 'externalDescriptor'),
        internalDescriptor: any(named: 'internalDescriptor'),
        network: any(named: 'network'),
        electrumServer: any(named: 'electrumServer'),
      ),
    ).thenThrow(StateError('wpkh([73c5da0a/84h/0h/0h]xpub...)'));

    final scans = await usecase().execute(
      words: words,
      language: bip39.Language.english,
      passphrase: '',
      scriptTypes: {ScriptType.bip84},
    );

    await expectLater(
      scans[ScriptType.bip84],
      throwsA(
        isA<CheckWalletStatusException>().having(
          (e) => e.message,
          'message',
          allOf(contains('StateError'), isNot(contains('xpub'))),
        ),
      ),
    );
  });

  test('a scan timeout stays a timeout', () async {
    environment(Environment.mainnet);
    when(
      () => wallets.dryScan(
        externalDescriptor: any(named: 'externalDescriptor'),
        internalDescriptor: any(named: 'internalDescriptor'),
        network: any(named: 'network'),
        electrumServer: any(named: 'electrumServer'),
      ),
    ).thenThrow(TimeoutException('no answer'));

    final scans = await usecase().execute(
      words: words,
      language: bip39.Language.english,
      passphrase: '',
      scriptTypes: {ScriptType.bip84},
    );

    await expectLater(
      scans[ScriptType.bip84],
      throwsA(isA<TimeoutException>()),
    );
    final messages = (await log.readLogs())
        .map((row) => row.split('\t')[2])
        .toList();
    expect(messages, [
      'Import scan started network=mainnet script=bip84',
      matches(
        r'^Import scan failed network=mainnet script=bip84 reason=timeout duration_ms=[0-9]+$',
      ),
    ]);
  });

  test('prescan falls back to second Electrum server when first returns SyncConnectionFailure', () async {
    environment(Environment.mainnet);
    const first = ElectrumConnection(
      url: 'ssl://first.example:50002',
      retry: 1,
      timeout: 5,
      stopGap: 20,
      validateDomain: true,
      isCustom: false,
    );
    const second = ElectrumConnection(
      url: 'ssl://second.example:50002',
      retry: 1,
      timeout: 5,
      stopGap: 20,
      validateDomain: true,
      isCustom: false,
    );
    final attemptedUrls = <String>[];
    final fallbackUsecase = CheckWalletStatusUsecase(
      settings,
      _TwoServerFallbackPort([first, second]),
      secrets,
      prescanWallet:
          ({
            required externalDescriptor,
            required internalDescriptor,
            required network,
            required connection,
          }) async {
            attemptedUrls.add(connection.url);
            if (connection.url == first.url) {
              return const Err(sync.SyncConnectionFailure());
            }
            return Ok((confirmedSat: BigInt.from(4200), transactions: 3));
          },
    );

    final scans = await fallbackUsecase.execute(
      words: words,
      language: bip39.Language.english,
      passphrase: '',
      scriptTypes: {ScriptType.bip84},
    );

    expect(await scans[ScriptType.bip84], (
      satoshis: BigInt.from(4200),
      transactions: 3,
    ));
    expect(attemptedUrls, [first.url, second.url]);
  });
}
