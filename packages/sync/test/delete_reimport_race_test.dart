import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';
import 'package:rust_bindings/bdk.dart' as bdk;
import 'package:rust_bindings/rust_bindings.dart' show BullSdk;
import 'package:sync/diagnostics.dart';
import 'package:sync/protocol.dart';
import 'package:sync/setup.dart';
import 'package:sync/src/data/datasources/revision_store_datasource.dart';
import 'package:sync/src/data/native_store_paths.dart';
import 'package:sync/src/data/sqlite_wallet_revision_reader.dart';
import 'package:sync/src/data/write/datasources/bdk_wallet_store_datasource.dart';
import 'package:sync/src/data/write/native_wallet_writer_repository.dart';
import 'package:sync/src/data/write/native_write_session.dart';
import 'package:sync/src/data/write/sync/bitcoin_sync_pass.dart';
import 'package:sync/src/data/write/sync/prepared_sync_pass.dart';
import 'package:sync/src/data/write/sync/sync_pass.dart';
import 'package:sync/src/data/write/writer_session.dart';
import 'package:sync/src/data/write/writer_sync_operation.dart';
import 'package:sync/src/domain/wallet_revision.dart'
    show internalWalletRevisionNumbers;
import 'package:sync/sync.dart';
import 'package:sync/testing.dart'
    show MemoryFreezeStore, openForegroundSyncForTesting;

import 'support/connections.dart';
import 'support/electrum_fixture.dart';
import 'support/native_spend_fixture.dart';
import 'support/regtest_wallet.dart';

const _recipient = 'tb1qw508d6qejxtdg4y5r3zarvary0c5xw7kxpjzsx';

