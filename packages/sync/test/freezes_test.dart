import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';
import 'package:sync/src/data/freeze_authority.dart';
import 'package:sync/src/domain/ports/freeze_mirror_port.dart';
import 'package:sync/src/data/wallet_projections.dart';
import 'package:sync/src/public/sync.dart' show walletOver;
import 'package:sync/sync.dart';
import 'package:sync/testing.dart' show MemoryFreezeStore;

import 'support/projection_fakes.dart';

void main() {
  final authorities = <FreezeAuthority>[];

  tearDown(() async {
    for (final authority in authorities) {
      await authority.close();
    }
    authorities.clear();
  });

  FreezeAuthority open(FreezeStorePort store, {FreezeMirrorPort? mirror}) {
    final authority = FreezeAuthority(store, mirror: mirror);
    authorities.add(authority);
    return authority;
  }

  Outpoint outpoint(String c, int vout) => (txId: c * 64, vout: vout);
  FrozenOutpoint row(String c, int vout, String origin) =>
      FrozenOutpoint(outpoint(c, vout), origin: origin);

  T ok<T>(Result<T, SyncFailure> result) => switch (result) {
    Ok(:final value) => value,
    Err(:final failure) => fail('Unexpected ${failure.logCode}'),
  };

  SyncFailure err<T>(Result<T, SyncFailure> result) => switch (result) {
    Ok() => fail('Expected a failure'),
    Err(:final failure) => failure,
  };

  group('mirror', () {
    test('a freeze writes the labels before the native lock', () async {
      final store = MemoryFreezeStore();
      final mirror = _Mirror(store: store);
      final authority = open(store, mirror: mirror);
      expect(ok(await authority.freeze([row('a', 0, 'w')])).value, 1);
      expect(mirror.applied, [
        {outpoint('a', 0)},
      ]);
      expect(mirror.rowsWhenApplied.single, {row('a', 0, 'w')});
      expect(store.rows, {row('a', 0, 'w')});
    });
    test('a failed native lock keeps the freeze and reports it', () async {
      final store = MemoryFreezeStore();
      final mirror = _Mirror(store: store)
        ..applyFailure = const SyncBusyFailure();
      final authority = open(store, mirror: mirror);
      expect(
        err(await authority.freeze([row('a', 0, 'w')])),
        isA<SyncBusyFailure>(),
      );
      expect(store.rows, {row('a', 0, 'w')});
      expect(authority.snapshot?.outpoints, {outpoint('a', 0)});
    });
    test('an unfreeze releases the native lock before the labels', () async {
      final store = MemoryFreezeStore([row('a', 0, 'w')]);
      final mirror = _Mirror(store: store);
      final authority = open(store, mirror: mirror);
      ok(await authority.unfreeze([outpoint('a', 0)]));
      expect(mirror.released, [
        {outpoint('a', 0)},
      ]);
      expect(mirror.rowsWhenReleased.single, {row('a', 0, 'w')});
      // The confirmed release needs no compensation.
      expect(mirror.applied, isEmpty);
      expect(store.rows, isEmpty);
      expect(authority.snapshot?.outpoints, isEmpty);
    });
    test('a failed labels delete replays the native locks', () async {
      final store = MemoryFreezeStore([row('a', 0, 'w')])
        ..unfreezeFailure = const SyncStorageFailure();
      final mirror = _Mirror(store: store);
      final authority = open(store, mirror: mirror);
      ok(await authority.read());

      expect(
        err(await authority.unfreeze([outpoint('a', 0)])),
        isA<SyncStorageFailure>(),
      );

      expect(mirror.released, [
        {outpoint('a', 0)},
      ]);
      // The labels were not deleted: the freezes they still hold are replayed
      // so the completed release does not survive on its own.
      expect(mirror.applied, [
        {outpoint('a', 0)},
      ]);
      expect(store.rows, {row('a', 0, 'w')});
      expect(ok(await authority.forbiddenInputs()), {outpoint('a', 0)});
    });
    test(
      'a release that stops early is reconciled before the failure',
      () async {
        final store = MemoryFreezeStore([row('a', 0, 'w')]);
        final mirror = _Mirror(store: store)
          ..releaseFailure = const SyncBusyFailure();
        final authority = open(store, mirror: mirror);
        ok(await authority.read());

        expect(
          err(await authority.unfreeze([outpoint('a', 0)])),
          isA<SyncBusyFailure>(),
        );
        // The stores released before the one that failed are locked again.
        expect(mirror.applied, [
          {outpoint('a', 0)},
        ]);
        expect(store.rows, {row('a', 0, 'w')});
        expect(ok(await authority.forbiddenInputs()), {outpoint('a', 0)});
      },
    );
    test('an unconfirmed replay still keeps the coin frozen', () async {
      final store = MemoryFreezeStore([row('a', 0, 'w')]);
      final mirror = _Mirror(store: store)
        ..releaseFailure = const SyncBusyFailure()
        ..applyFailure = const SyncStorageFailure();
      final authority = open(store, mirror: mirror);
      ok(await authority.read());

      expect(
        err(await authority.unfreeze([outpoint('a', 0)])),
        isA<SyncBusyFailure>(),
      );
      expect(mirror.applied, [
        {outpoint('a', 0)},
      ]);
      // The labels still say frozen; the spend policy keeps refusing until a
      // reconcile can replay them.
      expect(store.rows, {row('a', 0, 'w')});
      expect(authority.snapshot?.outpoints, {outpoint('a', 0)});
      expect(ok(await authority.forbiddenInputs()), {outpoint('a', 0)});
    });
    test('an unconfirmed unfreeze keeps the coin frozen', () async {
      final store = MemoryFreezeStore([row('a', 0, 'w')]);
      final mirror = _Mirror(store: store)
        ..releaseFailure = const SyncBusyFailure();
      final authority = open(store, mirror: mirror);
      ok(await authority.read());
      expect(
        err(await authority.unfreeze([outpoint('a', 0)])),
        isA<SyncBusyFailure>(),
      );
      expect(store.rows, {row('a', 0, 'w')});
      expect(authority.snapshot?.outpoints, {outpoint('a', 0)});
    });
  });
  group('store', () {
    test('a failing store is never an empty one', () async {
      final store = MemoryFreezeStore([row('a', 0, 'w')])
        ..failure = const SyncStorageFailure();
      final authority = open(store);

      expect(err(await authority.read()), isA<SyncStorageFailure>());
      expect(err(await authority.forbiddenInputs()), isA<SyncStorageFailure>());
      expect(
        err(await authority.freeze([row('b', 1, 'w')])),
        isA<SyncStorageFailure>(),
      );
      expect(
        err(await authority.unfreeze([outpoint('a', 0)])),
        isA<SyncStorageFailure>(),
      );
      expect(
        err(await authority.guard((forbidden) => fail('ran'))),
        isA<SyncStorageFailure>(),
      );
      expect(authority.snapshot, isNull);
      expect(authority.failure, isA<SyncStorageFailure>());
      expect(store.rows, {row('a', 0, 'w')});

      // The next use reads again.
      store.failure = null;
      expect(ok(await authority.read()), [row('a', 0, 'w')]);
      expect(authority.snapshot?.outpoints, {outpoint('a', 0)});
      expect(authority.failure, isNull);
    });

    test('a failed read keeps the freezes read before', () async {
      final store = MemoryFreezeStore([row('a', 0, 'w')]);
      final authority = open(store);
      ok(await authority.read());

      store.failure = const SyncStorageFailure();

      expect(err(await authority.read()), isA<SyncStorageFailure>());
      expect(authority.snapshot?.outpoints, {outpoint('a', 0)});
    });

    test('reads every row, empty and multiple origins included', () async {
      final rows = [
        row('a', 0, 'wpkh([0f36572d/84h/1h/0h])'),
        // A second wallet froze the same outpoint.
        row('a', 0, 'tr([0f36572d/86h/1h/0h])'),
        // BIP329 import without a known wallet.
        row('b', 1, ''),
      ];
      final authority = open(MemoryFreezeStore(rows));

      expect(ok(await authority.read()).toSet(), rows.toSet());
      expect(ok(await authority.forbiddenInputs()), {
        outpoint('a', 0),
        outpoint('b', 1),
      });
    });

    test('unfreeze lifts every attribution of the outpoint', () async {
      final store = MemoryFreezeStore([
        row('a', 0, 'one'),
        row('a', 0, ''),
        row('b', 0, 'one'),
      ]);
      final authority = open(store);

      ok(await authority.unfreeze([outpoint('a', 0)]));

      expect(store.rows, {row('b', 0, 'one')});
      expect(authority.snapshot?.outpoints, {outpoint('b', 0)});
    });

    test('each committed change is a new policy revision', () async {
      final authority = open(MemoryFreezeStore());

      final first = ok(await authority.freeze([row('a', 0, '')]));
      final second = ok(await authority.freeze([row('b', 1, 'unknown')]));
      final third = ok(await authority.unfreeze([outpoint('a', 0)]));

      expect(second.value, greaterThan(first.value));
      expect(third.value, greaterThan(second.value));
      expect(authority.snapshot?.revision, third);
    });

    test('a guard holds back freezes until its body returns', () async {
      final store = MemoryFreezeStore([row('a', 0, 'w')]);
      final authority = open(store);
      final release = Completer<void>();
      final guarded = authority.guard((forbidden) async {
        await release.future;
        return forbidden;
      });
      var committed = false;
      final freezing = authority
          .freeze([row('b', 1, 'w')])
          .whenComplete(() => committed = true);
      await pumpEventQueue();

      expect(committed, isFalse);
      release.complete();
      expect(ok(await guarded), {outpoint('a', 0)});
      ok(await freezing);
      expect(store.rows, {row('a', 0, 'w'), row('b', 1, 'w')});
    });
    test('a failed read never runs the guard body', () async {
      final store = MemoryFreezeStore()..failure = const SyncStorageFailure();
      final authority = open(store);
      var ran = false;

      final guarded = await authority.guard((forbidden) => ran = true);

      expect(err(guarded), isA<SyncStorageFailure>());
      expect(ran, isFalse);
    });

    test('an exception of the guard body propagates; freezes go on', () async {
      final store = MemoryFreezeStore();
      final authority = open(store);

      await expectLater(
        authority.guard<void>((forbidden) => throw const FormatException('x')),
        throwsA(isA<FormatException>()),
      );

      ok(await authority.freeze([row('a', 0, 'w')]));
      expect(store.rows, {row('a', 0, 'w')});
    });
  });

  group('wallet coins', () {
    final key = WalletKey(id: 'coins', network: LiquidNetwork.testnet);
    late ScriptedRevisions revisions;
    late WalletProjections projections;

    LiquidCoin coin(String c, int vout) => LiquidCoin(
      outpoint: outpoint(c, vout),
      amountSat: BigInt.from(1000),
      scriptPubkey: '00',
      standardAddress: 's',
      confidentialAddress: 'c',
      blockHeight: 1,
    );

    WalletProjections projectionsOver(FreezePolicy freezes) {
      revisions = ScriptedRevisions(key);
      return projections = WalletProjections(
        revisions: revisions,
        changes: revisions.changes.stream,
        source: _CoinSource([coin('a', 0), coin('b', 1)]),
        freezes: freezes,
      );
    }

    tearDown(() => projections.close());

    test('coins are unavailable, never unfrozen, until a read', () async {
      final store = MemoryFreezeStore([row('a', 0, 'coins')])
        ..failure = const SyncStorageFailure();
      final authority = open(store);
      final wallet = walletOver(projectionsOver(authority), key, 0);
      ok(await wallet.load());
      final seen = <WalletCoins>[];
      final subscription = wallet.coins.watch().listen(seen.add);
      await pumpEventQueue();

      expect(wallet.coins.now.status, ValueStatus.unavailable);
      expect(wallet.coins.now.data, isNull);
      expect(wallet.coins.now.failure, isA<SyncStorageFailure>());
      expect(
        err(await wallet.coins.freeze(outpoint('b', 1))),
        isA<SyncStorageFailure>(),
      );

      store.failure = null;
      ok(await authority.read());
      await pumpEventQueue();

      final coins = wallet.coins.now.data;
      expect(wallet.coins.now.status, ValueStatus.ready);
      expect(
        [for (final c in coins ?? CoinList(const [])) c.frozen],
        [true, false],
      );
      expect(seen.last.data, coins);
      await subscription.cancel();
    });

    test('a committed freeze with failed readback invalidates coins', () async {
      final store = _FailedReadbackStore();
      final authority = open(store);
      final wallet = walletOver(projectionsOver(authority), key, 0);
      ok(await wallet.load());
      ok(await authority.read());
      final subscription = wallet.coins.watch().listen((_) {});
      addTearDown(subscription.cancel);
      await pumpEventQueue();
      expect(wallet.coins.now.status, ValueStatus.ready);

      final point = outpoint('b', 1);
      // The labels kept the freeze, but this call cannot confirm the set it
      // produced: it must not report a success it cannot read back.
      expect(err(await wallet.coins.freeze(point)), isA<SyncStorageFailure>());
      expect(store.committed, [FrozenOutpoint(point, origin: key.id)]);
      await pumpEventQueue();
      expect(wallet.coins.now.status, ValueStatus.unavailable);
      expect(wallet.coins.now.failure, isA<SyncStorageFailure>());
    });
    test(
      'a freeze whose readback failed is published on the next read',
      () async {
        final store = _FailsReadbackOnce();
        final mirror = _Mirror(store: MemoryFreezeStore());
        final authority = open(store, mirror: mirror);
        final point = outpoint('b', 1);
        expect(
          err(await authority.freeze([row('b', 1, key.id)])),
          isA<SyncStorageFailure>(),
        );
        // Durable in the labels, unknown to the policy, not mirrored yet.
        expect(store.rows, {row('b', 1, key.id)});
        expect(authority.snapshot, isNull);
        expect(mirror.applied, isEmpty);
        // The next read republishes the exact committed set; the spend path
        // reconciles the native lock before it selects coins.
        expect(ok(await authority.read()), [row('b', 1, key.id)]);
        expect(authority.snapshot?.outpoints, {point});
        expect(mirror.applied, isEmpty);
      },
    );

    test(
      'a committed unfreeze with failed readback invalidates coins',
      () async {
        final store = _UnreadableAfterChange([row('b', 1, 'w')]);
        final authority = open(store);
        final wallet = walletOver(projectionsOver(authority), key, 0);
        ok(await wallet.load());
        ok(await authority.read());
        final subscription = wallet.coins.watch().listen((_) {});
        addTearDown(subscription.cancel);
        await pumpEventQueue();
        expect(wallet.coins.now.status, ValueStatus.ready);

        expect(await wallet.coins.unfreeze(outpoint('b', 1)), isA<Ok>());

        await pumpEventQueue();
        // The labels are gone but cannot be read back: no coin list may claim
        // what was read before.
        expect(store.rows, isEmpty);
        expect(authority.snapshot, isNull);
        expect(wallet.coins.now.status, ValueStatus.unavailable);
        expect(wallet.coins.now.failure, isA<SyncStorageFailure>());
      },
    );
    test('freeze and unfreeze republish the coins without a reload', () async {
      final authority = open(MemoryFreezeStore());
      final source = _CoinSource([coin('a', 0), coin('b', 1)]);
      revisions = ScriptedRevisions(key);
      projections = WalletProjections(
        revisions: revisions,
        changes: revisions.changes.stream,
        source: source,
        freezes: authority,
      );
      ok(await authority.read());
      final wallet = walletOver(projections, key, 0);
      ok(await wallet.load());
      final seen = <List<bool>>[];
      final subscription = wallet.coins.watch().listen(
        (value) => seen.add([
          for (final c in value.data ?? CoinList(const [])) c.frozen,
        ]),
      );
      await pumpEventQueue();

      ok(await wallet.coins.freeze(outpoint('b', 1)));
      await pumpEventQueue();
      ok(await wallet.coins.unfreeze(outpoint('b', 1)));
      await pumpEventQueue();

      expect(seen, [
        [false, false],
        [false, true],
        [false, false],
      ]);
      expect(source.loads, 1);
      expect(ok(await authority.read()), isEmpty);
      await subscription.cancel();
    });

    test('coins carry their freezes as soon as a load returns', () async {
      final authority = open(MemoryFreezeStore([row('a', 0, 'coins')]));
      final wallet = walletOver(projectionsOver(authority), key, 0);

      ok(await wallet.load());

      expect(wallet.coins.now.status, ValueStatus.ready);
      expect(
        [for (final c in wallet.coins.now.data ?? CoinList(const [])) c.frozen],
        [true, false],
      );
    });

    test('a wallet freeze is attributed to the wallet', () async {
      final authority = open(MemoryFreezeStore());
      final wallet = walletOver(projectionsOver(authority), key, 0);
      ok(await wallet.load());

      ok(await wallet.coins.freeze(outpoint('a', 0)));

      expect(ok(await authority.read()), [row('a', 0, 'coins')]);
      final unspent = ok(await wallet.unspent());
      expect([for (final c in unspent) c.frozen], [true, false]);
    });

    test('a handle ended by a re-import cannot freeze', () async {
      final authority = open(MemoryFreezeStore());
      final wallet = walletOver(projectionsOver(authority), key, 0);
      revisions.reimport();

      expect(
        err(await wallet.coins.freeze(outpoint('a', 0))),
        isA<SyncNotFoundFailure>(),
      );
      expect(ok(await authority.read()), isEmpty);
    });
  });
}

