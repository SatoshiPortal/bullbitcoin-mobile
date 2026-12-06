import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';
import 'package:rust_bindings/lwk.dart' as lwk;
import 'package:rust_bindings/rust_bindings.dart';
import 'package:sync/src/data/datasources/revision_store_datasource.dart';
import 'package:sync/src/data/native_store_paths.dart';
import 'package:sync/src/data/sqlite_wallet_revision_reader.dart';
import 'package:sync/src/data/write/native_wallet_writer_repository.dart';
import 'package:sync/sync.dart';

import 'support/connections.dart';
import 'support/liquid_electrum_fixture.dart';
import 'support/regtest_wallet.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(BullSdk.init);
  tearDownAll(BullSdk.dispose);

  for (final missing in [false, true]) {
    test(
      'a failed Liquid cache open marks the existing revision stale (missing=$missing)',
      () async {
        final root = await Directory.systemTemp.createTemp(
          'liquid-open-failure-',
        );
        addTearDown(() => root.delete(recursive: true));
        final fixture = await LiquidElectrumFixture.start();
        addTearDown(fixture.close);
        final native = await lwk.Descriptor.newConfidentialFromSeed(
          network: lwk.LiquidNetwork.regtest,
          seed: List<int>.filled(64, 0),
        );
        final descriptor = LiquidWalletDescriptor(
          key: WalletKey(
            id: 'open-failure:regtest',
            network: LiquidNetwork.regtest,
          ),
          scriptType: ScriptType.bip84,
          origin: 'synthetic-bip84',
          combinedCtDescriptor: native.ctDescriptor,
        );
        final revisions = RevisionStoreDatasource.openForeground(
          revisionStorePath(root.path),
        );
        addTearDown(revisions.close);
        final reader = SqliteWalletRevisionReader(revisions);
        addTearDown(reader.close);
        final writer = NativeWalletWriterRepository(
          documentsDirectory: root.path,
          revisions: revisions,
          reader: reader,
          catalog: SingleWalletCatalog(descriptor),
          reservedAddresses: NoReservedAddresses(),
        );
        final sync = foregroundSync(root.path, fixture);
        expect(
          await writer.create(descriptor.key, expectedGeneration: 0),
          isA<Ok>(),
        );
        expect(await sync.execute(descriptor), isA<Ok>());
        final before =
            revisions.record(descriptor.key) ?? fail('missing revision');
        expect(before.state.syncFailed, isFalse);
        final relativeCache =
            before.liquidCachePath ?? fail('missing cache path');
        final nativeRoot = nativeWalletStoragePath(root.path, descriptor.key);
        final cache = '$nativeRoot/$relativeCache';
        final scans = fixture.histories.length;

        // Keep the installed wallet root and revision so the worker reaches
        // LWK openExisting. Only the canonical cache is missing or malformed.
        Directory(cache).renameSync('$cache.saved');
        const blocked = 'not a Liquid cache directory';
        if (!missing) File(cache).writeAsStringSync(blocked);
        expect(
          await sync.execute(descriptor),
          isA<Err<SyncCompletion, SyncFailure>>().having(
            (result) => result.failure,
            'failure',
            missing ? isA<SyncNotFoundFailure>() : isA<SyncStorageFailure>(),
          ),
        );
        final failed = revisions.record(descriptor.key);
        expect(failed?.state.stamp, before.state.stamp);
        expect(failed?.state.lifecycle, WalletLifecycle.active);
        expect(failed?.state.syncFailed, isTrue);
        expect(failed?.intent, isNull);
        expect(failed?.needsSync, isFalse);
        expect(failed?.liquidCachePath, relativeCache);
        expect(fixture.histories.length, scans);
        if (missing) {
          expect(
            FileSystemEntity.typeSync(cache),
            FileSystemEntityType.notFound,
          );
        } else {
          expect(File(cache).readAsStringSync(), blocked);
        }
      },
    );
  }
}