String _hex(List<int> bytes) =>
    bytes.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(BullSdk.init);

  late Directory dir;
  late BitcoinWalletDescriptor descriptor;

  T ok<T>(Result<T, SyncFailure> result) => switch (result) {
    Ok(:final value) => value,
    Err(:final failure) => fail('Unexpected ${failure.logCode}'),
  };

  SyncFailure err<T>(Result<T, SyncFailure> result) => switch (result) {
    Ok() => fail('Expected failure'),
    Err(:final failure) => failure,
  };

  setUp(() {
    dir = Directory.systemTemp.createTempSync('delete-reimport-race-');
    final vector = regtestDescriptor();
    descriptor = BitcoinWalletDescriptor(
      key: WalletKey(
        id: 'published-vector:testnet',
        network: BitcoinNetwork.testnet,
      ),
      scriptType: vector.scriptType,
      origin: vector.origin,
      externalDescriptor: vector.externalDescriptor,
      internalDescriptor: vector.internalDescriptor,
    );
  });

  tearDown(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  test('WriterSession.delete persists tombstone before native unlink and markNeedsSync ignores deleted wallet', () async {
    final revisions = RevisionStoreDatasource.openForeground(
      revisionStorePath(dir.path),
    );
    addTearDown(revisions.close);
    final reader = SqliteWalletRevisionReader(revisions);
    addTearDown(reader.close);

    final events = <String>[];
    final spySessions = _SpyDeleteSessions(
      SdkWriteSessions(dir.path),
      onDelete: (key) {
        final rec = revisions.record(key);
        final gen = rec == null
            ? null
            : internalWalletRevisionNumbers(rec.state.stamp).generation;
        events.add(
          'delete_called:${rec?.state.lifecycle.name}:${rec?.intent?.name}:$gen',
        );
      },
    );
    final session = WriterSession.app(
      documentsDirectory: dir.path,
      revisions: revisions,
      reader: reader,
      sessions: spySessions,
      catalog: SingleWalletCatalog(descriptor),
    );

    final created = ok(await session.create(descriptor.key));
    final gen1 = internalWalletRevisionNumbers(created.revision).generation;
    expect(
      revisions.record(descriptor.key)?.state.lifecycle,
      WalletLifecycle.active,
    );

    final deleted = ok(await session.delete(descriptor.key));
    expect(events, ['delete_called:deleted:delete:${gen1 + 1}']);
    expect(
      internalWalletRevisionNumbers(deleted.revision).generation,
      gen1 + 1,
    );
    expect(
      revisions.record(descriptor.key)?.state.lifecycle,
      WalletLifecycle.deleted,
    );
    expect(revisions.record(descriptor.key)?.intent, isNull);

    // markNeedsSync must never reactivate a deleted wallet because of
    // `AND intent = 'broadcast'`.
    revisions.markNeedsSync(descriptor.key);
    final afterMark = revisions.record(descriptor.key);
    expect(afterMark?.state.lifecycle, WalletLifecycle.deleted);
    expect(afterMark?.needsSync, isFalse);

    // Re-importing increments generation monotonically past the tombstone.
    final reimported = ok(await session.create(descriptor.key));
    expect(
      internalWalletRevisionNumbers(reimported.revision).generation,
      gen1 + 2,
    );
    expect(
      revisions.record(descriptor.key)?.state.lifecycle,
      WalletLifecycle.active,
    );
  });

  test('create(existingOnly: true) refuses deleted tombstone without altering it across reconcile and reimport', () async {
    final revisions = RevisionStoreDatasource.openForeground(
      revisionStorePath(dir.path),
    );
    addTearDown(revisions.close);
    final reader = SqliteWalletRevisionReader(revisions);
    addTearDown(reader.close);

    final session = WriterSession.app(
      documentsDirectory: dir.path,
      revisions: revisions,
      reader: reader,
      sessions: SdkWriteSessions(dir.path),
      catalog: SingleWalletCatalog(descriptor),
    );

    final created = ok(await session.create(descriptor.key));
    final gen1 = internalWalletRevisionNumbers(created.revision).generation;

    final deleted = ok(await session.delete(descriptor.key));
    final deletedGen = internalWalletRevisionNumbers(deleted.revision)
        .generation;
    expect(deletedGen, gen1 + 1);
    expect(
      revisions.record(descriptor.key)?.state.lifecycle,
      WalletLifecycle.deleted,
    );

    expect(
      err(await session.create(descriptor.key, existingOnly: true)),
      isA<SyncNotFoundFailure>(),
    );
    final afterFirstAdopt = revisions.record(descriptor.key);
    if (afterFirstAdopt == null) fail('Expected deleted tombstone record');
    expect(afterFirstAdopt.state.lifecycle, WalletLifecycle.deleted);
    expect(afterFirstAdopt.intent, isNull);
    expect(afterFirstAdopt.state.stamp, deleted.revision);
    expect(
      internalWalletRevisionNumbers(afterFirstAdopt.state.stamp).generation,
      deletedGen,
    );

    // Simulate restart/reconcile with a fresh session and existingOnly: true.
    await reader.close();
    revisions.close();
    final reopenedRevisions = RevisionStoreDatasource.openForeground(
      revisionStorePath(dir.path),
    );
    addTearDown(reopenedRevisions.close);
    final reopenedReader = SqliteWalletRevisionReader(reopenedRevisions);
    addTearDown(reopenedReader.close);
    final reopenedSession = WriterSession.app(
      documentsDirectory: dir.path,
      revisions: reopenedRevisions,
      reader: reopenedReader,
      sessions: SdkWriteSessions(dir.path),
      catalog: SingleWalletCatalog(descriptor),
    );

    expect(
      err(await reopenedSession.create(descriptor.key, existingOnly: true)),
      isA<SyncNotFoundFailure>(),
    );
    final afterRestartAdopt = reopenedRevisions.record(descriptor.key);
    if (afterRestartAdopt == null) {
      fail('Expected deleted tombstone after restart');
    }
    expect(afterRestartAdopt.state.lifecycle, WalletLifecycle.deleted);
    expect(afterRestartAdopt.intent, isNull);
    expect(afterRestartAdopt.state.stamp, deleted.revision);

    // Re-import (existingOnly: false) succeeds with a strictly higher
    // generation and a distinct lifecycle token.
    final reimported = ok(await reopenedSession.create(descriptor.key));
    final reimportedGen = internalWalletRevisionNumbers(reimported.revision)
        .generation;
    expect(reimportedGen, greaterThan(deletedGen));
    expect(reimported.revision.sameLifecycle(created.revision), isFalse);
    expect(reimported.revision.sameLifecycle(deleted.revision), isFalse);
    expect(
      reopenedRevisions.record(descriptor.key)?.state.lifecycle,
      WalletLifecycle.active,
    );
  });

  test('delete waits for held WriterLock then writes tombstone before unlinking native files', () async {
    final revisions = RevisionStoreDatasource.openForeground(
      revisionStorePath(dir.path),
    );
    addTearDown(revisions.close);
    final reader = SqliteWalletRevisionReader(revisions);
    addTearDown(reader.close);

    final events = <String>[];
    final nativePath = nativeWalletStoragePath(dir.path, descriptor.key);
    final spySessions = _SpyDeleteSessions(
      SdkWriteSessions(dir.path),
      onDelete: (key) {
        final rec = revisions.record(key);
        final gen = rec == null
            ? null
            : internalWalletRevisionNumbers(rec.state.stamp).generation;
        final nativeStillExists =
            FileSystemEntity.typeSync(nativePath) !=
            FileSystemEntityType.notFound;
        events.add(
          'delete_called:${rec?.state.lifecycle.name}:${rec?.intent?.name}:$gen:exists=$nativeStillExists',
        );
      },
    );
    final session = WriterSession.app(
      documentsDirectory: dir.path,
      revisions: revisions,
      reader: reader,
      sessions: spySessions,
      catalog: SingleWalletCatalog(descriptor),
    );

    final created = ok(await session.create(descriptor.key));
    final gen1 = internalWalletRevisionNumbers(created.revision).generation;
    expect(
      FileSystemEntity.typeSync(nativePath),
      isNot(FileSystemEntityType.notFound),
    );

    final pausedSync = _PausedSyncOperation();
    final syncing = session.sync(descriptor.key, operation: pausedSync);
    await pausedSync.entered.future;

    var deleteSettled = false;
    final deleting = session.delete(descriptor.key).then((result) {
      deleteSettled = true;
      return result;
    });
    await Future<void>.delayed(const Duration(milliseconds: 50));

    // Delete must block on the held WriterLock without touching the tombstone or files.
    expect(deleteSettled, isFalse);
    expect(events, isEmpty);
    expect(
      revisions.record(descriptor.key)?.state.lifecycle,
      WalletLifecycle.pendingWrite,
    );
    expect(
      FileSystemEntity.typeSync(nativePath),
      isNot(FileSystemEntityType.notFound),
    );

    pausedSync.release.complete();
    ok(await syncing);
    final deleted = ok(await deleting);

    expect(deleteSettled, isTrue);
    expect(events, ['delete_called:deleted:delete:${gen1 + 1}:exists=true']);
    expect(
      internalWalletRevisionNumbers(deleted.revision).generation,
      gen1 + 1,
    );
    expect(
      revisions.record(descriptor.key)?.state.lifecycle,
      WalletLifecycle.deleted,
    );
    expect(revisions.record(descriptor.key)?.intent, isNull);
    expect(
      FileSystemEntity.typeSync(nativePath),
      FileSystemEntityType.notFound,
    );
  });

  test('stale Wallet handle, PreparedSyncPass, UnsignedSpend, SignedSpend, and WalletRevision fail after delete + reimport', () async {
    final key = descriptor.key;
    final freezes = MemoryFreezeStore();
    final connections = FixtureConnections(const []);
    final stores = openForeground(
      documentsDirectory: dir.path,
      catalog: SingleWalletCatalog(descriptor),
      reservedAddresses: NoReservedAddresses(),
      freezes: freezes,
      inputReservations: NoInputReservations(),
      connections: connections,
      spendSessions: VerifiedSpendSessions(dir.path),
      spendTransport: (_, _) async => Ok('a' * 64),
    );
    addTearDown(stores.close);

    ok(await stores.writer.create(key));

    // Fund BDK directly and sync via ElectrumFixture so we can build a
    // real spend and capture a detached PreparedSyncPass.
    final store = BdkWalletStoreDatasource.load(
      nativeWalletStoragePath(dir.path, key),
      descriptor,
    );
    final scripts = <String, String>{};
    try {
      for (var i = 0; i < 6; i++) {
        final ext = store.wallet.peekAddress(
          keychain: bdk.KeychainKind.external_,
          index: i,
        );
        final extScript = ext.address.scriptPubkey();
        scripts['ext$i'] = _hex(extScript.toBytes());
        extScript.dispose();
        ext.address.dispose();
      }
      for (var i = 0; i < 3; i++) {
        final internal = store.wallet.peekAddress(
          keychain: bdk.KeychainKind.internal,
          index: i,
        );
        final intScript = internal.address.scriptPubkey();
        scripts['int$i'] = _hex(intScript.toBytes());
        intScript.dispose();
        internal.address.dispose();
      }
    } finally {
      store.close();
    }
    final fixture = await ElectrumFixture.start(scripts);
    addTearDown(fixture.close);
    await fixture.load('confirmed-coins', 1);
    final fixtureConnections = FixtureConnections([fixture.url]);
    ok(await foregroundSync(dir.path, fixtureConnections).execute(descriptor));

    final sync = openForegroundSyncForTesting(
      documentsDirectory: dir.path,
      catalog: SingleWalletCatalog(descriptor),
      reservedAddresses: NoReservedAddresses(),
      freezes: freezes,
      inputReservations: NoInputReservations(),
      connections: fixtureConnections,
    );
    addTearDown(sync.close);

    final staleHandle = ok(await sync.wallet(key));
    final staleRevision = ok(await staleHandle.load());
    expect(staleHandle.snapshot, isNotNull);

    // Build an unsigned spend and sign it before delete.
    final staleUnsigned = ok(
      await stores.spend.build(
        key,
        staleRevision,
        BitcoinSpendRequest(
          recipients: [SpendRecipient(_recipient, amountSat: 20000)],
          fee: SpendFeeRate(500),
        ),
      ),
    );
    final signedPsbt = SignedPsbt(signWithVector(staleUnsigned.encoded));
    final staleSignedFromUnsigned = staleUnsigned.signed(signedPsbt);
    final staleSignedFromHandle = staleHandle.tx.signed(signedPsbt);

    // Fetch a detached PreparedSyncPass against the old incarnation.
    final revisions = (stores.writer as NativeWalletWriterRepository).revisions;
    final reader = SqliteWalletRevisionReader(revisions);
    addTearDown(reader.close);
    final session = WriterSession.worker(
      documentsDirectory: dir.path,
      revisions: revisions,
      reader: reader,
      sessions: SdkWriteSessions(dir.path),
      descriptor: descriptor,
      diagnostics: (_, _) {},
      leaseScope: LeaseScope.compute,
    );
    final port = ReceivePort();
    addTearDown(port.close);
    final preparedPass = await session.prepareSync(
      key,
      expectedLifecycle: staleRevision.lifecycle,
      reconcile: true,
      prepare: (desc, _) async => prepareBitcoinSync(
        SyncParams(
          desc as BitcoinWalletDescriptor,
          dir.path,
          WalletConnection(
            url: fixture.url,
            timeout: const Duration(seconds: 5),
            retry: 0,
            stopGap: 20,
            validateDomain: false,
          ),
          false,
          staleRevision.lifecycle,
          port.sendPort,
          false,
          true,
          false,
          1,
        ),
        desc,
      ),
    );
    final pass = ok(preparedPass);
    addTearDown(pass.close);
    ok(await pass.fetch());

    // Now delete and re-import the exact same deterministic WalletKey.
    ok(await stores.writer.delete(key));
    expect(err(await staleHandle.load()), isA<SyncNotFoundFailure>());
    expect(staleHandle.snapshot, isNull);

    final reimported = ok(await stores.writer.create(key));
    expect(reimported.revision.sameLifecycle(staleRevision), isFalse);
    expect(
      internalWalletRevisionNumbers(reimported.revision).generation,
      greaterThan(internalWalletRevisionNumbers(staleRevision).generation),
    );

    // 1. Stale PreparedSyncPass refuses commit under the new incarnation.
    final commitResult = await session.commitDetached(
      key,
      expectedLifecycle: staleRevision.lifecycle,
      expectedRevision: staleRevision,
      reconcile: true,
      operation: _DetachedCommitOp(pass),
    );
    expect(commitResult, isA<DetachedSyncFailed>());
    expect(
      (commitResult as DetachedSyncFailed).failure,
      isA<SyncNotFoundFailure>(),
    );

    // 2. Stale Wallet handle refuses load and remains invalidated.
    expect(err(await staleHandle.load()), isA<SyncNotFoundFailure>());
    expect(staleHandle.snapshot, isNull);

    // 3. Stale UnsignedSpend / SignedSpend fail broadcast.
    expect(
      err(await stores.spend.broadcast(staleSignedFromUnsigned)),
      isA<SyncNotFoundFailure>(),
    );
    expect(
      err(await stores.spend.broadcast(staleSignedFromHandle)),
      isA<SyncNotFoundFailure>(),
    );

    // 4. Old WalletRevision fails check / build / bump / funding.
    expect(
      err(await stores.spend.check(key, staleRevision)),
      isA<SyncNotFoundFailure>(),
    );
    expect(
      err(
        await stores.spend.build(
          key,
          staleRevision,
          BitcoinSpendRequest(
            recipients: [SpendRecipient(_recipient, amountSat: 20000)],
            fee: SpendFeeRate(500),
          ),
        ),
      ),
      isA<SyncNotFoundFailure>(),
    );
    expect(
      err(
        await stores.spend.bump(
          key,
          staleRevision,
          BumpFeeRequest(txid: 'a' * 64, fee: SpendFeeRate(2000)),
        ),
      ),
      isA<SyncNotFoundFailure>(),
    );
  });
}

