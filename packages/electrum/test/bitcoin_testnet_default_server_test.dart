import 'dart:io';

import 'package:electrum/setup.dart';
import 'package:electrum/src/data/electrum_store.dart';
import 'package:electrum/src/domain/electrum_server.dart';
import 'package:electrum/src/domain/electrum_server_network.dart';
import 'package:electrum/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legacy_storage/coordination.dart';
import 'package:legacy_storage/legacy_storage.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/secrets.dart';
import 'package:secrets/testing.dart';

void main() {
  const shrincsnetUrl = 'ssl://hashcover.space:50002';
  const liquidTestnetUrl = 'elements-testnet.blockstream.info:50002';

  late Directory directory;
  late DatabaseKeys keys;
  late NativeFileGate gate;
  late ExclusiveAdmission admission;
  late PreparedOwner owner;
  late ElectrumStore store;
  late DriftElectrumServerRepository repository;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('electrum-testnet-');
    FakeSecureStoragePlatform().install();
    keys = Secrets(
      authority: unlockedSessionAuthority(),
      scratchDirectory: () async => directory.path,
    ).databaseKeys(module: 'electrum');
    gate = NativeFileGate(File('${directory.path}/gate'));
    admission = await gate.acquire(
      exclusive: true,
      timeout: Duration.zero,
    ) as ExclusiveAdmission;
    final participant = createElectrumImportForTesting(
      file: File('${directory.path}/electrum.sqlite'),
      keys: keys,
      checkpoint: null,
    );
    final prepared = await participant.prepare(admission, OwnerOrigin.legacy);
    owner = (prepared as Ok<PreparedOwner, LegacyImportFailure>).value;
    expect(await owner.initializeFresh(), isA<Ok>());
    expect(await owner.close(), isA<Ok>());

    final opened = await ElectrumStore.open(
      File('${directory.path}/electrum.sqlite'),
      admission,
      existing: true,
      testingKeys: keys,
    );
    store = (opened as Ok<ElectrumStore, DatabaseOpenFailure>).value;
    repository = DriftElectrumServerRepository(
      electrumServerStorageDatasource: ElectrumServerStorageDatasource(
        sqlite: store.database,
      ),
    );
  });

  tearDown(() async {
    await store.handle.close();
    await admission.close();
    if (directory.existsSync()) {
      directory.deleteSync(recursive: true);
    }
  });

  test('pins SHRINCSnet as the sole Bitcoin testnet default endpoint', () {
    expect(ElectrumDefaultEndpoints.publicElectrumTestUrl, shrincsnetUrl);
    expect(
      ElectrumDefaultEndpoints.publicliquidElectrumTestUrlPath,
      liquidTestnetUrl,
    );
  });

  test('fresh install seeds SHRINCSnet on Bitcoin testnet and leaves Liquid testnet intact', () async {
    final btcDefaults = await repository.fetchDefaultServers(
      network: ElectrumServerNetwork.bitcoinTestnet,
    );
    expect(
      (btcDefaults as Ok<List<ElectrumServer>, dynamic>).value
          .map((s) => s.url)
          .toList(),
      [shrincsnetUrl],
    );

    final btcActive = await repository.fetchActiveServers(
      network: ElectrumServerNetwork.bitcoinTestnet,
    );
    expect(
      (btcActive as Ok<List<ElectrumServer>, dynamic>).value
          .map((s) => s.url)
          .toList(),
      [shrincsnetUrl],
    );

    final liquidDefaults = await repository.fetchDefaultServers(
      network: ElectrumServerNetwork.liquidTestnet,
    );
    expect(
      (liquidDefaults as Ok<List<ElectrumServer>, dynamic>).value
          .map((s) => s.url)
          .toList(),
      [liquidTestnetUrl],
    );
  });

  test(
    'keeps a user custom server on Bitcoin testnet ahead of default',
    () async {
      const customUrl = 'ssl://custom-testnet.invalid:50002';
      final custom = ElectrumServer.existing(
        url: customUrl,
        network: ElectrumServerNetwork.bitcoinTestnet,
        isCustom: true,
        priority: 0,
      );
      expect(await repository.save(custom), isA<Ok>());

      final active = await repository.fetchActiveServers(
        network: ElectrumServerNetwork.bitcoinTestnet,
      );
      final servers = (active as Ok<List<ElectrumServer>, dynamic>).value;
      expect(servers.map((s) => s.url).toList(), [customUrl]);
      expect(servers.single.isCustom, isTrue);

      expect(
        await repository.delete(
          url: customUrl,
          network: ElectrumServerNetwork.bitcoinTestnet,
        ),
        isA<Ok>(),
      );
      final afterDelete = await repository.fetchActiveServers(
        network: ElectrumServerNetwork.bitcoinTestnet,
      );
      expect(
        (afterDelete as Ok<List<ElectrumServer>, dynamic>).value
            .map((s) => s.url)
            .toList(),
        [shrincsnetUrl],
      );
    },
  );
}
