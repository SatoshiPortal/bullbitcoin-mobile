import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';
import 'package:rust_bindings/lwk.dart' as lwk;
import 'package:rust_bindings/rust_bindings.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:sync/src/data/datasources/revision_store_datasource.dart';
import 'package:sync/src/data/native_store_paths.dart';
import 'package:sync/src/data/sqlite_wallet_revision_reader.dart';
import 'package:sync/src/data/write/native_wallet_writer_repository.dart';
import 'package:sync/src/domain/wallet_revision.dart'
    show internalWalletRevisionNumbers;
import 'package:sync/sync.dart';
import 'package:sync/testing.dart';
import 'package:sync/write.dart';

import 'support/connections.dart';
import 'support/liquid_electrum_fixture.dart';

const _barrierTimeout = Duration(seconds: 8);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(BullSdk.init);
  tearDownAll(BullSdk.dispose);

  late Directory root;
  late LiquidElectrumFixture electrum;
  late LiquidWalletDescriptor descriptor;
  late _Catalog catalog;
  late _Reserved reserved;
  late RevisionStoreDatasource revisions;
  late NativeWalletWriterRepository writer;
  late ElectrumSync sync;
  late WalletRevision created;

  RevisionRecord record() =>
      revisions.record(descriptor.key) ?? fail('Missing durable revision');

  String nativeRoot() => nativeWalletStoragePath(root.path, descriptor.key);

  Directory canonicalCache() {
    final cache = record().liquidCachePath ?? fail('Missing Liquid cache path');
    return Directory('${nativeRoot()}/$cache');
  }

  List<String> updateFiles() => canonicalCache()
      .listSync()
      .whereType<File>()
      .map((file) => file.path)
      .toList();

  Future<lwk.Wallet> reopen() async =>
      await lwk.Wallet.openExisting(
        network: lwk.LiquidNetwork.regtest,
        dbpath: nativeRoot(),
        descriptor: lwk.Descriptor(
          ctDescriptor: descriptor.combinedCtDescriptor,
        ),
      ) ??
      fail('Expected an existing native wallet');

  Future<ReceiveAddressIssued> receive(WalletRevision stamp) async =>
      _ok(await writer.receive(descriptor.key, advance: true));

  void expectActive(
    WalletRevision stamp, {
    required int issued,
    bool syncFailed = false,
  }) {
    final current = record();
    expect(current.state.stamp, stamp);
    expect(current.state.lifecycle, WalletLifecycle.active);
    expect(current.issued, issued);
    expect(current.intent, isNull);
    expect(current.state.syncFailed, syncFailed);
  }

  setUp(() async {
    root = await Directory.systemTemp.createTemp('liquid-electrum-sync-');
    addTearDown(() => root.delete(recursive: true));
    electrum = await LiquidElectrumFixture.start();
    addTearDown(electrum.close);
    final nativeDescriptor = await lwk.Descriptor.newConfidentialFromSeed(
      network: lwk.LiquidNetwork.regtest,
      seed: List<int>.filled(64, 0),
    );
    descriptor = LiquidWalletDescriptor(
      key: WalletKey(
        id: 'liquid-electrum-sync:regtest',
        network: LiquidNetwork.regtest,
      ),
      scriptType: ScriptType.bip84,
      origin: 'synthetic-bip84',
      combinedCtDescriptor: nativeDescriptor.ctDescriptor,
    );
    catalog = _Catalog(descriptor);
    reserved = _Reserved();
    revisions = RevisionStoreDatasource.openForeground(
      revisionStorePath(root.path),
    );
    addTearDown(revisions.close);
    final reader = SqliteWalletRevisionReader(revisions);
    addTearDown(reader.close);
    writer = NativeWalletWriterRepository(
      documentsDirectory: root.path,
      revisions: revisions,
      reader: reader,
      catalog: catalog,
      reservedAddresses: reserved,
    );
    sync = foregroundSync(root.path, electrum);
    created = _ok(await writer.create(descriptor.key)).revision;
    expectActive(created, issued: 0);
    expect(updateFiles(), isEmpty);
  });

  WalletNativeRuntime openRuntime() {
    final native = WalletNativeRuntime.open(
      catalog: catalog,
      reserved: reserved,
      inputReservations: NoInputReservations(),
      deleteCatalogEntry: (_) => fail('Unexpected catalogue deletion'),
      sync: sync,
      documentsDirectory: () async => root.path,
      freezes: MemoryFreezeStore(),
      connections: electrum,
    );
    addTearDown(native.close);
    return native;
  }

  for (final intent in [WriteIntent.receive, WriteIntent.sync]) {
    test(
      'reconciles Liquid ${intent.name} when only its cache is missing',
      () async {
        final issued = await receive(created);
        expect(issued.index, greaterThan(0));
        final candidate = intent == WriteIntent.receive ? 43 : null;
        final highWater = candidate ?? issued.index;
        final before = await reopen();
        final scriptHash = _electrumScriptHash(
          (await before.address(index: highWater)).standard,
        );
        before.dispose();
        final cache = canonicalCache();
        revisions.begin(descriptor.key, intent, candidate: candidate);
        cache.deleteSync(recursive: true);
        expect(Directory(nativeRoot()).existsSync(), isTrue);
        expect(cache.existsSync(), isFalse);

        final rebuilt = await writer.create(descriptor.key, existingOnly: true);
        final outcome = rebuilt.fold(
          (_) => 'committed',
          (failure) => failure.logCode,
        );
        expect((outcome, record().needsSync), ('committed', true));
        expect(cache.existsSync(), isTrue);
        expect(record().intent, isNull);
        expect(record().issued, highWater);
        expect(record().state.stamp.sameLifecycle(issued.revision), isTrue);

        final native = openRuntime();
        _ok(await native.initialize());
        final wallet = _ok(await native.wallet(descriptor.key));
        expect(
          await wallet.load(),
          isA<Err<WalletRevision, SyncFailure>>().having(
            (result) => result.failure,
            'failure',
            isA<SyncNeedsRepairFailure>(),
          ),
        );
        expect(wallet.snapshot, isNull);
        expect(electrum.histories, isEmpty);

        final restored = Completer<WalletSnapshot>();
        final subscription = wallet.snapshots.listen((value) {
          if (value != null && !restored.isCompleted) {
            restored.complete(value);
          }
        });
        addTearDown(subscription.cancel);
        _ok(
          await ForegroundWalletSynchronization(
            sync,
            native: native,
          ).executeKey(descriptor.key, catalog),
        );
        final ready = await restored.future.timeout(_barrierTimeout);
        expect(wallet.revision.sameLifecycle(record().state.stamp), isTrue);
        expect(ready.balances.totalSat, BigInt.zero);
        expect(ready.history, isEmpty);
        expect(record().issued, highWater);
        expect(record().needsSync, isFalse);
        expect(electrum.histories, hasLength(1));
        expect(electrum.histories.single, contains(scriptHash));
        expect(updateFiles(), isNotEmpty);
      },
    );

    test(
      'still refuses Liquid ${intent.name} when the entire root is missing',
      () async {
        final issued = await receive(created);
        revisions.begin(descriptor.key, intent);
        final nativeDirectory = Directory(nativeRoot())
          ..deleteSync(recursive: true);
        final outcome = await writer.create(descriptor.key, existingOnly: true);
        expect(
          outcome.fold((_) => null, (failure) => failure),
          isA<SyncNotFoundFailure>(),
        );
        expect(record().intent, intent);
        expect(record().state.stamp, issued.revision);
        expect(record().issued, issued.index);
        expect(record().needsSync, isFalse);

        final native = openRuntime();
        _ok(await native.initialize());
        expect(
          (await native.loadWallet(descriptor.key))
              .fold((_) => null, (failure) => failure),
          isA<SyncNotFoundFailure>(),
        );
        expect(
          (await ForegroundWalletSynchronization(
            sync,
            native: native,
          ).executeKey(descriptor.key, catalog)).fold(
            (_) => null,
            (failure) => failure,
          ),
          isA<SyncNotFoundFailure>(),
        );
        expect(nativeDirectory.existsSync(), isFalse);
        expect(record().intent, intent);
        expect(record().needsSync, isFalse);
        expect(electrum.histories, isEmpty);
      },
    );
  }

  test(
    'preserves a reserved Liquid receive index across interrupted rebuild',
    () async {
      final issued = await receive(created);
      final candidate = issued.index + 2;
      final cache = canonicalCache();
      revisions.begin(
        descriptor.key,
        WriteIntent.receive,
        candidate: candidate,
      );
      cache.deleteSync(recursive: true);
      final database = sqlite3.open(revisionStorePath(root.path));
      addTearDown(database.close);
      database.execute('''
      CREATE TRIGGER interrupt_rebuild BEFORE UPDATE ON revisions
      WHEN OLD.intent = 'rebuild' AND NEW.intent IS NULL
      BEGIN SELECT RAISE(ABORT, 'injected rebuild interruption'); END
    ''');
      Future<Result<WriterOutcome, SyncFailure>> adopt() =>
          writer.create(descriptor.key, existingOnly: true);
      final interrupted = await adopt();
      expect(
        interrupted.fold((_) => null, (failure) => failure),
        isA<SyncStorageFailure>(),
      );
      expect(record().intent, WriteIntent.rebuild);
      expect(record().needsSync, isTrue);
      expect(cache.existsSync(), isTrue);
      database.execute('DROP TRIGGER interrupt_rebuild');
      _ok(await adopt());
      expect(record().intent, isNull);
      expect(record().issued, candidate);
      expect(record().needsSync, isTrue);
    },
  );

  test(
    'receive commits during a paused Liquid fetch and refetch covers it',
    () async {
      const newIndex = 43;
      final wallet = await reopen();
      final lwk.Address expected;
      try {
        // Make the interleaved receive jump past the first batch without
        // fabricating an issued high-water mark in the SQLite revision store.
        for (var index = 1; index < newIndex; index++) {
          reserved.addresses.add(
            (await wallet.address(index: index)).confidential,
          );
        }
        expected = await wallet.address(index: newIndex);
      } finally {
        wallet.dispose();
      }

      final first = electrum.pauseScan(0);
      final refetch = electrum.pauseScan(1);
      var finished = false;
      final syncing = sync
          .execute(descriptor)
          .whenComplete(() => finished = true);
      final ReceiveAddressIssued issued;
      try {
        await first.reached.timeout(_barrierTimeout);
        expectActive(created, issued: 0);
        expect(finished, isFalse);
        issued = await receive(created);
        expect(issued.index, newIndex);
        expect(issued.address, expected.confidential);
        final issuedNumbers = internalWalletRevisionNumbers(issued.revision);
        final createdNumbers = internalWalletRevisionNumbers(created);
        expect(issuedNumbers.generation, createdNumbers.generation);
        expect(issuedNumbers.revision, createdNumbers.revision + 1);
        expectActive(issued.revision, issued: newIndex);
        expect(finished, isFalse);

        first.resume();
        await refetch.reached.timeout(_barrierTimeout);
        // The first fetched update did not persist or turn the wallet stale.
        expectActive(issued.revision, issued: newIndex);
        expect(updateFiles(), isEmpty);
        expect(finished, isFalse);
      } finally {
        electrum.resumeAll();
        await syncing;
      }
      final completion = _ok(await syncing);
      final committed = completion.revision ?? fail('Missing sync revision');
      expect(completion.mode, SyncMode.liquid);
      final committedNumbers = internalWalletRevisionNumbers(committed);
      final issuedNumbers = internalWalletRevisionNumbers(issued.revision);
      expect(committedNumbers.generation, issuedNumbers.generation);
      expect(committedNumbers.revision, issuedNumbers.revision + 1);
      expectActive(committed, issued: newIndex);
      final scriptHash = _electrumScriptHash(expected.standard);
      expect(electrum.histories.map((scan) => scan.length), [40, 160]);
      expect(electrum.histories.first, isNot(contains(scriptHash)));
      expect(electrum.histories.last, contains(scriptHash));
      expect(updateFiles(), isNotEmpty);

      // The next worker opens the cache from disk and reports a true no-op.
      // A retained handle or an unpersisted update cannot satisfy both checks.
      final persisted = await reopen();
      try {
        expect(
          (await persisted.address(index: newIndex)).confidential,
          issued.address,
        );
      } finally {
        persisted.dispose();
      }
      expect(_ok(await sync.execute(descriptor)).revision, committed);
      expectActive(committed, issued: newIndex);
    },
  );

  test('old Liquid fetch cannot commit after delete and reimport', () async {
    final pause = electrum.pauseScan(0);
    final syncing = sync.execute(descriptor);
    final WalletRevision replacement;
    try {
      await pause.reached.timeout(_barrierTimeout);
      expectActive(created, issued: 0);
      final deleted = _ok(await writer.delete(descriptor.key)).revision;
      final deletedNumbers = internalWalletRevisionNumbers(deleted);
      expect(
        deletedNumbers.generation,
        internalWalletRevisionNumbers(created).generation + 1,
      );
      expect(record().state.lifecycle, WalletLifecycle.deleted);
      expect(Directory(nativeRoot()).existsSync(), isFalse);

      catalog.descriptor = null;
      final reservedGeneration = _ok(
        await writer.prepareReimport(descriptor.key),
      ).revision;
      expect(
        internalWalletRevisionNumbers(reservedGeneration).generation,
        deletedNumbers.generation + 1,
      );
      // Use exactly the same descriptor and path. No descriptor or native
      // status difference can substitute for checking the app generation.
      catalog.descriptor = descriptor;
      replacement = _ok(await writer.create(descriptor.key)).revision;
      expectActive(replacement, issued: 0);
      expect(updateFiles(), isEmpty);
    } finally {
      electrum.resumeAll();
      await syncing;
    }

    expect(
      await syncing,
      isA<Err<SyncCompletion, SyncFailure>>().having(
        (result) => result.failure,
        'old generation failure',
        isA<SyncNotFoundFailure>(),
      ),
    );
    expectActive(replacement, issued: 0);
    expect(updateFiles(), isEmpty);
    expect(electrum.histories.map((scan) => scan.length), [40]);

    final completion = _ok(await sync.execute(descriptor));
    final synced =
        completion.revision ?? fail('Missing replacement sync revision');
    final syncedNumbers = internalWalletRevisionNumbers(synced);
    final replacementNumbers = internalWalletRevisionNumbers(replacement);
    expect(syncedNumbers.generation, replacementNumbers.generation);
    expect(syncedNumbers.revision, replacementNumbers.revision + 1);
    expectActive(synced, issued: 0);
    expect(updateFiles(), isNotEmpty);
    final issued = await receive(synced);
    expect(issued.index, 1);
    expectActive(issued.revision, issued: 1);
  });

  test('stale no-op retains failure until the successful refetch', () async {
    final baseline =
        _ok(await sync.execute(descriptor)).revision ??
        fail('Missing baseline revision');
    final originalUpdate = File(updateFiles().single).readAsBytesSync();
    electrum.returnMalformedHeaderOnce();
    expect(
      await sync.execute(descriptor),
      isA<Err<SyncCompletion, SyncFailure>>().having(
        (result) => result.failure,
        'malformed header failure',
        isA<SyncConnectionFailure>(),
      ),
    );
    expectActive(baseline, issued: 0, syncFailed: true);
    expect(electrum.histories, hasLength(1));

    final first = electrum.pauseScan(1);
    final refetch = electrum.pauseScan(2);
    final syncing = sync.execute(descriptor);
    final ReceiveAddressIssued issued;
    try {
      await first.reached.timeout(_barrierTimeout);
      issued = await receive(baseline);
      expect(issued.index, 1);
      expectActive(issued.revision, issued: 1, syncFailed: true);

      first.resume();
      await refetch.reached.timeout(_barrierTimeout);
      // Both ranges are inside the already persisted first batch. Neither
      // yields an update, but the stale attempt must not clear the failure.
      expectActive(issued.revision, issued: 1, syncFailed: true);
      expect(File(updateFiles().single).readAsBytesSync(), originalUpdate);
    } finally {
      electrum.resumeAll();
      await syncing;
    }
    final recovered =
        _ok(await syncing).revision ?? fail('Missing recovery revision');
    final recoveredNumbers = internalWalletRevisionNumbers(recovered);
    final issuedNumbers = internalWalletRevisionNumbers(issued.revision);
    expect(recoveredNumbers.generation, issuedNumbers.generation);
    expect(recoveredNumbers.revision, issuedNumbers.revision + 1);
    expectActive(recovered, issued: 1);
    expect(File(updateFiles().single).readAsBytesSync(), originalUpdate);
    expect(electrum.histories.map((scan) => scan.length), [40, 40, 40]);
  });
}

