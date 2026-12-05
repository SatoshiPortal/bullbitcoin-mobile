import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';
import 'package:sync/src/data/freeze_authority.dart';
import 'package:sync/src/data/wallet_projections.dart';
import 'package:sync/src/public/sync.dart' show walletOver;
import 'package:sync/sync.dart';
import 'package:sync/testing.dart' show MemoryFreezeStore;
import 'package:sync/write.dart';

import 'support/projection_fakes.dart';

void main() {
  final authorities = <FreezeAuthority>[];

  tearDown(() async {
    for (final authority in authorities) {
      await authority.close();
    }
    authorities.clear();
  });

  FreezeAuthority open(FreezeStorePort store) {
    final authority = FreezeAuthority(store);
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

    WalletProjections projectionsOver(
      FreezePolicy freezes, {
      _CoinSource? source,
    }) {
      revisions = source?.revisions ?? ScriptedRevisions(key);
      return projections = WalletProjections(
        revisions: revisions,
        changes: revisions.changes.stream,
        source: source ?? _CoinSource(revisions, [coin('a', 0), coin('b', 1)]),
        freezes: freezes,
      );
    }

    List<Observed<WalletCoins>> views(Wallet wallet) => [
      wallet.coins.all,
      wallet.coins.spendable,
      wallet.coins.frozen,
    ];

    List<CoinList> lists(Wallet wallet) => [
      for (final view in views(wallet))
        switch (view.now) {
          WalletCoins(data: final coins?) => coins,
          final value => fail(
            'Expected coins: ${value.status} ${value.failure}',
          ),
        },
    ];

    tearDown(() => projections.close());

    test(
      'snapshot replay is passive and exposes raw facts before Labels',
      () async {
        final store = MemoryFreezeStore();
        final authority = open(store);
        final source = _CoinSource(ScriptedRevisions(key), [coin('b', 1)]);
        final wallet = walletOver(
          projectionsOver(authority, source: source),
          key,
          0,
        );
        final stream = wallet.snapshots;
        var revisionReads = 0;
        revisions.beforeRead = () => revisionReads++;
        expect(wallet.snapshot, isNull);
        expect(await wallet.snapshots.first, isNull);
        expect(revisionReads, 0);
        expect(source.loads, 0);
        expect(authority.snapshot, isNull);

        // Publish via the same local drain, without Wallet.load's explicit
        // Labels demand. Listening later replays the publication, not null.
        ok(await projections.load(key, 0));
        final native = wallet.snapshot;
        if (native == null) fail('Expected native facts with unknown Labels');
        expect(await stream.first, same(native));
        expect(native.coins, isNull);
        expect(native.ownsOutpoint(outpoint('b', 1)), isNull);
        expect(native.ownsScript(Uint8List(0)), isNull);
        final raw = native.utxos.single as LiquidUtxo;
        final expected = source.coins.single as LiquidCoin;
        expect(raw.outpoint, expected.outpoint);
        expect(raw.amountSat, expected.amountSat);
        expect(raw.scriptPubkey, expected.scriptPubkey);
        expect(raw.standardAddress, expected.standardAddress);
        expect(raw.confidentialAddress, expected.confidentialAddress);
        expect(raw.blockHeight, expected.blockHeight);
        expect(native.utxos.clear, throwsUnsupportedError);

        ok(await authority.read());
        await projections.settlePublication(key);
        final known = wallet.snapshot;
        expect(known?.utxos, same(native.utxos));
        expect(known?.coins?.spendable.single.outpoint, raw.outpoint);
        expect(known?.coins?.frozen, isEmpty);
        expect(source.loads, 1);
      },
    );

    test(
      'final admission discards a superseded partition without remapping',
      () async {
        final point = outpoint('b', 1);
        final authority = open(MemoryFreezeStore());
        final source = _CoinSource(ScriptedRevisions(key), [coin('b', 1)]);
        final wallet = walletOver(
          projectionsOver(authority, source: source),
          key,
          0,
        );
        ok(await wallet.load());
        final first = wallet.snapshot;
        final seen = <WalletSnapshot?>[];
        final replay = Completer<void>();
        addTearDown(
          wallet.snapshots.listen((value) {
            seen.add(value);
            if (!replay.isCompleted) replay.complete();
          }).cancel,
        );
        await replay.future;

        final entered = Completer<void>();
        final release = Completer<void>();
        source.beforePublish = () async {
          entered.complete();
          await release.future;
        };
        revisions.commit();
        final load = wallet.load();
        try {
          await entered.future;
          ok(await authority.freeze([FrozenOutpoint(point, origin: key.id)]));
          expect(wallet.snapshot, same(first));
        } finally {
          release.complete();
        }
        ok(await load);
        await projections.settlePublication(key);
        expect(seen, [first, wallet.snapshot]);
        final publication = wallet.snapshot;
        expect(publication?.balances.totalSat, BigInt.one);
        expect(publication?.coins?.spendable, isEmpty);
        expect(publication?.coins?.frozen.single.outpoint, point);
        expect(wallet.balances.now.data, same(publication?.balances));
        expect(wallet.history.now.data, same(publication?.history));
        expect(wallet.addresses.book.now.data, same(publication?.addresses));
        expect(wallet.coins.all.now.data, same(publication?.coins?.all));
        expect(source.loads, 2);
      },
    );

    for (final (i, name) in ['all', 'spendable', 'frozen'].indexed) {
      test('$name requests cold freezes only when listened to', () async {
        final point = outpoint('a', 0);
        final authority = open(MemoryFreezeStore([row('a', 0, 'coins')]));
        final wallet = walletOver(projectionsOver(authority), key, 0);
        final view = views(wallet)[i];

        expect(view.now.status, ValueStatus.notLoaded);
        final stream = view.stream;
        await pumpEventQueue();
        expect(authority.snapshot, isNull);

        final seen = <WalletCoins>[];
        addTearDown(stream.listen(seen.add).cancel);
        await pumpEventQueue();
        expect(authority.snapshot?.outpoints, {point});
        expect(view.now.status, ValueStatus.notLoaded);
        expect(seen.single.status, ValueStatus.notLoaded);

        final stamp = ok(await wallet.load());
        await pumpEventQueue();
        expect(view.now.status, ValueStatus.ready);
        expect(view.now.revision, stamp);
        expect(seen.last.status, ValueStatus.ready);
        expect(seen.last.revision, stamp);
        expect(seen.last.data, same(view.now.data));
      });
    }

    test('coins are unavailable, never unfrozen, until a read', () async {
      final store = MemoryFreezeStore([row('a', 0, 'coins')])
        ..failure = const SyncStorageFailure();
      final authority = open(store);
      final wallet = walletOver(projectionsOver(authority), key, 0);
      ok(await wallet.load());
      final seen = <WalletCoins>[];
      final subscription = wallet.coins.all.stream.listen(seen.add);
      await pumpEventQueue();

      for (final view in views(wallet)) {
        expect(view.now.status, ValueStatus.unavailable);
        expect(view.now.data, isNull);
        expect(view.now.failure, isA<SyncStorageFailure>());
        expect(view.now.revision, revisions.state.stamp);
      }
      expect(
        err(await wallet.coins.freeze(outpoint('b', 1))),
        isA<SyncStorageFailure>(),
      );

      store.failure = null;
      ok(await authority.read());
      await pumpEventQueue();

      final coins = wallet.coins.all.now.data;
      expect(wallet.coins.all.now.status, ValueStatus.ready);
      expect(
        [for (final c in coins ?? CoinList(const [])) c.frozen],
        [false, true],
      );
      expect(seen.last.data, coins);
      await subscription.cancel();
    });

    test('a committed freeze with failed readback invalidates coins', () async {
      final store = _FailedReadbackStore();
      final authority = open(store);
      final wallet = walletOver(projectionsOver(authority), key, 0);
      ok(await wallet.load());
      final known = wallet.snapshot;
      final viewsBefore = views(wallet);
      final events = [for (final _ in viewsBefore) <WalletCoins>[]];
      for (final (i, view) in viewsBefore.indexed) {
        addTearDown(view.stream.listen(events[i].add).cancel);
        expect(view.now.status, ValueStatus.ready);
      }

      final point = outpoint('b', 1);
      expect(await wallet.coins.freeze(point), isA<Ok>());
      expect(store.committed, [FrozenOutpoint(point, origin: key.id)]);
      expect(wallet.snapshot?.coins, isNull);
      expect(wallet.snapshot?.utxos, same(known?.utxos));
      await pumpEventQueue();
      for (final (i, view) in viewsBefore.indexed) {
        expect(view.now.status, ValueStatus.unavailable);
        expect(view.now.failure, isA<SyncStorageFailure>());
        expect(view.now.data, isNull);
        expect(events[i].last.samePublication(view.now), isTrue);
      }
      store.canReadCommitted = true;
      ok(await authority.read());
      await projections.settlePublication(key);
      expect(wallet.snapshot?.coins?.frozen.single.outpoint, point);
      expect(wallet.snapshot?.utxos, same(known?.utxos));
    });

    test('freeze and unfreeze republish the coins without a reload', () async {
      final authority = open(MemoryFreezeStore());
      final source = _CoinSource(ScriptedRevisions(key), [
        coin('a', 0),
        coin('b', 1),
      ]);
      ok(await authority.read());
      final wallet = walletOver(
        projectionsOver(authority, source: source),
        key,
        0,
      );
      ok(await wallet.load());
      final seen = <List<bool>>[];
      final subscription = wallet.coins.all.stream.listen(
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

    test(
      'one exhaustive partition survives status-only publications',
      () async {
        final nativeLock = outpoint('b', 1);
        final store = MemoryFreezeStore([row('a', 0, 'coins')]);
        final authority = open(store);
        final source = _CoinSource(
          ScriptedRevisions(key),
          [coin('a', 0), coin('b', 1), coin('c', 2)],
          nativeLocks: {nativeLock},
        );
        final wallet = walletOver(
          projectionsOver(authority, source: source),
          key,
          0,
        );
        final events = views(wallet).map((view) => <WalletCoins>[]).toList();
        for (final (i, view) in views(wallet).indexed) {
          addTearDown(view.stream.listen(events[i].add).cancel);
        }
        final alternate = <WalletCoins>[];
        addTearDown(wallet.coins.frozen.stream.listen(alternate.add).cancel);
        await pumpEventQueue();
        expect(
          events.map((events) => events.single.status),
          everyElement(ValueStatus.notLoaded),
        );
        expect(source.loads, 0);

        final revision = ok(await wallet.load());
        final ready = lists(wallet);
        final [all, spendable, frozen] = ready;
        expect(all.map((coin) => (coin.outpoint, coin.frozen)), [
          (outpoint('c', 2), false),
          (outpoint('a', 0), true),
          (nativeLock, true),
        ]);
        expect(spendable.single, same(all[0]));
        expect(frozen[0], same(all[1]));
        expect(frozen[1], same(all[2]));
        expect(wallet.coins.all.now.data, same(all));

        for (final stale in [true, false]) {
          revisions.state = revisions.at(0, 0, syncFailed: stale);
          expect(ok(await wallet.load()), revision);
          for (final (i, view) in views(wallet).indexed) {
            expect(
              view.now.status,
              stale ? ValueStatus.stale : ValueStatus.ready,
            );
            expect(view.now.revision, revision);
            expect(view.now.data, same(ready[i]));
          }
        }
        await pumpEventQueue();
        for (final (i, publications) in events.indexed) {
          expect(publications.map((value) => value.status), [
            ValueStatus.notLoaded,
            ValueStatus.ready,
            ValueStatus.stale,
            ValueStatus.ready,
          ]);
          expect(
            publications.skip(1).map((value) => value.data),
            everyElement(same(ready[i])),
          );
        }
        expect(alternate.last.data, same(frozen));
        expect((await wallet.coins.all.stream.first).data, same(all));

        // A policy change at the same wallet revision rebuilds the partition.
        ok(await wallet.coins.unfreeze(outpoint('a', 0)));
        await projections.settlePublication(key);
        final policyChange = lists(wallet);
        for (final (i, view) in views(wallet).indexed) {
          expect(view.now.revision, revision);
          expect(policyChange[i], isNot(same(ready[i])));
        }
        expect(policyChange[1].map((coin) => coin.outpoint), [
          outpoint('a', 0),
          outpoint('c', 2),
        ]);
        expect(policyChange[2].single.outpoint, nativeLock);

        // Replacing snapshot data rebuilds even equal lists, without emitting
        // a duplicate publication merely because the wallet revision moved.
        await pumpEventQueue();
        final counts = events.map((events) => events.length).toList();
        revisions.commit();
        expect(ok(await wallet.load()), isNot(revision));
        for (final (i, data) in lists(wallet).indexed) {
          expect(data, policyChange[i]);
          expect(data, isNot(same(policyChange[i])));
        }
        await pumpEventQueue();
        expect(events.map((events) => events.length), counts);
      },
    );

    test('coins carry their freezes as soon as a load returns', () async {
      final authority = open(MemoryFreezeStore([row('a', 0, 'coins')]));
      final wallet = walletOver(projectionsOver(authority), key, 0);

      ok(await wallet.load());

      expect(wallet.coins.all.now.status, ValueStatus.ready);
      expect(
        [
          for (final c in wallet.coins.all.now.data ?? CoinList(const []))
            c.frozen,
        ],
        [false, true],
      );
    });

    test('a wallet freeze is attributed to the wallet', () async {
      final authority = open(MemoryFreezeStore());
      final wallet = walletOver(projectionsOver(authority), key, 0);
      ok(await wallet.load());

      ok(await wallet.coins.freeze(outpoint('a', 0)));

      expect(ok(await authority.read()), [row('a', 0, 'coins')]);
      final unspent = ok(await committedCoins(wallet));
      expect([for (final c in unspent) c.frozen], [true, false]);
    });

    test('committed coin reads reflect freeze and unfreeze', () async {
      final authority = open(MemoryFreezeStore());
      final wallet = walletOver(projectionsOver(authority), key, 0);
      ok(await wallet.load());

      expect(ok(await committedSpendable(wallet)).length, 2);

      ok(await wallet.coins.freeze(outpoint('a', 0)));

      final spendable = ok(await committedSpendable(wallet));
      expect([for (final coin in spendable) coin.outpoint], [outpoint('b', 1)]);
      expect(
        ok(await committedCoins(wallet))
            .map((coin) => (coin.outpoint, coin.frozen)),
        [(outpoint('a', 0), true), (outpoint('b', 1), false)],
      );

      ok(await wallet.coins.unfreeze(outpoint('a', 0)));

      expect(ok(await committedSpendable(wallet)).length, 2);
    });

    test('an unreadable freeze policy never yields spendable coins', () async {
      final authority = open(
        MemoryFreezeStore()..failure = const SyncStorageFailure(),
      );
      final wallet = walletOver(projectionsOver(authority), key, 0);
      ok(await wallet.load());

      expect(err(await committedSpendable(wallet)), isA<SyncStorageFailure>());
      expect(err(await committedCoins(wallet)), isA<SyncStorageFailure>());
    });

    test('committed coins reread Labels separately from the wallet snapshot', () async {
      final a = outpoint('a', 0);
      final b = outpoint('b', 1);
      final c = outpoint('c', 2);
      final store = MemoryFreezeStore();
      final source = _CoinSource(
        ScriptedRevisions(key),
        [coin('a', 0), coin('b', 1), coin('c', 2)],
        nativeLocks: {b},
      );
      final wallet = walletOver(
        projectionsOver(open(store), source: source),
        key,
        0,
      );
      final revision = ok(await wallet.load());
      expect(
        err(await committedOwnership(wallet)),
        isA<SyncUnsupportedNetworkFailure>(),
      );
      expect(lists(wallet)[2].single.outpoint, b);

      // Update the underlying labels without publishing through the authority.
      ok(await store.freeze([FrozenOutpoint(a, origin: key.id)]));
      expect(lists(wallet)[2].single.outpoint, b);
      expect(
        ok(await committedCoins(wallet))
            .map((coin) => (coin.outpoint, coin.frozen)),
        [(a, true), (b, true), (c, false)],
      );
      expect(wallet.coins.all.now.revision, revision);

      ok(await store.unfreeze([a]));
      expect(
        ok(await committedSpendable(wallet)).map((coin) => coin.outpoint),
        [a, c],
      );
      await projections.settlePublication(key);
      final known = lists(wallet);
      final publication = wallet.snapshot;
      store.failure = const SyncStorageFailure();
      expect(err(await committedCoins(wallet)), isA<SyncStorageFailure>());
      expect(err(await committedSpendable(wallet)), isA<SyncStorageFailure>());
      expect(wallet.snapshot, same(publication));
      // A plain failed reread does not invalidate a valid observed policy.
      for (final (i, view) in views(wallet).indexed) {
        expect(view.now.status, ValueStatus.ready);
        expect(view.now.data, same(known[i]));
      }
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
  bool canReadCommitted = false;

  @override
  Future<Result<List<FrozenOutpoint>, SyncFailure>> readAll() async =>
      committed.isEmpty || canReadCommitted
      ? Ok(List.of(committed))
      : const Err(SyncStorageFailure());

  @override
  Future<Result<void, SyncFailure>> freeze(List<FrozenOutpoint> rows) async {
    committed.addAll(rows);
    return const Ok(null);
  }

  @override
  Future<Result<void, SyncFailure>> unfreeze(List<Outpoint> outpoints) async =>
      fail('Unexpected unfreeze');
}

final class _CoinSource implements FencedSnapshotSource {
  final ScriptedRevisions revisions;
  final List<Coin> coins;
  final Set<Outpoint> nativeLocks;
  int loads = 0;
  Future<void> Function()? beforePublish;

  _CoinSource(this.revisions, this.coins, {this.nativeLocks = const {}});

  @override
  void Function()? watchLeaseRelease(WalletKey key, void Function() wake) =>
      null;

  @override
  Future<Result<FencedSnapshot, SyncFailure>> loadFenced(
    WalletKey key,
    MappedWalletSnapshot? current,
    WalletCatalogPort? catalogue, {
    void Function()? beforeAdmission,
  }) async => (await load(key, current)).map(
    (loaded) => (
      loaded: loaded,
      fence: (publish) async {
        final barrier = beforePublish;
        beforePublish = null;
        await barrier?.call();
        return publish(revisions.state);
      },
    ),
  );

  @override
  Future<Result<LoadedSnapshot, SyncFailure>> load(
    WalletKey key,
    MappedWalletSnapshot? current,
  ) async {
    loads++;
    final state = revisions.state;
    if (current != null && current.revision == state.stamp) {
      final snapshot = current.stale == state.syncFailed
          ? current
          : MappedWalletSnapshot(current.data, stale: state.syncFailed);
      return Ok((snapshot: snapshot, admitted: true));
    }
    final snapshot = ScriptedSource.snapshot(
      state.stamp,
      stale: state.syncFailed,
    );
    return Ok((
      snapshot: MappedWalletSnapshot(
        WalletSnapshotData(
          revision: snapshot.revision,
          balances: snapshot.balances,
          coins: CoinList(coins),
          transactions: snapshot.transactions,
          addresses: snapshot.addresses,
          ownership: null,
          nativeFreezeLocks: nativeLocks,
        ),
        stale: snapshot.stale,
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
