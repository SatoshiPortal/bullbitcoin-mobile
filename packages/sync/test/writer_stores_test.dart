import 'dart:io';

import 'package:primitives/primitives.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';
import 'package:sync/src/writer/writer_stores.dart';
import 'package:sync/src/revision/revision_store_datasource.dart';
import 'package:sync/src/writer/native_store_paths.dart';
import 'package:sync/src/writer/writer_lock.dart';
import 'package:sync/src/domain/wallet_revision.dart'
    show internalWalletRevision;
import 'package:sync/setup.dart';
import 'package:sync/sync.dart';
import 'package:sync/testing.dart' show MemoryFreezeStore;

import 'support/connections.dart';

final class _Catalog implements WalletCatalogPort {
  final List<PublicWalletDescriptor> wallets;

  _Catalog([this.wallets = const []]);

  @override
  Future<Result<PublicWalletDescriptor, SyncFailure>> find(
    WalletKey key,
  ) async {
    for (final wallet in wallets) {
      if (wallet.key == key) return Ok(wallet);
    }
    return const Err(SyncNotFoundFailure());
  }

  @override
  Future<Result<List<PublicWalletDescriptor>, SyncFailure>> list() async =>
      Ok(wallets);
}

final class _Reserved implements ReservedAddressPort {
  @override
  Future<Result<bool, SyncFailure>> isReserved(
    WalletKey key,
    String address,
  ) async => const Ok(false);
}

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('writer-stores-'));
  tearDown(() => dir.deleteSync(recursive: true));

  ForegroundStores foreground([
    List<PublicWalletDescriptor> wallets = const [],
  ]) => openForeground(
    documentsDirectory: dir.path,
    catalog: _Catalog(wallets),
    reservedAddresses: _Reserved(),
    freezes: MemoryFreezeStore(),
    inputReservations: _NoInputReservations(),
    connections: FixtureConnections(const []),
  );

  int userVersion(String path) {
    final db = sqlite3.open(path, mode: OpenMode.readOnly);
    try {
      return db.userVersion;
    } finally {
      db.close();
    }
  }

  test('the foreground creates the revision store before any pass', () async {
    final stores = foreground();
    try {
      expect(userVersion(revisionStorePath(dir.path)), revisionStoreVersion);
      final db = sqlite3.open(
        revisionStorePath(dir.path),
        mode: OpenMode.readOnly,
      );
      try {
        expect(
          db.select(
            "SELECT name FROM sqlite_master WHERE type='table' AND name='local_broadcasts'",
          ),
          isNotEmpty,
        );
      } finally {
        db.close();
      }
      expect(stores.recoveredMetadata, isFalse);
    } finally {
      await stores.close();
    }
    // A second opening is no migration: the existing store is kept.
    final again = foreground();
    await again.close();
    expect(userVersion(revisionStorePath(dir.path)), revisionStoreVersion);
  });

  test('opening existing stores never creates them', () {
    expect(
      () => openExisting(dir.path),
      throwsA(isA<RevisionStoreUnavailable>()),
    );
    expect(dir.listSync(), isEmpty);
  });

  for (final (name, version) in [
    ('older', 0),
    ('v1', 1),
    ('newer', revisionStoreVersion + 1),
  ]) {
    test('opening existing stores refuses a $name layout unchanged', () {
      final path = revisionStorePath(dir.path);
      File(path).parent.createSync(recursive: true);
      final db = sqlite3.open(path);
      db.execute('CREATE TABLE revisions (wallet TEXT, network TEXT)');
      db.userVersion = version;
      db.close();
      final before = File(path).readAsBytesSync();
      expect(
        () => openExisting(dir.path),
        throwsA(isA<RevisionStoreUnavailable>()),
      );
      expect(File(path).readAsBytesSync(), before);
      expect(userVersion(path), version);
    });
  }

  test(
    'unreadable metadata is quarantined and spending waits for recovery',
    () async {
      final path = revisionStorePath(dir.path);
      File(path).parent.createSync(recursive: true);
      File(path).writeAsStringSync('not a database');
      final stores = foreground();
      try {
        expect(stores.recoveredMetadata, isTrue);
        expect(File(recoveryMarkerPath(dir.path)).existsSync(), isTrue);
        expect(
          File(path).parent
              .listSync()
              .where((f) => f.path.contains('.corrupt-')),
          isNotEmpty,
        );
        final key = WalletKey(id: 'w', network: BitcoinNetwork.testnet);
        expect(
          (await stores.spend.check(
            key,
            internalWalletRevision(key: key, generation: 0, revision: 0),
          ) as Err).failure,
          isA<SyncSpendBlockedFailure>(),
        );
        stores.completeRecovery();
        expect(stores.recoveredMetadata, isFalse);
        expect(File(recoveryMarkerPath(dir.path)).existsSync(), isFalse);
      } finally {
        await stores.close();
      }
    },
  );

  test('a develop store without user_version is quarantined, not fatal', () async {
    // The exact layout written by 48d7ecf01, which never set user_version.
    final path = revisionStorePath(dir.path);
    File(path).parent.createSync(recursive: true);
    final db = sqlite3.open(path);
    db.execute('''CREATE TABLE revisions (
        wallet TEXT NOT NULL, network TEXT NOT NULL,
        generation INTEGER NOT NULL, revision INTEGER NOT NULL,
        lifecycle TEXT NOT NULL, intent TEXT, candidate INTEGER,
        issued INTEGER, needs_sync INTEGER NOT NULL DEFAULT 0,
        initialized_schema INTEGER NOT NULL DEFAULT 0,
        PRIMARY KEY(wallet, network))''');
    db.execute('ALTER TABLE revisions ADD COLUMN descriptor_hash TEXT');
    db.execute('ALTER TABLE revisions ADD COLUMN liquid_cache_path TEXT');
    db.execute(
      'ALTER TABLE revisions ADD COLUMN sync_failed INTEGER NOT NULL DEFAULT 0',
    );
    db.close();

    final stores = foreground();
    try {
      expect(stores.recoveredMetadata, isTrue);
      expect(File(recoveryMarkerPath(dir.path)).existsSync(), isTrue);
      expect(userVersion(path), revisionStoreVersion);
      final key = WalletKey(id: 'w', network: BitcoinNetwork.testnet);
      expect(
        (await stores.spend.check(
          key,
          internalWalletRevision(key: key, generation: 0, revision: 0),
        ) as Err).failure,
        isA<SyncSpendBlockedFailure>(),
      );
    } finally {
      await stores.close();
    }
  });

  test('two keys resolving to one native store share one lock', () {
    final mainnet = WalletKey(id: 'same', network: BitcoinNetwork.mainnet);
    final testnet = WalletKey(id: 'same', network: BitcoinNetwork.testnet);
    final liquid = WalletKey(id: 'same', network: LiquidNetwork.mainnet);
    expect(
      nativeWalletStoragePath(dir.path, mainnet),
      nativeWalletStoragePath(dir.path, testnet),
    );
    expect(
      (writerLockPath(dir.path, mainnet) as Ok).value,
      (writerLockPath(dir.path, testnet) as Ok).value,
    );
    final held =
        WriterLock.acquire(dir.path, mainnet) as Ok<WriterLock, SyncFailure>;
    try {
      expect(
        (WriterLock.acquire(dir.path, testnet) as Err).failure,
        isA<SyncBusyFailure>(),
      );
      // A different native store keeps its own lock.
      final other =
          WriterLock.acquire(dir.path, liquid) as Ok<WriterLock, SyncFailure>;
      other.value.release();
    } finally {
      held.value.release();
    }
  });

  test('an unsupported key is refused before any lock path exists', () {
    final signet = WalletKey(id: 'w', network: BitcoinNetwork.signet);
    expect(
      (WriterLock.acquire(dir.path, signet) as Err).failure,
      isA<SyncUnsupportedNetworkFailure>(),
    );
    expect(dir.listSync(), isEmpty);
  });
}

final class _NoInputReservations implements InputReservationPort {
  @override
  Future<Result<List<InputReservation>, SyncFailure>> reservations() async =>
      const Ok([]);
}