T _ok<T>(Result<T, SyncFailure> result) => switch (result) {
  Ok(:final value) => value,
  Err(:final failure) => fail('Expected Ok, got ${failure.logCode}'),
};

final class _Catalog implements WalletCatalogPort {
  LiquidWalletDescriptor? descriptor;

  _Catalog(this.descriptor);

  @override
  Future<Result<PublicWalletDescriptor, SyncFailure>> find(
    WalletKey key,
  ) async => switch (descriptor) {
    final current? when current.key == key => Ok(current),
    _ => const Err(SyncNotFoundFailure()),
  };

  @override
  Future<Result<List<PublicWalletDescriptor>, SyncFailure>> list() async =>
      Ok([?descriptor]);
}

final class _Reserved implements ReservedAddressPort {
  final addresses = <String>{};

  @override
  Future<Result<bool, SyncFailure>> isReserved(
    WalletKey key,
    String address,
  ) async => Ok(addresses.contains(address));
}

String _electrumScriptHash(String address) {
  // The LWK address is an unconfidential Regtest P2WPKH: ert1q,
  // 32 Bech32 words for the 20-byte witness program, then 6 checksum words.
  const alphabet = 'qpzry9x8gf2tvdw0s3jn54khce6mua7l';
  expect(address, matches('^ert1q[$alphabet]{38}\$'));
  final mask = BigInt.from(0xff);
  final program = address
      .substring(5, 37)
      .split('')
      .fold(
        BigInt.zero,
        (bits, word) => (bits << 5) | BigInt.from(alphabet.indexOf(word)),
      );
  return sha256
      .convert([
        0x00,
        0x14,
        for (var shift = 152; shift >= 0; shift -= 8)
          ((program >> shift) & mask).toInt(),
      ])
      .bytes
      .reversed
      .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
      .join();
}
