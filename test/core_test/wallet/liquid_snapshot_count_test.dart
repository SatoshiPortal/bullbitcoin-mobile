import 'dart:convert';
import 'dart:io';

import 'package:ark/funding.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';
import 'package:rust_bindings/rust_bindings.dart' show BullSdk;
import 'package:secrets/secrets.dart';
import 'package:secrets/testing.dart' show unlockedSessionAuthority;
import 'package:spend/setup.dart';
import 'package:spend/spend.dart';
import 'package:sync/setup.dart';
import 'package:sync/sync.dart';
import 'package:sync/testing.dart';

import '../../../packages/sync/test/support/native_funding.dart'
    show revisionStorePath;
import '../../../packages/sync/test/support/regtest_wallet.dart'
    show SingleWalletCatalog;
import '../../../packages/sync/test/support/second_revision_connection.dart';

void main() {
  setUpAll(BullSdk.init);
  tearDownAll(BullSdk.dispose);

  test(
    'raw Liquid count survives unknown Labels without admitting candidates',
    () async {
      final root = await Directory.systemTemp.createTemp('liquid-count-');
      addTearDown(() => root.delete(recursive: true));
      final fixture = jsonDecode(
        await File('packages/sync/test/fixtures/retained_liquid_deposit.json')
            .readAsString(),
      ) as Map<String, Object?>;
      final key = WalletKey(
        id: 'liquid-count:regtest',
        network: LiquidNetwork.regtest,
      );
      final descriptor = LiquidWalletDescriptor(
        key: key,
        scriptType: ScriptType.bip84,
        origin: 'fixture',
        combinedCtDescriptor: fixture['descriptor'] as String,
      );
      final freezes = MemoryFreezeStore()..failure = const SyncStorageFailure();
      const connections = NoConnections();
      final runtime = openSync(
        catalog: SingleWalletCatalog(descriptor),
        reserved: const NoReservedAddresses(),
        inputReservations: NoInputReservations(),
        deleteCatalogEntry: (_) => fail('Unexpected deletion'),
        electrum: ElectrumSync(
          connections: connections,
          documentsDirectory: () async => root.path,
          readRevision: (_) => fail('Unexpected synchronization'),
        ),
        documentsDirectory: () async => root.path,
        freezes: freezes,
        connections: connections,
      );
      addTearDown(runtime.close);
      expect(await runtime.initialize(), isA<Ok>());
      final revisions = SecondRevisionConnection(revisionStorePath(root.path));
      addTearDown(revisions.close);
      revisions.begin(key, WriteIntent.sync);
      final update = File(
        '${nativeWalletStoragePath(root.path, key)}/${fixture['path']}',
      );
      await update.parent.create(recursive: true);
      await update.writeAsBytes(base64Decode(fixture['update'] as String));
      revisions.finish(key);

      final spend = Spend.open(
        sync: runtime,
        secrets: Secrets(
          authority: unlockedSessionAuthority(),
          scratchDirectory: () async => root.path,
        ),
        arkFunding: const ArkFundingSigningGuard(authority: null),
        signingPolicy: const UnrestrictedSigningPolicy(),
        catalog: _SpendCatalog(key),
      );
      expect(
        await spend.countLiquidCoins(key.id),
        isA<Ok<int, SpendFailure>>().having(
          (result) => result.value,
          'count',
          1,
        ),
      );
      expect(
        await spend.needsLiquidConsolidation(key.id, highUtxoThreshold: 0),
        isA<Err<bool, SpendFailure>>(),
      );
    },
  );
}

final class _SpendCatalog implements SpendCatalog {
  final WalletKey key;

  const _SpendCatalog(this.key);

  @override
  Future<Result<SpendWallet, SpendFailure>> resolve(String walletId) async =>
      Ok((key: key, signer: null));
}
