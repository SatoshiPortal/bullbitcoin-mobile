import 'package:electrum/testing.dart';
import 'package:drift/native.dart';
import 'package:electrum/electrum.dart';
import 'package:electrum/setup.dart' show ElectrumSetup;
import 'package:electrum/src/domain/electrum_default_endpoints.dart';
import 'package:electrum/storage.dart'
    show ElectrumServerRow, ElectrumSettingsRow;
import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';

import 'electrum_test_database.dart';

void main() {
  const network = ElectrumServerNetwork.bitcoinMainnet;
  late ElectrumTestDatabase database;
  late ElectrumServers servers;

  setUp(() {
    database = ElectrumTestDatabase(NativeDatabase.memory());
    addTearDown(database.close);
    servers = createElectrumForTesting(
      database: database,
      readPreferences: () => throw StateError('Unexpected preferences read'),
      tor: () => throw StateError('Unexpected Tor access'),
    ).servers;
  });

  test(
    'direct fee admission reads local proxy and active onion settings',
    () async {
      var externalProxy = false;
      final electrum = createElectrumForTesting(
        database: database,
        readPreferences: () async => Ok((
          isSuperuser: false,
          isDevModeEnabled: false,
          useTorProxy: externalProxy,
          torProxyPort: 9050,
        )),
        tor: () => fail('A local admission check must not open Tor'),
      );
      const bitcoin = BitcoinNetwork.mainnet;
      Future<void> storeOptions({String? socks5}) async {
        expect(
          await electrum.servers.options.store(
            ElectrumOptions(
              stopGap: 20,
              timeout: 5,
              retry: 5,
              validateDomain: true,
              network: network,
              socks5: socks5,
            ),
          ),
          isA<Ok>(),
        );
      }

      expect(await electrum.allowsDirectFees(bitcoin), isFalse);
      await database
          .into(database.electrumSettings)
          .insert(
            const ElectrumSettingsRow(
              network: network,
              validateDomain: true,
              stopGap: 20,
              timeout: 5,
              retry: 5,
            ),
          );
      await database
          .into(database.electrumServers)
          .insert(
            ElectrumServerRow(
              url: 'ssl://electrum.example:50002',
              network: network.storageName,
              priority: 0,
              isCustom: false,
            ),
          );
      expect(await electrum.allowsDirectFees(bitcoin), isTrue);
      externalProxy = true;
      expect(await electrum.allowsDirectFees(bitcoin), isFalse);
      externalProxy = false;
      await storeOptions(socks5: '127.0.0.1:9050');
      expect(await electrum.allowsDirectFees(bitcoin), isFalse);
      await storeOptions();
      expect(
        await electrum.servers.stageOnion(
          'private.onion:50001',
          network: network,
          enableSsl: false,
        ),
        isA<Ok>(),
      );
      expect(await electrum.allowsDirectFees(bitcoin), isFalse);
    },
  );

  test(
    'staging an onion excludes the default before Tor or a probe runs',
    () async {
      final defaultRow = ElectrumServerRow(
        url: ElectrumDefaultEndpoints.fulcrumElectrumUrl,
        network: network.storageName,
        priority: 0,
        isCustom: false,
      );
      await database.into(database.electrumServers).insert(defaultRow);
      final repository = DriftElectrumServerRepository(
        electrumServerStorageDatasource: ElectrumServerStorageDatasource(
          sqlite: database,
        ),
      );
      Future<List<String>> active() async =>
          (await repository.fetchActiveServers(network: network)).fold(
            (value) => value.map((endpoint) => endpoint.url).toList(),
            (_) => fail('Could not read active Electrum servers'),
          );
      expect(await active(), [defaultRow.url]);
      expect(
        await servers.stageOnion(
          'private.onion:50001',
          network: network,
          enableSsl: false,
        ),
        isA<Ok>(),
      );
      expect(await active(), ['tcp://private.onion:50001']);
      expect(
        await servers.trash('tcp://private.onion:50001', network: network),
        isA<Ok>(),
      );
      expect(await active(), [defaultRow.url]);
    },
  );

  for (final (address, priority) in [
    ('bad', 0),
    ('host:0', 0),
    ('host:65536', 0),
    ('host:50002', -1),
  ]) {
    test('store rejects $address with priority $priority', () async {
      final result = await servers.store(
        address,
        network: network,
        priority: priority,
        enableSsl: true,
      );

      expect(
        result,
        isA<Err<ElectrumEndpoint, ElectrumFailure>>().having(
          (result) => result.failure,
          'failure',
          isA<ElectrumInvalidEndpointFailure>(),
        ),
      );
      expect(await database.select(database.electrumServers).get(), isEmpty);
    });
  }

  test('trash preserves a default endpoint and its stored priority', () async {
    final defaultRow = ElectrumServerRow(
      url: ElectrumDefaultEndpoints.fulcrumElectrumUrl,
      network: network.storageName,
      priority: 7,
      isCustom: false,
    );
    await database.into(database.electrumServers).insert(defaultRow);

    expect(
      await servers.trash(defaultRow.url, network: network),
      isA<Ok<void, ElectrumFailure>>(),
    );
    expect(await database.select(database.electrumServers).get(), [defaultRow]);
  });
}