final class _FailedReadbackStore implements FreezeStorePort {
  final committed = <FrozenOutpoint>[];

  @override
  Future<Result<List<FrozenOutpoint>, SyncFailure>> readAll() async =>
      committed.isEmpty ? const Ok([]) : const Err(SyncStorageFailure());

  @override
  Future<Result<void, SyncFailure>> freeze(List<FrozenOutpoint> rows) async {
    committed.addAll(rows);
    return const Ok(null);
  }

  @override
  Future<Result<void, SyncFailure>> unfreeze(List<Outpoint> outpoints) async =>
      fail('Unexpected unfreeze');
}

final class _FailsReadbackOnce implements FreezeStorePort {
  final _rows = <FrozenOutpoint>[];
  var _failed = false;
  Set<FrozenOutpoint> get rows => Set.unmodifiable(_rows);
  @override
  Future<Result<List<FrozenOutpoint>, SyncFailure>> readAll() async {
    if (!_failed) {
      _failed = true;
      return const Err(SyncStorageFailure());
    }
    return Ok(_rows.toList());
  }

  @override
  Future<Result<void, SyncFailure>> freeze(List<FrozenOutpoint> rows) async {
    _rows.addAll(rows);
    return const Ok(null);
  }

  @override
  Future<Result<void, SyncFailure>> unfreeze(List<Outpoint> outpoints) async {
    _rows.removeWhere((row) => outpoints.contains(row.outpoint));
    return const Ok(null);
  }
}

