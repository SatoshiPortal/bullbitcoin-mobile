import 'package:electrum/testing.dart';

import 'electrum_test_database.dart';

import 'package:electrum/electrum.dart';
import 'package:electrum/setup.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';

void main() {
  late ElectrumTestDatabase database;
  late ElectrumServerStorageDatasource datasource;
  late DriftElectrumServerRepository repository;

  setUp(() async {
    database = ElectrumTestDatabase(NativeDatabase.memory());
    datasource = ElectrumServerStorageDatasource(
      sqlite: database,
      regtestProfile: RegtestElectrumProfile(host: '127.0.0.1'),
    );
    repository = DriftElectrumServerRepository(
      electrumServerStorageDatasource: datasource,
    );
  });
  tearDown(() => database.close());

  test(
    'same endpoint is independently stored and deleted on each network',
    () async {
      const url = 'tcp://127.0.0.1:50000';
      const networks = [
        ElectrumServerNetwork.bitcoinMainnet,
        ElectrumServerNetwork.bitcoinTestnet,
        ElectrumServerNetwork.bitcoinRegtest,
      ];
      for (final network in networks) {
        await datasource.store(
          ElectrumServerModel(url: url, network: network, isCustom: true),
        );
      }
      for (final network in networks) {
        final active = await repository.fetchActiveServers(network: network);
        expect(active, isA<Ok>());
        active.fold((servers) {
          expect(servers, hasLength(1));
          expect(servers.single.network, network);
          expect(servers.single.url, url);
        }, (failure) => fail('Unexpected ${failure.runtimeType}'));
      }
      await datasource.deleteServer(
        url,
        network: ElectrumServerNetwork.bitcoinRegtest,
      );
      final restored = await datasource.fetchByUrl(
        url,
        network: ElectrumServerNetwork.bitcoinRegtest,
      );
      expect(restored, isNotNull);
      expect(restored?.url, url);
      expect(restored?.network, ElectrumServerNetwork.bitcoinRegtest);
      expect(restored?.isCustom, isFalse);
      expect(restored?.priority, 0);
      expect(
        await datasource.fetchByUrl(
          url,
          network: ElectrumServerNetwork.bitcoinTestnet,
        ),
        isNotNull,
      );
      expect(
        await datasource.fetchByUrl(
          url,
          network: ElectrumServerNetwork.bitcoinMainnet,
        ),
        isNotNull,
      );
    },
  );

  test('retires only managed Blockstream mainnet endpoints', () async {
    const bitcoin = 'ssl://bitcoin-mainnet.blockstream.info:50002';
    const liquid = 'elements-mainnet.blockstream.info:50002';
    const testnet = 'ssl://bitcoin-testnet.blockstream.info:50002';
    for (final (url, network, custom) in [
      (bitcoin, ElectrumServerNetwork.bitcoinMainnet, false),
      ('blockstream.info:995', ElectrumServerNetwork.liquidMainnet, false),
      (liquid, ElectrumServerNetwork.liquidMainnet, true),
      (testnet, ElectrumServerNetwork.bitcoinTestnet, false),
    ]) {
      await datasource.store(
        ElectrumServerModel(url: url, network: network, isCustom: custom),
      );
    }
    expect(
      (await datasource.fetchAllServers()).map((row) => row.url),
      unorderedEquals([liquid, testnet]),
    );
    final provisioner = ElectrumDefaultsProvisioner(database);
    for (var attempt = 0; attempt < 2; attempt++) {
      expect(
        await provisioner.prepareForegroundStorage(NetworkEnv.mainnet),
        isA<Ok>(),
      );
      expect(
        (await database.select(database.electrumServers).get()).map(
          (row) => row.url,
        ),
        unorderedEquals([liquid, testnet]),
      );
    }
    expect(
      await datasource.deleteServer(
        liquid,
        network: ElectrumServerNetwork.liquidMainnet,
      ),
      isTrue,
    );
    expect(
      (await database.select(database.electrumServers).get()).single.url,
      testnet,
    );
  });

  test('Liquid regtest uses only its own persisted endpoint', () async {
    await datasource.store(
      ElectrumServerModel(
        url: 'tcp://local.example:50001',
        network: ElectrumServerNetwork.liquidRegtest,
        isCustom: true,
      ),
    );
    final result = await repository.fetchActiveServers(
      network: ElectrumServerNetwork.liquidRegtest,
    );
    result.fold((servers) {
      expect(servers.single.url, 'tcp://local.example:50001');
      expect(servers.single.network, ElectrumServerNetwork.liquidRegtest);
    }, (failure) => fail('Unexpected ${failure.runtimeType}'));
  });

  test('primitive mapping never aliases regtest or signet to testnet', () {
    expect(
      ElectrumServerNetwork.fromNetworkEnv(NetworkEnv.regtest, isLiquid: false),
      ElectrumServerNetwork.bitcoinRegtest,
    );
    expect(
      ElectrumServerNetwork.fromNetworkEnv(NetworkEnv.regtest, isLiquid: true),
      ElectrumServerNetwork.liquidRegtest,
    );
    expect(
      () => ElectrumServerNetwork.fromNetworkEnv(
        NetworkEnv.signet,
        isLiquid: false,
      ),
      throwsA(isA<ElectrumUnsupportedNetworkException>()),
    );
  });

  test('persisted network codec is explicit and rejects unknown names', () {
    const names = [
      'bitcoinMainnet',
      'bitcoinTestnet',
      'liquidMainnet',
      'liquidTestnet',
      'bitcoinRegtest',
      'liquidRegtest',
    ];
    expect(
      ElectrumServerNetwork.values.map((network) => network.storageName),
      names,
    );
    for (final network in ElectrumServerNetwork.values) {
      expect(
        ElectrumServerNetwork.fromStorageName(network.storageName),
        network,
      );
    }
    expect(
      () => ElectrumServerNetwork.fromStorageName('signet'),
      throwsFormatException,
    );
  });
}
