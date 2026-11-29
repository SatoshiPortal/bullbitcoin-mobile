import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:bull_logger/bull_logger.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:overview/overview.dart';
import 'package:overview/setup.dart';
import 'package:primitives/primitives.dart';
import 'package:sync/sync.dart';

typedef _Sync = Future<void> Function(WalletKey key);

SyncCoordinator<WalletKey, SyncFailure> _coordinator(
  List<WalletKey> wallets,
  _Sync sync, {
  SyncFailure? incomplete,
  DateTime Function()? now,
}) => SyncCoordinator<WalletKey, SyncFailure>(
  walletKey: (key) => key,
  classifyFailure: (failure) =>
      (empty: failure is SyncNotFoundFailure, code: failure.logCode),
  now: now,
  getWallets: ({onlyBitcoin, onlyLiquid}) async => Ok(
    WalletRead(
      wallets
          .where(
            (key) => onlyLiquid == true
                ? key.network is LiquidNetwork
                : key.network is BitcoinNetwork,
          )
          .toList(),
      incomplete: incomplete,
    ),
  ),
  syncWallet: (
    key, {
    discover = false,
    allowInitialScan = true,
    reason = SyncReason.auto,
  }) => sync(key),
);

List<WalletKey> _bitcoin(int count) => [
  for (var i = 0; i < count; i++)
    WalletKey(id: 'btc-$i', network: BitcoinNetwork.mainnet),
];

Object _busy() => WalletSnapshotException(SyncBusyFailure());

Object _failed(SyncFailure failure) => WalletSnapshotException(failure);

Future<Object?> _failureOf(Future<void> sync, SyncKind kind) async {
  try {
    await sync;
    return null;
  } on SyncCoordinatorException catch (e) {
    return e.failures[kind];
  }
}