final class _UnreadableAfterChange implements FreezeStorePort {
  final _rows = <FrozenOutpoint>[];
  var unreadable = false;

  _UnreadableAfterChange(Iterable<FrozenOutpoint> rows) {
    _rows.addAll(rows);
  }

  Set<FrozenOutpoint> get rows => Set.unmodifiable(_rows);

  @override
  Future<Result<List<FrozenOutpoint>, SyncFailure>> readAll() async =>
      unreadable ? const Err(SyncStorageFailure()) : Ok(_rows.toList());

  @override
  Future<Result<void, SyncFailure>> freeze(List<FrozenOutpoint> rows) async {
    _rows.addAll(rows);
    unreadable = true;
    return const Ok(null);
  }

  @override
  Future<Result<void, SyncFailure>> unfreeze(List<Outpoint> outpoints) async {
    _rows.removeWhere((row) => outpoints.contains(row.outpoint));
    unreadable = true;
    return const Ok(null);
  }
}

final class _CoinSource implements FrameSource {
  final List<Coin> coins;
  int loads = 0;

  _CoinSource(this.coins);

  @override
  Future<Result<LoadedFrame, SyncFailure>> load(
    WalletKey key,
    WalletFrame? current,
  ) async {
    loads++;
    final frame = ScriptedSource.frame(
      WalletRevision(key: key, generation: 0, revision: 0),
      stale: false,
    );
    return Ok((
      frame: WalletFrame(
        WalletFrameData(
          revision: frame.revision,
          balances: frame.balances,
          coins: CoinList(coins),
          transactions: frame.transactions,
          addresses: frame.addresses,
          ownership: frame.ownership,
        ),
        stale: false,
      ),
      admitted: true,
    ));
  }

  @override
  Future<Result<DerivedAddress, SyncFailure>> derive(
    WalletKey key,
    Keychain keychain,
    int index,
  ) async => const Err(SyncNotFoundFailure());
}

final class _Mirror implements FreezeMirrorPort {
  final MemoryFreezeStore store;
  final List<Set<Outpoint>> applied = [];
  final List<Set<Outpoint>> released = [];
  final List<Set<FrozenOutpoint>> rowsWhenApplied = [];
  final List<Set<FrozenOutpoint>> rowsWhenReleased = [];

  SyncFailure? applyFailure;
  SyncFailure? releaseFailure;

  _Mirror({required this.store});

  @override
  Future<Result<void, SyncFailure>> apply(Set<Outpoint> frozen) async {
    rowsWhenApplied.add(store.rows);
    applied.add(frozen);
    final failure = applyFailure;
    return failure == null ? const Ok(null) : Err(failure);
  }

  @override
  Future<Result<void, SyncFailure>> release(Set<Outpoint> outpoints) async {
    rowsWhenReleased.add(store.rows);
    released.add(outpoints);
    final failure = releaseFailure;
    return failure == null ? const Ok(null) : Err(failure);
  }
}