final class _SpyDeleteSessions implements NativeWriteSessions {
  final NativeWriteSessions _inner;
  final void Function(WalletKey key) onDelete;

  _SpyDeleteSessions(this._inner, {required this.onDelete});

  @override
  Future<void> delete(WalletKey key) async {
    onDelete(key);
    await _inner.delete(key);
  }

  @override
  Future<NativeWriteSession> open(
    PublicWalletDescriptor descriptor, {
    required bool create,
  }) => _inner.open(descriptor, create: create);
}

final class _DetachedCommitOp implements WriterDetachedSyncOperation {
  final PreparedSyncPass pass;
  _DetachedCommitOp(this.pass);

  @override
  bool get rejectedFetchedUpdate => false;

  @override
  Future<Result<void, SyncFailure>> execute(
    PublicWalletDescriptor descriptor, {
    required int? issuedReceiveIndex,
  }) async => (await pass.commit(
    descriptor,
    issuedReceiveIndex,
    markMutation: () {},
    reportChanges: (_) {},
  )).result;
}

final class _PausedSyncOperation implements WriterSyncOperation {
  final entered = Completer<void>();
  final release = Completer<void>();

  @override
  Future<Result<void, SyncFailure>> execute(
    PublicWalletDescriptor descriptor, {
    required int? issuedReceiveIndex,
  }) async {
    entered.complete();
    await release.future;
    return const Ok(null);
  }
}
