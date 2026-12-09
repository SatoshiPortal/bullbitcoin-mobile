import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';
import 'package:rust_bindings/bdk.dart' as bdk;
import 'package:sync/src/data/datasources/revision_store_datasource.dart';
import 'package:sync/src/data/native_store_paths.dart' show writerLockPath;
import 'package:sync/src/data/write/datasources/bdk_wallet_store_datasource.dart';
import 'package:sync/src/data/write/native_wallet_writer_repository.dart';
import 'package:sync/src/data/write/writer_lock.dart';
import 'package:sync/sync.dart';
import 'package:sync/testing.dart' show MemoryFreezeStore;
import 'package:sync/write.dart';

import '../support/connections.dart';
import '../support/native_spend_fixture.dart';
import '../support/regtest_wallet.dart';

// User freezes on real BDK stores: the persisted outpoint lock and the label
// fact, kept in step by the freeze protocol and the reconcile. The funding
// transaction is synthetic and nothing reaches a network.

/// BIP173's regtest P2WPKH vector, outside the test wallet.
const _recipient = 'bcrt1qw508d6qejxtdg4y5r3zarvary0c5xw7kygt080';

final class _Catalog implements WalletCatalogPort {
  final List<BitcoinWalletDescriptor> wallets;
  _Catalog(this.wallets);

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
      Ok(List.of(wallets));
}

/// A label store whose unfreeze can be made to fail, as a crash between the
/// native unlock and the label clear would.
final class _Labels implements FreezeStorePort {
  final MemoryFreezeStore inner = MemoryFreezeStore();
  bool failUnfreeze = false;

  @override
  Future<Result<List<FrozenOutpoint>, SyncFailure>> readAll() =>
      inner.readAll();

  @override
  Future<Result<void, SyncFailure>> freeze(List<FrozenOutpoint> rows) =>
      inner.freeze(rows);

  @override
  Future<Result<void, SyncFailure>> unfreeze(List<Outpoint> outpoints) async =>
      failUnfreeze
      ? const Err(SyncStorageFailure())
      : inner.unfreeze(outpoints);
}

