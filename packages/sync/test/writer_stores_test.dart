import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:primitives/primitives.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';
import 'package:sync/src/data/datasources/revision_store_datasource.dart';
import 'package:sync/src/data/datasources/spend_gate_store_datasource.dart';
import 'package:sync/src/data/native_store_paths.dart';
import 'package:sync/src/data/write/writer_lock.dart';
import 'package:sync/sync.dart';
import 'package:sync/testing.dart' show MemoryFreezeStore;
import 'package:sync/write.dart';

import '../../../tools/testing/sqlite_test_timing.dart';
import 'support/connections.dart';
import 'support/dart_executable.dart';

final _gateWallet = BitcoinWalletDescriptor(
  key: WalletKey(id: 'gate-wallet', network: BitcoinNetwork.testnet),
  scriptType: ScriptType.bip84,
  origin: 'public-fixture',
  externalDescriptor: 'wpkh(public/gate-wallet/0)',
  internalDescriptor: 'wpkh(public/gate-wallet/1)',
);

String _txid(int seed) => seed.toRadixString(16).padLeft(64, '0');

String _journalMode(String path) {
  final db = sqlite3.open(path);
  try {
    return db.select('PRAGMA journal_mode').single.values.single as String;
  } finally {
    db.close();
  }
}

/// A provisioned spend gate in the rollback journal mode of earlier builds,
/// holding one obligation for [_gateWallet].
void _rollbackGate(String path) {
  SpendGateStoreDatasource.provision(path);
  final db = sqlite3.open(path);
  try {
    db.select('PRAGMA journal_mode = DELETE');
  } finally {
    db.close();
  }
  final store = SpendGateStoreDatasource.openExisting(path);
  try {
    store.accepted(_gateWallet, 1, _txid(1));
  } finally {
    store.close();
  }
  expect(_journalMode(path), 'delete');
}