Future<Directory> _replaceLog() async {
  final directory = await Directory.systemTemp.createTemp('overview-fanout-');
  final previous = log;
  log = Logger.replace(directory: directory);
  addTearDown(() async {
    await log.flush();
    log = previous;
    await directory.delete(recursive: true);
  });
  return directory;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final (kind, network) in [
    (SyncKind.bitcoin, BitcoinNetwork.mainnet as Network),
    (SyncKind.liquid, LiquidNetwork.mainnet as Network),
  ]) {
    test(
      'five ${kind.name} wallets are all inside the wallet sync at once',
      () async {
        final wallets = [
          for (var i = 0; i < 5; i++)
            WalletKey(id: '${kind.name}-$i', network: network),
        ];
        final release = Completer<void>();
        final inside = <WalletKey>{};
        var peak = 0;
        final coordinator = _coordinator(wallets, (key) async {
          inside.add(key);
          peak = max(peak, inside.length);
          try {
            await release.future;
          } finally {
            inside.remove(key);
          }
        });
        addTearDown(coordinator.dispose);
        var done = false;
        final sync = coordinator.sync(only: {kind}).then((_) => done = true);
        await pumpEventQueue();
        expect(inside, wallets.toSet());
        expect(done, isFalse);
        release.complete();
        await sync;
        expect(peak, 5);
        expect(inside, isEmpty);
        expect(coordinator.isSyncPassActive, isFalse);
      },
    );
  }

  test('the pass settles only after every wallet has finished', () async {
    final wallets = _bitcoin(2);
    final slow = Completer<void>();
    final error = _failed(const SyncConnectionFailure());
    final entered = <WalletKey>[];
    final coordinator = _coordinator(wallets, (key) async {
      entered.add(key);
      if (key == wallets[0]) throw error;
      await slow.future;
    });
    addTearDown(coordinator.dispose);
    var settled = false;
    final failure = _failureOf(
      coordinator.sync(only: {SyncKind.bitcoin}),
      SyncKind.bitcoin,
    ).whenComplete(() => settled = true);
    await pumpEventQueue();
    expect(entered, wallets);
    expect(settled, isFalse);
    expect(coordinator.isSyncPassActive, isTrue);
    slow.complete();
    expect(await failure, same(error));
    expect(coordinator.isSyncPassActive, isFalse);
  });

  group('failure aggregation', () {
    test('a non-busy failure wins over an earlier busy one', () async {
      await _replaceLog();
      final wallets = _bitcoin(3);
      final busy = _busy();
      final storage = _failed(const SyncStorageFailure());
      final called = <WalletKey>[];
      final coordinator = _coordinator(wallets, (key) async {
        called.add(key);
        if (key == wallets[0]) throw busy;
        if (key == wallets[1]) throw storage;
      });
      addTearDown(coordinator.dispose);
      final failure = await _failureOf(
        coordinator.sync(only: {SyncKind.bitcoin}),
        SyncKind.bitcoin,
      );
      expect(called, wallets);
      expect(failure, same(storage));
      final logs = (await log.readLogs()).join();
      expect(logs, contains('outcome=failed wallets=3 category=storage'));
    });

    test(
      'the first non-busy failure in wallet order wins, not the first in time',
      () async {
        final wallets = _bitcoin(3);
        final early = Completer<void>();
        final late = Completer<void>();
        final second = _failed(const SyncNeedsRepairFailure());
        final third = _failed(const SyncConnectionFailure());
        final called = <WalletKey>[];
        final coordinator = _coordinator(wallets, (key) async {
          called.add(key);
          if (key == wallets[1]) {
            await late.future;
            throw second;
          }
          if (key == wallets[2]) {
            await early.future;
            throw third;
          }
        });
        addTearDown(coordinator.dispose);
        final failure = _failureOf(
          coordinator.sync(only: {SyncKind.bitcoin}),
          SyncKind.bitcoin,
        );
        await pumpEventQueue();
        expect(called, wallets);
        early.complete();
        await pumpEventQueue();
        late.complete();
        expect(await failure, same(second));
      },
    );

    test(
      'when every wallet is busy the pass is busy with the first one',
      () async {
        await _replaceLog();
        final wallets = _bitcoin(3);
        final failures = {for (final key in wallets) key: _busy()};
        final gates = {for (final key in wallets) key: Completer<void>()};
        final called = <WalletKey>[];
        final coordinator = _coordinator(wallets, (key) async {
          called.add(key);
          await gates[key]?.future;
          throw failures[key] ?? StateError('unknown wallet');
        });
        addTearDown(coordinator.dispose);
        final failure = _failureOf(
          coordinator.sync(only: {SyncKind.bitcoin}),
          SyncKind.bitcoin,
        );
        await pumpEventQueue();
        expect(called, wallets);
        for (final key in wallets.reversed) {
          gates[key]?.complete();
          await pumpEventQueue();
        }
        expect(await failure, same(failures[wallets[0]]));
        final logs = (await log.readLogs()).join();
        expect(logs, contains('outcome=busy wallets=3 category=busy'));
      },
    );

    test('a wallet whose sync throws before returning a future fails the pass '
        'and the other wallets still run', () async {
      final wallets = _bitcoin(3);
      final release = Completer<void>();
      final error = StateError('synchronous');
      final finished = <WalletKey>[];
      final coordinator = _coordinator(wallets, (key) {
        if (key == wallets[1]) throw error;
        return release.future.then((_) => finished.add(key));
      });
      addTearDown(coordinator.dispose);
      final failure = _failureOf(
        coordinator.sync(only: {SyncKind.bitcoin}),
        SyncKind.bitcoin,
      );
      await pumpEventQueue();
      release.complete();
      expect(await failure, same(error));
      expect(finished, [wallets[0], wallets[2]]);
      expect(coordinator.isSyncPassActive, isFalse);
    });

    test('a wallet deleted mid-pass fails with not found and leaves the other '
        'wallet committed', () async {
      await _replaceLog();
      final wallets = _bitcoin(2);
      final deleted = Completer<void>();
      final other = Completer<void>();
      final removed = _failed(const SyncNotFoundFailure());
      final inside = <WalletKey>{};
      final committed = <WalletKey>[];
      final coordinator = _coordinator(wallets, (key) async {
        inside.add(key);
        if (key == wallets[0]) {
          await deleted.future;
          throw removed;
        }
        await other.future;
        committed.add(key);
      });
      addTearDown(coordinator.dispose);
      final failure = _failureOf(
        coordinator.sync(only: {SyncKind.bitcoin}),
        SyncKind.bitcoin,
      );
      await pumpEventQueue();
      expect(inside, wallets.toSet());
      deleted.complete();
      await pumpEventQueue();
      expect(committed, isEmpty);
      other.complete();
      expect(await failure, same(removed));
      expect(committed, [wallets[1]]);
      final logs = (await log.readLogs()).join();
      expect(logs, contains('outcome=failed wallets=2 category=not_found'));
    });
  });

  group('throttle', () {
    test('one failed wallet leaves the throttle unstamped', () async {
      final wallets = _bitcoin(3);
      final calls = <WalletKey>[];
      final coordinator = _coordinator(wallets, (key) async {
        calls.add(key);
        if (key == wallets[1]) throw _failed(const SyncConnectionFailure());
      }, now: () => DateTime.utc(2026));
      addTearDown(coordinator.dispose);
      await expectLater(
        coordinator.sync(only: {SyncKind.bitcoin}),
        throwsA(isA<SyncCoordinatorException>()),
      );
      await expectLater(
        coordinator.sync(only: {SyncKind.bitcoin}),
        throwsA(isA<SyncCoordinatorException>()),
      );
      expect(calls, [...wallets, ...wallets]);
    });

    test('a pass where every wallet succeeded stamps the throttle', () async {
      final wallets = _bitcoin(5);
      var now = DateTime.utc(2026);
      final calls = <WalletKey>[];
      final coordinator = _coordinator(
        wallets,
        (key) async => calls.add(key),
        now: () => now,
      );
      addTearDown(coordinator.dispose);
      await coordinator.sync(only: {SyncKind.bitcoin});
      await coordinator.sync(only: {SyncKind.bitcoin});
      expect(calls, hasLength(5));
      now = now.add(const Duration(seconds: 3));
      await coordinator.sync(only: {SyncKind.bitcoin});
      expect(calls, hasLength(10));
    });

    test(
      'an incomplete read fails the pass after every read wallet synced',
      () async {
        final wallets = _bitcoin(3);
        final incomplete = SyncStorageFailure();
        final calls = <WalletKey>[];
        final coordinator = _coordinator(
          wallets,
          (key) async => calls.add(key),
          incomplete: incomplete,
          now: () => DateTime.utc(2026),
        );
        addTearDown(coordinator.dispose);
        expect(
          await _failureOf(
            coordinator.sync(only: {SyncKind.bitcoin}),
            SyncKind.bitcoin,
          ),
          same(incomplete),
        );
        expect(calls, wallets);
        expect(
          await _failureOf(
            coordinator.sync(only: {SyncKind.bitcoin}),
            SyncKind.bitcoin,
          ),
          same(incomplete),
        );
        expect(calls, [...wallets, ...wallets]);
      },
    );
  });

  test('a throwing wallet does not wedge the next pass', () async {
    final wallets = _bitcoin(3);
    var fail = true;
    final calls = <WalletKey>[];
    final coordinator = _coordinator(wallets, (key) async {
      calls.add(key);
      if (fail && key == wallets[0]) {
        throw _failed(const SyncConnectionFailure());
      }
    });
    addTearDown(coordinator.dispose);
    final activity = <bool>[];
    final subscription = coordinator.syncPassActivity.listen(activity.add);
    addTearDown(subscription.cancel);
    await expectLater(
      coordinator.sync(only: {SyncKind.bitcoin}),
      throwsA(isA<SyncCoordinatorException>()),
    );
    fail = false;
    await coordinator
        .sync(only: {SyncKind.bitcoin}, trigger: SyncTrigger.user)
        .timeout(const Duration(seconds: 5));
    expect(calls.skip(calls.length - 3), wallets);
    expect(activity, [true, false, true, false]);
    expect(coordinator.isSyncPassActive, isFalse);
  });
}
