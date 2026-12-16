import 'dart:io';

import 'package:apocalypse/apocalypse.dart';
import 'package:bull_tor/tor.dart';
import 'package:drift/native.dart';
import 'package:electrum/electrum.dart';
import 'package:electrum/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mempool/mempool.dart';
import 'package:mocktail/mocktail.dart';
import 'package:network/network.dart';
import 'package:preferences/preferences.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/secrets.dart';
import 'package:silent/silent.dart';

import '../packages/electrum/test/electrum_test_database.dart';

final class _Tor extends Mock implements Tor {}

final class _Embedded extends Mock implements EmbeddedTor {}

final class _Preferences extends Mock implements Preferences {}

final class _Mempool extends Mock implements Mempool {}

final class _Inventory extends Mock implements WalletInventory {}

final class _Silent extends Mock implements Silent {}

final class _Apocalypse extends Mock implements Apocalypse {}

void main() {
  test('failed onion replacement cannot survive use-default and reopening', () async {
    final directory = await Directory.systemTemp.createTemp('onion-replace-');
    addTearDown(() => directory.delete(recursive: true));
    final file = File('${directory.path}/electrum.sqlite');
    final database = ElectrumTestDatabase(NativeDatabase(file));
    const network = ElectrumServerNetwork.bitcoinMainnet;
    const old = (url: 'old.onion:50001', enableSsl: false);
    const replacement = (url: 'new.onion:50001', enableSsl: false);
    const defaultUrl = 'ssl://default.example:50002';
    await database.customStatement(
      "INSERT INTO electrum_servers (url, network, priority, is_custom) "
      "VALUES ('$defaultUrl', 'bitcoinMainnet', 0, 0)",
    );
    final embedded = _Embedded();
    final tor = _Tor();
    when(() => tor.embedded).thenReturn(embedded);
    when(() => embedded.states).thenAnswer((_) => const Stream.empty());
    when(embedded.ensureReady).thenAnswer(
      (_) async => const TorUnavailable(
        source: TorSource.embedded,
        failure: TorBootstrapTimeoutFailure(),
      ),
    );
    final preferences = _Preferences();
    when(preferences.readActiveEnvironment)
        .thenAnswer((_) async => const Ok(Environment.mainnet));
    final services = GetIt.asNewInstance()
      ..registerSingleton<Tor>(tor)
      ..registerSingleton<Mempool>(_Mempool())
      ..registerSingleton<Electrum>(
        createElectrumForTesting(
          database: database,
          readPreferences: () =>
              throw StateError('No probe needed for this test'),
          tor: () => tor,
        ),
      );
    addTearDown(services.reset);
    NetworkFeature.mount(
      services: services,
      preferences: preferences,
      inventory: _Inventory(),
      readBackup: (_) async => const Ok(null),
      silent: _Silent(),
      apocalypse: _Apocalypse(),
    );
    final opened = await services<NetworkPrivacy>().prepareOnionSetup(
      electrum: old,
      mempool: null,
      savePending: (_, _) async => true,
    );
    final setup = opened.fold((value) => value, (_) => null);
    if (setup == null) fail('Could not prepare onion setup');
    try {
      await setup.start(after: Future.value());
      await database.customStatement(
        "CREATE TRIGGER reject_onion_delete BEFORE DELETE ON electrum_servers "
        "WHEN OLD.url = 'tcp://old.onion:50001' "
        "BEGIN SELECT RAISE(ABORT, 'fixture refusal'); END",
      );
      expect(await setup.edit(OnionService.electrum, replacement), isFalse);
      await database.customStatement('DROP TRIGGER reject_onion_delete');
      expect(await setup.useDefault(OnionService.electrum), isTrue);
    } finally {
      await setup.close();
      await database.close();
    }
    final reopened = ElectrumTestDatabase(NativeDatabase(file));
    addTearDown(reopened.close);
    final repository = DriftElectrumServerRepository(
      electrumServerStorageDatasource: ElectrumServerStorageDatasource(
        sqlite: reopened,
      ),
    );
    final active = await repository.fetchActiveServers(network: network);
    expect(
      active.fold((list) => list.map((server) => server.url), (_) => null),
      [defaultUrl],
    );
  });
}