void main() {
  late Directory dir;
  late ForegroundStores stores;
  late BitcoinWalletDescriptor first;
  late BitcoinWalletDescriptor second;
  late _Labels labels;
  late Outpoint big;
  late Outpoint small;
  final sent = <SignedTransaction>[];

  T ok<T>(Result<T, SyncFailure> result) => switch (result) {
    Ok(:final value) => value,
    Err(:final failure) => fail('Unexpected ${failure.logCode}'),
  };

  SyncFailure err<T>(Result<T, SyncFailure> result) => switch (result) {
    Ok() => fail('Expected a failure'),
    Err(:final failure) => failure,
  };

  /// Opens [descriptor]'s store as a sync pass would, then persists.
  T onStore<T>(
    BitcoinWalletDescriptor descriptor,
    T Function(BdkWalletStoreDatasource store) body,
  ) {
    final store = BdkWalletStoreDatasource.load(
      nativeWalletStoragePath(dir.path, descriptor.key),
      descriptor,
    );
    try {
      final result = body(store);
      store.persist();
      return result;
    } finally {
      store.close();
    }
  }

  /// The locks a fresh persister reads back from the published store.
  Set<Outpoint> locked(BitcoinWalletDescriptor descriptor) =>
      onStore(descriptor, (store) => store.lockedOutpoints());

  Future<void> open({List<BitcoinWalletDescriptor>? wallets}) async {
    final all = wallets ?? [first];
    stores = openForeground(
      documentsDirectory: dir.path,
      catalog: _Catalog(all),
      reservedAddresses: NoReservedAddresses(),
      freezes: labels,
      inputReservations: NoInputReservations(),
      connections: FixtureConnections(const []),
      spendSessions: VerifiedSpendSessions(dir.path),
      spendTransport: (transaction, _) async {
        sent.add(transaction);
        return switch (transaction) {
          SignedBitcoinTransaction(:final bytes) => Ok(
            decodeBitcoinTransaction(bytes).txid,
          ),
          _ => const Err(SyncInvalidTransactionFailure()),
        };
      },
    );
    for (final wallet in all) {
      ok(await stores.writer.create(wallet.key, expectedGeneration: 0));
      onStore(wallet, (store) {
        final scripts = [
          for (var index = 0; index < 2; index++)
            store.wallet
                .peekAddress(keychain: bdk.KeychainKind.external_, index: index)
                .address
                .scriptPubkey()
                .toBytes(),
        ];
        store.wallet.applyUnconfirmedTxs(
          unconfirmedTxs: [
            bdk.UnconfirmedTx(
              tx: fundingTransaction(scripts, [1000000, 400000]),
              lastSeen: 1,
            ),
          ],
        );
      });
    }
    final coins = onStore(first, (store) => store.wallet.listUnspent());
    Outpoint outpointOf(int value) {
      final coin = coins.singleWhere((c) => c.txout.value.toSat() == value);
      return (txId: coin.outpoint.txid.toString(), vout: coin.outpoint.vout);
    }

    big = outpointOf(1000000);
    small = outpointOf(400000);
  }

  setUp(() {
    sent.clear();
    dir = Directory.systemTemp.createTempSync('freeze-locks-');
    first = regtestDescriptor();
    second = regtestDescriptor(suffix: '-second');
    labels = _Labels();
  });

  tearDown(() async {
    await stores.close();
    dir.deleteSync(recursive: true);
  });

  Future<int> generation(BitcoinWalletDescriptor wallet) async =>
      ok(await stores.revisions.read(wallet.key)).stamp.generation;

  BitcoinSpendRequest pay({
    List<Outpoint>? selected,
    Set<Outpoint> exclude = const {},
  }) => BitcoinSpendRequest(
    recipients: [SpendRecipient(_recipient, amountSat: 10000)],
    fee: SpendFeeRate(500),
    selected: selected,
    exclude: exclude,
  );

  Future<Result<UnsignedSpend, SyncFailure>> build(
    BitcoinWalletDescriptor wallet,
    BitcoinSpendRequest request,
  ) async => stores.spend.build(wallet.key, await generation(wallet), request);

  FrozenOutpoint frozen(Outpoint outpoint, BitcoinWalletDescriptor wallet) =>
      FrozenOutpoint(outpoint, origin: wallet.key.id);

  test('a freeze locks the coin in the store and keeps the label', () async {
    await open();

    ok(await stores.freezes.freeze([frozen(big, first)]));

    expect(locked(first), {big});
    expect(labels.inner.rows, {frozen(big, first)});
    // The lock is what BDK's own builder honours: the other coin is spent.
    expect(ok(await build(first, pay())).inputs, [small]);
  });

  test('an unfreeze lifts the lock, then the label', () async {
    await open();
    ok(await stores.freezes.freeze([frozen(big, first)]));

    ok(await stores.freezes.unfreeze([big]));

    expect(locked(first), isEmpty);
    expect(labels.inner.rows, isEmpty);
  });

  test(
    'a native lock still excludes a spendable coin after label loss',
    () async {
      await open();
      final sync = Sync.foreground(
        documentsDirectory: dir.path,
        catalog: _Catalog([first]),
        reservedAddresses: NoReservedAddresses(),
        freezes: labels,
        inputReservations: NoInputReservations(),
        connections: FixtureConnections(const []),
      );
      try {
        final wallet = ok(await sync.wallet(first.key));
        ok(await wallet.coins.freeze(big));
        expect(locked(first), {big});
        expect(
          ok(await wallet.unspent())
              .where((coin) => coin.frozen)
              .map((coin) => coin.outpoint),
          [big],
        );

        ok(await labels.inner.unfreeze([big]));
        expect(labels.inner.rows, isEmpty);

        expect(
          ok(await wallet.unspent())
              .where((coin) => !coin.frozen)
              .map((coin) => coin.outpoint),
          [small],
        );
        expect(
          ok(await wallet.unspent())
              .where((coin) => coin.frozen)
              .map((coin) => coin.outpoint),
          [big],
        );
      } finally {
        await sync.close();
      }
    },
  );

  test(
    'broadcast refuses a signed input whose native lock lost its label',
    () async {
      await open();
      Future<SignedSpend> signed(Outpoint input) async {
        final spend = ok(await build(first, pay(selected: [input])));
        return spend.signed(SignedPsbt(signWithVector(spend.encoded)));
      }

      final toRefuse = await signed(big);
      final toSend = await signed(small);
      ok(await stores.freezes.freeze([frozen(big, first)]));
      expect(locked(first), {big});
      ok(await labels.inner.unfreeze([big]));
      expect(labels.inner.rows, isEmpty);

      expect(
        await stores.spend.broadcast(toRefuse),
        isA<Err<SpendReceipt, SyncFailure>>().having(
          (result) => result.failure,
          'failure',
          isA<SyncProtectedInputsFailure>().having(
            (failure) => failure.frozen,
            'frozen inputs',
            {big},
          ),
        ),
      );
      expect(sent, isEmpty);
      expect(labels.inner.rows, {frozen(big, first)});

      ok(await stores.spend.broadcast(toSend));
      expect(sent, hasLength(1));
    },
  );

  test(
    'unfreeze cannot skip a catalogued wallet with a pending sync',
    () async {
      await open();
      ok(await stores.freezes.freeze([frozen(big, first)]));
      final revisions =
          (stores.writer as NativeWalletWriterRepository).revisions;
      final lease = ok(WriterLock.acquire(dir.path, first.key));
      try {
        // The durable intent and writer lease a sync holds during native work.
        revisions.begin(first.key, WriteIntent.sync);
        expect(
          revisions.record(first.key)?.state.lifecycle,
          WalletLifecycle.pendingWrite,
        );

        final result = await stores.freezes.unfreeze([big]);

        expect(labels.inner.rows, {frozen(big, first)});
        expect(err(result), isA<SyncBusyFailure>());
      } finally {
        revisions.finish(first.key);
        lease.release();
      }
      expect(locked(first), {big});
    },
  );

  test(
    'unfreeze keeps labels when a required native store is missing',
    () async {
      await open();
      ok(await stores.freezes.freeze([frozen(big, first)]));
      final file = File(nativeWalletStoragePath(dir.path, first.key));
      final displaced = file.renameSync('${file.path}.displaced');
      try {
        final result = await stores.freezes.unfreeze([big]);

        expect(labels.inner.rows, {frozen(big, first)});
        expect(err(result), isA<SyncNotFoundFailure>());
      } finally {
        displaced.renameSync(file.path);
      }
      expect(locked(first), {big});
    },
  );

  test('a refused build leaves exactly the user freezes locked', () async {
    await open();
    ok(await stores.freezes.freeze([frozen(big, first)]));

    // An input the user froze is refused when named, and nothing the build
    // reserved or excluded for itself is ever persisted as a lock.
    expect(
      err(await build(first, pay(selected: [big]))),
      isA<SyncProtectedInputsFailure>(),
    );
    expect(locked(first), {big});
    expect(
      err(await build(first, pay(exclude: {small}))),
      isA<SyncNoSpendableInputsFailure>(),
    );
    expect(locked(first), {big});
    ok(await build(first, pay()));
    expect(locked(first), {big});
  });

  test('a label without a lock locks the coin before the build', () async {
    await open();
    await labels.inner.freeze([frozen(big, first)]);
    expect(locked(first), isEmpty);

    final spend = ok(await build(first, pay()));

    expect(spend.inputs, [small]);
    expect(locked(first), {big});
  });

  test('a lock without a label gets its label back', () async {
    await open();
    onStore(first, (store) => store.lock(small));
    expect(labels.inner.rows, isEmpty);

    final spend = ok(await build(first, pay()));

    expect(spend.inputs, [big]);
    expect(labels.inner.rows, {frozen(small, first)});
    expect(locked(first), {small});
    expect(
      err(await build(first, pay(selected: [small]))),
      isA<SyncProtectedInputsFailure>(),
    );
  });

  test('a crash between the unlock and the label clear keeps the coin '
      'frozen', () async {
    await open();
    ok(await stores.freezes.freeze([frozen(big, first)]));
    labels.failUnfreeze = true;

    expect(
      err(await stores.freezes.unfreeze([big])),
      isA<SyncStorageFailure>(),
    );

    // The unlock was written, the label stayed: the store is out of step.
    expect(locked(first), isEmpty);
    expect(labels.inner.rows, {frozen(big, first)});
    expect(
      err(await build(first, pay(selected: [big]))),
      isA<SyncProtectedInputsFailure>(),
    );
    // The reconcile of the next build locks it again, and BDK avoids it.
    expect(ok(await build(first, pay())).inputs, [small]);
    expect(locked(first), {big});
  });

  test('opening a store again restores its locks', () async {
    await open();
    ok(await stores.freezes.freeze([frozen(big, first)]));
    onStore(first, (store) => store.unlock(big));
    expect(locked(first), isEmpty);

    ok(
      await stores.writer.create(
        first.key,
        expectedGeneration: await generation(first),
        existingOnly: true,
      ),
    );

    expect(locked(first), {big});
  });

  test('adopting an initialized store invalidates a frame when it persists a freeze', () async {
    await open();
    // Attest the fixture's commonly revealed indices before warming a frame.
    ok(
      await stores.writer.create(
        first.key,
        expectedGeneration: await generation(first),
        existingOnly: true,
      ),
    );
    final sync = Sync.foreground(
      documentsDirectory: dir.path,
      catalog: _Catalog([first]),
      reservedAddresses: NoReservedAddresses(),
      freezes: labels,
      inputReservations: NoInputReservations(),
      connections: FixtureConnections(const []),
    );
    addTearDown(sync.close);
    final wallet = ok(await sync.wallet(first.key));
    final before = ok(await stores.revisions.read(first.key)).stamp;
    expect(
      ok(await wallet.unspent())
          .where((coin) => !coin.frozen)
          .map((coin) => coin.outpoint),
      unorderedEquals([big, small]),
    );
    ok(await labels.inner.freeze([frozen(big, first)]));
    expect(locked(first), isEmpty);

    ok(
      await stores.writer.create(
        first.key,
        expectedGeneration: before.generation,
        existingOnly: true,
      ),
    );

    expect(locked(first), {big});
    ok(await labels.inner.unfreeze([big]));
    expect(labels.inner.rows, isEmpty);
    final after = ok(await stores.revisions.read(first.key)).stamp;
    final candidates = ok(await wallet.unspent())
        .where((coin) => !coin.frozen)
        .map((coin) => coin.outpoint)
        .toSet();
    expect(
      (
        after.revision,
        candidates.contains(big),
        candidates.contains(small),
        candidates.length,
      ),
      (before.revision + 1, false, true, 1),
    );
  });

  test('a busy wallet lease refuses a freeze with nothing written', () async {
    await open();
    final lease = ok(WriterLock.acquire(dir.path, first.key));
    try {
      expect(
        err(await stores.freezes.freeze([frozen(big, first)])),
        isA<SyncBusyFailure>(),
      );
    } finally {
      lease.release();
    }

    expect(labels.inner.rows, isEmpty);
    expect(locked(first), isEmpty);
  });

  test('raw relay guard releases leases but keeps the freeze queue', () async {
    await open(wallets: [first, second]);
    ok(await stores.freezes.freeze([frozen(big, first)]));
    ok(await labels.inner.unfreeze([big]));
    final released = <WalletKey>[];
    (stores.writer as NativeWalletWriterRepository).revisions.onWriteReleased =
        (key) {
          ok(WriterLock.acquire(dir.path, key)).release();
          released.add(key);
        };
    final entered = Completer<void>();
    final release = Completer<void>();
    final guarded = stores.guardRawBitcoinRelay(BitcoinNetwork.regtest, (
      locks,
    ) async {
      entered.complete();
      expect(locks, {big});
      await release.future;
      return const Ok<void, SyncFailure>(null);
    });
    var followingGuardRan = false;
    Future<Result<void, SyncFailure>>? followingGuard;
    try {
      await entered.future.timeout(const Duration(seconds: 5));
      for (final descriptor in [first, second]) {
        ok(WriterLock.acquire(dir.path, descriptor.key)).release();
      }
      followingGuard = stores.freezes.guard((_) {
        followingGuardRan = true;
      });
      await pumpEventQueue();
      expect(followingGuardRan, isFalse);
    } finally {
      release.complete();
      ok(await guarded);
      if (followingGuard != null) ok(await followingGuard);
    }
    expect(followingGuardRan, isTrue);
    final ordered = [first.key, second.key]
      ..sort(
        (a, b) =>
            ok(writerLockPath(dir.path, a))
                .compareTo(ok(writerLockPath(dir.path, b))),
      );
    expect(released, ordered.reversed);
  });

  test('raw relay exceptions propagate after leases are released', () async {
    await open(wallets: [first, second]);
    final failure = Exception('relay outcome unknown');
    await expectLater(
      stores.guardRawBitcoinRelay<void>(BitcoinNetwork.regtest, (_) async {
        for (final wallet in [first, second]) {
          ok(WriterLock.acquire(dir.path, wallet.key)).release();
        }
        throw failure;
      }),
      throwsA(same(failure)),
    );
    ok(await stores.freezes.guard((_) {}));
  });

  test('raw relay refuses a busy later lease and releases the first', () async {
    await open(wallets: [first, second]);
    final ordered = [first, second]
      ..sort(
        (a, b) => nativeWalletStoragePath(
          dir.path,
          a.key,
        ).compareTo(nativeWalletStoragePath(dir.path, b.key)),
      );
    final later = ok(WriterLock.acquire(dir.path, ordered.last.key));
    final released = <WalletKey>[];
    (stores.writer as NativeWalletWriterRepository).revisions.onWriteReleased =
        (key) {
          ok(WriterLock.acquire(dir.path, key)).release();
          released.add(key);
        };
    try {
      expect(
        err(
          await stores.guardRawBitcoinRelay<void>(
            BitcoinNetwork.regtest,
            (_) async => fail('A required writer lease was busy'),
          ),
        ),
        isA<SyncBusyFailure>(),
      );
      ok(WriterLock.acquire(dir.path, ordered.first.key)).release();
      expect(released, [ordered.first.key]);
    } finally {
      later.release();
    }
  });

  test(
    'raw relay guard fails closed if either freeze store is unreadable',
    () async {
      await open();
      Future<Result<void, SyncFailure>> relay(Set<Outpoint> _) async =>
          fail('Unexpected raw relay');
      labels.inner.failure = const SyncStorageFailure();
      expect(
        err(await stores.guardRawBitcoinRelay(BitcoinNetwork.regtest, relay)),
        isA<SyncStorageFailure>(),
      );
      labels.inner.failure = null;
      File(nativeWalletStoragePath(dir.path, first.key)).deleteSync();
      expect(
        err(await stores.guardRawBitcoinRelay(BitcoinNetwork.regtest, relay)),
        isA<SyncNotFoundFailure>(),
      );
    },
  );

  test(
    'a busy wallet lease refuses an unfreeze with nothing written',
    () async {
      await open(wallets: [first, second]);
      ok(await stores.freezes.freeze([frozen(big, first)]));
      final lease = ok(WriterLock.acquire(dir.path, second.key));
      try {
        expect(
          err(await stores.freezes.unfreeze([big])),
          isA<SyncBusyFailure>(),
        );
      } finally {
        lease.release();
      }

      expect(labels.inner.rows, {frozen(big, first)});
      expect(locked(first), {big});
    },
  );

  group('two stores holding the same outpoint', () {
    test('freeze and unfreeze reach both', () async {
      await open(wallets: [first, second]);

      ok(await stores.freezes.freeze([frozen(big, first)]));
      expect(locked(first), {big});
      expect(locked(second), {big});

      ok(await stores.freezes.unfreeze([big]));
      expect(locked(first), isEmpty);
      expect(locked(second), isEmpty);
      expect(labels.inner.rows, isEmpty);
    });

    test(
      'a store missed while busy locks the coin before its next build',
      () async {
        await open(wallets: [first, second]);
        final lease = ok(WriterLock.acquire(dir.path, second.key));
        try {
          ok(await stores.freezes.freeze([frozen(big, first)]));
        } finally {
          lease.release();
        }
        expect(locked(first), {big});
        expect(locked(second), isEmpty);

        final spend = ok(await build(second, pay()));

        expect(spend.inputs, [small]);
        expect(locked(second), {big});
      },
    );
  });
}