void _expectGateIntact(String path, List<String> txids) {
  final store = SpendGateStoreDatasource.openExisting(path);
  try {
    expect(store.tracked(_gateWallet), txids, reason: path);
  } finally {
    store.close();
  }
  final db = sqlite3.open(path, mode: OpenMode.readOnly);
  try {
    expect(db.userVersion, 1, reason: path);
    expect(
      db.select('PRAGMA integrity_check').single.values.single,
      'ok',
      reason: path,
    );
  } finally {
    db.close();
  }
}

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

  test('the foreground creates both stores before any pass', () async {
    final stores = foreground();
    try {
      expect(userVersion(revisionStorePath(dir.path)), 1);
      expect(userVersion(spendGateStorePath(dir.path)), 1);
      expect(
        File('${spendGateStorePath(dir.path)}.provisioned').existsSync(),
        isTrue,
      );
      expect(stores.recoveredMetadata, isFalse);
    } finally {
      await stores.close();
    }
    // A second opening is no migration: the existing stores are kept.
    final again = foreground();
    await again.close();
    expect(userVersion(revisionStorePath(dir.path)), 1);
  });

  test('opening existing stores never creates them', () {
    expect(
      () => openExisting(dir.path),
      throwsA(isA<RevisionStoreUnavailable>()),
    );
    expect(dir.listSync(), isEmpty);
  });

  for (final (name, version) in [('older', 0), ('newer', 2)]) {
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
          await stores.spendGate.check(key),
          BitcoinSpendStatus.unavailable,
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
      expect(userVersion(path), 1);
      final key = WalletKey(id: 'w', network: BitcoinNetwork.testnet);
      expect(await stores.spendGate.check(key), BitcoinSpendStatus.unavailable);
    } finally {
      await stores.close();
    }
  });

  test(
    'a spend gate that cannot open refuses Bitcoin and keeps the rest',
    () async {
      final bitcoin = BitcoinWalletDescriptor(
        key: WalletKey(id: 'btc', network: BitcoinNetwork.testnet),
        scriptType: ScriptType.bip84,
        origin: 'public-fixture',
        externalDescriptor: 'wpkh(public/btc/0)',
        internalDescriptor: 'wpkh(public/btc/1)',
      );
      final liquid = WalletKey(id: 'lbtc', network: LiquidNetwork.testnet);
      await foreground([bitcoin]).close();
      final seed = RevisionStoreDatasource.openExisting(
        revisionStorePath(dir.path),
      );
      for (final key in [bitcoin.key, liquid]) {
        seed.begin(key, WriteIntent.create);
        seed.finish(key);
      }
      seed.close();
      // A directory where the gate's database should be cannot be opened.
      final gate = spendGateStorePath(dir.path);
      File(gate).deleteSync();
      File('$gate.provisioned').deleteSync();
      Directory(gate).createSync();

      final stores = foreground([bitcoin]);
      try {
        expect(
          await stores.spendGate.check(bitcoin.key),
          BitcoinSpendStatus.unavailable,
        );
        final read = await stores.revisions.read(liquid);
        expect(
          (read as Ok<WalletRevisionState, SyncFailure>).value.lifecycle,
          WalletLifecycle.active,
        );
        expect(stores.recoveredMetadata, isFalse);
      } finally {
        await stores.close();
      }
    },
  );

  group('spend gate journal', () {
    test('the foreground provisions the spend gate in WAL mode', () async {
      await foreground().close();
      expect(_journalMode(spendGateStorePath(dir.path)), 'wal');
    });

    test(
      'provisioning converts a rollback store to WAL once and keeps its rows',
      () {
        final path = spendGateStorePath(dir.path);
        _rollbackGate(path);

        SpendGateStoreDatasource.provision(path);
        expect(_journalMode(path), 'wal');
        _expectGateIntact(path, [_txid(1)]);

        SpendGateStoreDatasource.provision(path);
        expect(_journalMode(path), 'wal');
        expect(File('$path.provisioned').existsSync(), isTrue);
        _expectGateIntact(path, [_txid(1)]);
      },
    );

    for (final (holder, begin) in [
      ('read', 'BEGIN; SELECT COUNT(*) FROM broadcasts;'),
      ('write', 'BEGIN IMMEDIATE; UPDATE broadcasts SET observed = observed;'),
    ]) {
      test('a provision blocked by a $holder transaction returns at once and '
          'leaves the store usable', () {
        final path = spendGateStorePath(dir.path);
        _rollbackGate(path);
        File('$path.provisioned').deleteSync();
        final background = sqlite3.open(path);
        try {
          background.execute(begin);
          final watch = Stopwatch()..start();
          SpendGateStoreDatasource.provision(path);
          expect(watch.elapsedMilliseconds, lessThan(500));
          expect(File('$path.provisioned').existsSync(), isTrue);
        } finally {
          background.execute('ROLLBACK');
          background.close();
        }
        final store = SpendGateStoreDatasource.openExisting(path);
        try {
          store.accepted(_gateWallet, 1, _txid(2));
        } finally {
          store.close();
        }
        _expectGateIntact(path, [_txid(1), _txid(2)]);
      }, skip: sqliteTimingSkipReason);

      test(
        'a provision blocked by a $holder transaction switches to WAL at the '
        'next foreground start',
        () {
          final path = spendGateStorePath(dir.path);
          _rollbackGate(path);
          final background = sqlite3.open(path);
          try {
            background.execute(begin);
            SpendGateStoreDatasource.provision(path);
          } finally {
            background.execute('ROLLBACK');
            background.close();
          }
          SpendGateStoreDatasource.provision(path);
          expect(_journalMode(path), 'wal');
          _expectGateIntact(path, [_txid(1)]);
        },
      );
    }

    test(
      'a journal switch that cannot be written keeps the marker and does not '
      'refuse Bitcoin',
      () {
        final path = spendGateStorePath(dir.path);
        _rollbackGate(path);
        final marker = File('$path.provisioned')..deleteSync();
        Process.runSync('chmod', ['0444', path]);
        addTearDown(() => Process.runSync('chmod', ['0644', path]));
        expect(File(path).statSync().modeString(), 'r--r--r--');

        expect(() => SpendGateStoreDatasource.provision(path), returnsNormally);
        expect(marker.existsSync(), isTrue);

        Process.runSync('chmod', ['0644', path]);
        _expectGateIntact(path, [_txid(1)]);
      },
    );

    test('opening an existing spend gate never changes its journal mode', () {
      final path = spendGateStorePath(dir.path);
      _rollbackGate(path);
      final store = SpendGateStoreDatasource.openExisting(path);
      try {
        store.trackedInputs(_gateWallet);
        store.requireValidation(_gateWallet.key);
        store.accepted(_gateWallet, 1, _txid(2));
        store.observed(_gateWallet, 1, {_txid(1)});
      } finally {
        store.close();
      }
      expect(_journalMode(path), 'delete');
      _expectGateIntact(path, [_txid(1), _txid(2)]);
    });

    test(
      'a provision killed at any point leaves stores that open with their rows',
      () async {
        const stores = 200;
        for (final delay in const [0, 5, 20]) {
          final round = Directory('${dir.path}/kill-$delay')..createSync();
          final paths = [
            for (var index = 0; index < stores; index++)
              '${round.path}/s$index/spend_gate.sqlite',
          ];
          paths.forEach(_rollbackGate);

          final child = await Process.start(dartExecutable, [
            'run',
            'test/support/spend_gate_provision_child.dart',
            round.path,
            '$stores',
          ]);
          final errors = child.stderr.transform(utf8.decoder).join();
          final lines = StreamIterator(
            child.stdout
                .transform(utf8.decoder)
                .transform(const LineSplitter()),
          );
          try {
            final started = await lines.moveNext().timeout(
              const Duration(seconds: 90),
            );
            expect(started ? lines.current : await errors, 'start');
            await Future<void>.delayed(Duration(milliseconds: delay));
            child.kill(ProcessSignal.sigkill);
            expect(await child.exitCode, -9);
            final rest = <String>[];
            while (await lines.moveNext()) {
              rest.add(lines.current);
            }
            expect(rest, isNot(contains('done')), reason: 'delay $delay');
          } finally {
            child.kill(ProcessSignal.sigkill);
            await child.exitCode;
            await lines.cancel();
          }

          for (final path in paths) {
            expect(
              () => SpendGateStoreDatasource.provision(path),
              returnsNormally,
            );
            expect(_journalMode(path), anyOf('delete', 'wal'), reason: path);
            _expectGateIntact(path, [_txid(1)]);
          }
        }
      },
      timeout: const Timeout(Duration(minutes: 5)),
    );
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
