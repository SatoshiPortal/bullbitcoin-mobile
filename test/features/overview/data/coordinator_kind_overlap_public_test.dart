import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:bull_logger/bull_logger.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:overview/overview.dart';
import 'package:overview/setup.dart';
import 'package:primitives/primitives.dart';
import 'package:sync/sync.dart';

typedef _Call = ({
  WalletKey key,
  bool discover,
  bool allowInitialScan,
  SyncReason reason,
});

SyncKind _kindOf(WalletKey key) =>
    key.network is LiquidNetwork ? SyncKind.liquid : SyncKind.bitcoin;

SyncCoordinator<WalletKey, SyncFailure> _coordinator(
  List<WalletKey> wallets,
  Future<void> Function(_Call call) sync, {
  Future<void> Function()? syncSwaps,
  Future<void> Function()? syncSp,
  DateTime Function()? now,
  void Function(SyncKind? kind)? onRead,
}) => SyncCoordinator<WalletKey, SyncFailure>(
  walletKey: (key) => key,
  classifyFailure: (failure) =>
      (empty: failure is SyncNotFoundFailure, code: failure.logCode),
  now: now,
  readWallet: (id) async {
    final wallet = wallets.where((key) => key.id == id).firstOrNull;
    return wallet == null ? const Err(SyncNotFoundFailure()) : Ok(wallet);
  },
  getWallets: ({onlyBitcoin, onlyLiquid}) async {
    final kind = onlyBitcoin == true
        ? SyncKind.bitcoin
        : onlyLiquid == true
        ? SyncKind.liquid
        : null;
    onRead?.call(kind);
    return Ok(
      WalletRead(
        wallets.where((key) => kind == null || _kindOf(key) == kind).toList(),
      ),
    );
  },
  syncWallet:
      (
        key, {
        discover = false,
        allowInitialScan = true,
        reason = SyncReason.auto,
      }) => sync((
        key: key,
        discover: discover,
        allowInitialScan: allowInitialScan,
        reason: reason,
      )),
  syncSwaps: syncSwaps,
  syncSp: syncSp,
);

List<WalletKey> _wallets(SyncKind kind, int count) => [
  for (var i = 0; i < count; i++)
    WalletKey(
      id: '${kind.name}-$i',
      network: kind == SyncKind.liquid
          ? LiquidNetwork.mainnet
          : BitcoinNetwork.mainnet,
    ),
];

Future<Directory> _replaceLog() async {
  final directory = await Directory.systemTemp.createTemp('overview-overlap-');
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
  final binding = TestWidgetsFlutterBinding.ensureInitialized();

  setUp(
    () => binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed),
  );
  tearDown(
    () => binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed),
  );

  for (final trigger in SyncTrigger.values) {
    test(
      'five bitcoin and two liquid wallets are all inside the wallet sync at '
      'once on a ${trigger.name} sync',
      () async {
        final wallets = [
          ..._wallets(SyncKind.bitcoin, 5),
          ..._wallets(SyncKind.liquid, 2),
        ];
        final release = Completer<void>();
        final inside = <WalletKey>{};
        var peak = 0;
        final coordinator = _coordinator(wallets, (call) async {
          inside.add(call.key);
          peak = max(peak, inside.length);
          try {
            await release.future;
          } finally {
            inside.remove(call.key);
          }
        });
        addTearDown(coordinator.dispose);
        var done = false;
        final sync = coordinator
            .sync(trigger: trigger)
            .then((_) => done = true);
        await pumpEventQueue();
        expect(inside, wallets.toSet());
        expect(done, isFalse);
        expect(coordinator.isSyncPassActive, isTrue);
        release.complete();
        await sync;
        expect(peak, 7);
        expect(inside, isEmpty);
        expect(coordinator.isSyncPassActive, isFalse);
      },
    );
  }

  for (final (first, second) in [
    (SyncKind.bitcoin, SyncKind.liquid),
    (SyncKind.liquid, SyncKind.bitcoin),
  ]) {
    test(
      'a ${second.name} pass queued right behind a ${first.name} pass overlaps '
      'it and settles on its own',
      () async {
        final wallets = [
          ..._wallets(SyncKind.bitcoin, 1),
          ..._wallets(SyncKind.liquid, 1),
        ];
        final sp = Completer<void>();
        final gates = {
          SyncKind.bitcoin: Completer<void>(),
          SyncKind.liquid: Completer<void>(),
        };
        final inside = <SyncKind>{};
        final coordinator = _coordinator(wallets, (call) async {
          final kind = _kindOf(call.key);
          inside.add(kind);
          try {
            await gates[kind]?.future;
          } finally {
            inside.remove(kind);
          }
        }, syncSp: () => sp.future);
        addTearDown(coordinator.dispose);
        final barrier = coordinator.sync(only: {SyncKind.sp});
        await pumpEventQueue();
        var firstDone = false;
        var secondDone = false;
        final firstSync = coordinator
            .sync(only: {first})
            .then((_) => firstDone = true);
        final secondSync = coordinator
            .sync(only: {second})
            .then((_) => secondDone = true);
        await pumpEventQueue();
        expect(inside, isEmpty);
        sp.complete();
        await barrier;
        await pumpEventQueue();
        expect(inside, {first, second});
        gates[second]?.complete();
        await secondSync;
        expect(secondDone, isTrue);
        expect(firstDone, isFalse);
        expect(inside, {first});
        expect(coordinator.isSyncPassActive, isTrue);
        gates[first]?.complete();
        await firstSync;
        expect(coordinator.isSyncPassActive, isFalse);
      },
    );
  }

  test('swaps queued behind the pair waits until both kinds settle', () async {
    final wallets = [
      ..._wallets(SyncKind.bitcoin, 1),
      ..._wallets(SyncKind.liquid, 1),
    ];
    final gates = {
      SyncKind.bitcoin: Completer<void>(),
      SyncKind.liquid: Completer<void>(),
    };
    final inside = <SyncKind>{};
    var swaps = 0;
    var swapsSawWallets = false;
    final coordinator = _coordinator(
      wallets,
      (call) async {
        final kind = _kindOf(call.key);
        inside.add(kind);
        try {
          await gates[kind]?.future;
        } finally {
          inside.remove(kind);
        }
      },
      syncSwaps: () async {
        swaps++;
        swapsSawWallets |= inside.isNotEmpty;
      },
    );
    addTearDown(coordinator.dispose);
    final sync = coordinator.sync(
      only: {SyncKind.bitcoin, SyncKind.liquid, SyncKind.swaps},
    );
    await pumpEventQueue();
    expect(inside, {SyncKind.bitcoin, SyncKind.liquid});
    expect(swaps, 0);
    gates[SyncKind.liquid]?.complete();
    await pumpEventQueue();
    expect(inside, {SyncKind.bitcoin});
    expect(swaps, 0);
    gates[SyncKind.bitcoin]?.complete();
    await sync;
    expect(swaps, 1);
    expect(swapsSawWallets, isFalse);
  });

  test(
    'liquid does not overtake a swaps pass queued between it and bitcoin',
    () async {
      final wallets = [
        ..._wallets(SyncKind.bitcoin, 1),
        ..._wallets(SyncKind.liquid, 1),
      ];
      final sp = Completer<void>();
      final bitcoin = Completer<void>();
      final swapsGate = Completer<void>();
      final started = <String>[];
      final coordinator = _coordinator(
        wallets,
        (call) async {
          final kind = _kindOf(call.key);
          started.add(kind.name);
          if (kind == SyncKind.bitcoin) await bitcoin.future;
        },
        syncSwaps: () async {
          started.add('swaps');
          await swapsGate.future;
        },
        syncSp: () => sp.future,
      );
      addTearDown(coordinator.dispose);
      final barrier = coordinator.sync(only: {SyncKind.sp});
      await pumpEventQueue();
      final syncs = [
        coordinator.sync(only: {SyncKind.bitcoin}),
        coordinator.sync(only: {SyncKind.swaps}),
        coordinator.sync(only: {SyncKind.liquid}),
      ];
      sp.complete();
      await barrier;
      await pumpEventQueue();
      expect(started, ['bitcoin']);
      bitcoin.complete();
      await pumpEventQueue();
      expect(started, ['bitcoin', 'swaps']);
      swapsGate.complete();
      await Future.wait(syncs);
      expect(started, ['bitcoin', 'swaps', 'liquid']);
    },
  );

  test('a poll queued behind a bitcoin pass does not overlap it', () async {
    final wallets = [
      ..._wallets(SyncKind.bitcoin, 1),
      ..._wallets(SyncKind.liquid, 1),
    ];
    final sp = Completer<void>();
    final bitcoin = Completer<void>();
    final started = <String>[];
    final coordinator = _coordinator(wallets, (call) async {
      started.add(call.allowInitialScan ? call.key.id : 'poll:${call.key.id}');
      if (_kindOf(call.key) == SyncKind.bitcoin) await bitcoin.future;
    }, syncSp: () => sp.future);
    addTearDown(coordinator.dispose);
    final barrier = coordinator.sync(only: {SyncKind.sp});
    await pumpEventQueue();
    final routine = coordinator.sync(only: {SyncKind.bitcoin});
    await pumpEventQueue();
    final poll = coordinator.pollWallet('liquid-0', isActive: () => true);
    await pumpEventQueue();
    sp.complete();
    await barrier;
    await pumpEventQueue();
    expect(started, ['bitcoin-0']);
    bitcoin.complete();
    await Future.wait([routine, poll]);
    expect(started, ['bitcoin-0', 'poll:liquid-0']);
  });

  test(
    'a manual discovery queued behind a bitcoin pass does not overlap it',
    () async {
      final wallets = [
        ..._wallets(SyncKind.bitcoin, 1),
        ..._wallets(SyncKind.liquid, 1),
      ];
      final sp = Completer<void>();
      final bitcoin = Completer<void>();
      final started = <String>[];
      final coordinator = _coordinator(wallets, (call) async {
        started.add(
          call.reason == SyncReason.manual
              ? 'manual:${call.key.id}'
              : call.key.id,
        );
        if (_kindOf(call.key) == SyncKind.bitcoin) await bitcoin.future;
      }, syncSp: () => sp.future);
      addTearDown(coordinator.dispose);
      final barrier = coordinator.sync(only: {SyncKind.sp});
      await pumpEventQueue();
      final routine = coordinator.sync(only: {SyncKind.bitcoin});
      await pumpEventQueue();
      final manual = coordinator.discoverWallet('liquid-0');
      await pumpEventQueue();
      sp.complete();
      await barrier;
      await pumpEventQueue();
      expect(started, ['bitcoin-0']);
      bitcoin.complete();
      await routine;
      expect(await manual, isA<Ok<void, WalletDiscoveryFailure>>());
      expect(started, ['bitcoin-0', 'manual:liquid-0']);
    },
  );

  for (final barrier in ['poll', 'manual']) {
    test('a bitcoin pass queued behind a liquid $barrier does not overlap '
        'it', () async {
      final wallets = [
        ..._wallets(SyncKind.bitcoin, 1),
        ..._wallets(SyncKind.liquid, 1),
      ];
      final sp = Completer<void>();
      final liquid = Completer<void>();
      final started = <String>[];
      final coordinator = _coordinator(wallets, (call) async {
        final label = call.reason == SyncReason.manual
            ? 'manual:${call.key.id}'
            : call.allowInitialScan
            ? call.key.id
            : 'poll:${call.key.id}';
        started.add(label);
        if (_kindOf(call.key) == SyncKind.liquid) await liquid.future;
      }, syncSp: () => sp.future);
      addTearDown(coordinator.dispose);
      final spSync = coordinator.sync(only: {SyncKind.sp});
      await pumpEventQueue();
      final head = barrier == 'poll'
          ? coordinator.pollWallet('liquid-0', isActive: () => true)
          : coordinator.discoverWallet('liquid-0');
      await pumpEventQueue();
      final routine = coordinator.sync(only: {SyncKind.bitcoin});
      await pumpEventQueue();
      sp.complete();
      await spSync;
      await pumpEventQueue();
      expect(started, ['$barrier:liquid-0']);
      liquid.complete();
      await Future.wait([head, routine]);
      expect(started, ['$barrier:liquid-0', 'bitcoin-0']);
    });
  }

  test('swaps, a manual discovery and a poll each run within one cycle while '
      'routine passes are re-requested every cycle', () async {
    final wallets = [
      ..._wallets(SyncKind.bitcoin, 1),
      ..._wallets(SyncKind.liquid, 1),
    ];
    var now = DateTime.utc(2026, 11, 29);
    final pair = Completer<void>();
    final swapsGate = Completer<void>();
    final started = <String>[];
    final pressure = <Future<void>>[];
    late final SyncCoordinator<WalletKey, SyncFailure> coordinator;
    var rounds = 0;
    void requestRoutine() {
      rounds++;
      now = now.add(const Duration(seconds: 3));
      pressure.add(
        coordinator.sync().catchError((Object _) {}).whenComplete(() {
          if (rounds < 4) requestRoutine();
        }),
      );
    }

    coordinator = _coordinator(
      wallets,
      (call) async {
        if (call.reason == SyncReason.manual) {
          started.add('manual:${call.key.id}');
        } else if (!call.allowInitialScan) {
          started.add('poll:${call.key.id}');
        } else {
          started.add(_kindOf(call.key).name);
          await pair.future;
        }
      },
      syncSwaps: () async {
        started.add('swaps');
        await swapsGate.future;
      },
      syncSp: () async {
        started.add('sp');
      },
      now: () => now,
    );
    addTearDown(coordinator.dispose);
    final first = coordinator.sync(
      only: {SyncKind.bitcoin, SyncKind.liquid, SyncKind.swaps},
    );
    await pumpEventQueue();
    final manual = coordinator.discoverWallet('bitcoin-0');
    await pumpEventQueue();
    pair.complete();
    await pumpEventQueue();
    expect(started.last, 'swaps');
    final poll = coordinator.pollWallet('liquid-0', isActive: () => true);
    await pumpEventQueue();
    requestRoutine();
    await pumpEventQueue();
    swapsGate.complete();
    await Future.wait([first, poll]);
    expect(await manual, isA<Ok<void, WalletDiscoveryFailure>>());
    var settled = 0;
    while (settled < pressure.length) {
      settled = pressure.length;
      await Future.wait(pressure);
    }
    expect(started.take(2).toSet(), {'bitcoin', 'liquid'});
    expect(started.sublist(2, 5), [
      'swaps',
      'manual:bitcoin-0',
      'poll:liquid-0',
    ]);
    final cycles = started.sublist(5);
    expect(cycles.where((label) => label == 'sp'), hasLength(4));
    expect(cycles.where((label) => label == 'bitcoin'), hasLength(4));
    expect(cycles.where((label) => label == 'liquid'), hasLength(4));
    expect(
      cycles.where((label) => label.contains(':') || label == 'swaps'),
      isEmpty,
    );
  });

  test(
    'a duplicate request for either kind while the pair runs joins it',
    () async {
      final wallets = [
        ..._wallets(SyncKind.bitcoin, 1),
        ..._wallets(SyncKind.liquid, 1),
      ];
      final release = Completer<void>();
      final reads = <SyncKind?>[];
      final calls = <WalletKey>[];
      final coordinator = _coordinator(wallets, (call) async {
        calls.add(call.key);
        await release.future;
      }, onRead: reads.add);
      addTearDown(coordinator.dispose);
      final pair = coordinator.sync(only: {SyncKind.bitcoin, SyncKind.liquid});
      await pumpEventQueue();
      var bitcoinDone = false;
      var liquidDone = false;
      final bitcoin = coordinator
          .sync(only: {SyncKind.bitcoin})
          .then((_) => bitcoinDone = true);
      final liquid = coordinator
          .sync(only: {SyncKind.liquid})
          .then((_) => liquidDone = true);
      await pumpEventQueue();
      expect(bitcoinDone, isFalse);
      expect(liquidDone, isFalse);
      release.complete();
      await Future.wait([pair, bitcoin, liquid]);
      expect(reads, [SyncKind.bitcoin, SyncKind.liquid]);
      expect(calls, wallets);
    },
  );

  test(
    'a poll while the pair runs joins the running pass of its kind',
    () async {
      final wallets = [
        ..._wallets(SyncKind.bitcoin, 1),
        ..._wallets(SyncKind.liquid, 1),
      ];
      final release = Completer<void>();
      final calls = <_Call>[];
      final coordinator = _coordinator(wallets, (call) async {
        calls.add(call);
        await release.future;
      });
      addTearDown(coordinator.dispose);
      final pair = coordinator.sync(only: {SyncKind.bitcoin, SyncKind.liquid});
      await pumpEventQueue();
      var pollDone = false;
      final poll = coordinator
          .pollWallet('liquid-0', isActive: () => true)
          .then((_) => pollDone = true);
      await pumpEventQueue();
      expect(pollDone, isFalse);
      release.complete();
      await Future.wait([pair, poll]);
      expect(pollDone, isTrue);
      expect(calls.where((call) => !call.allowInitialScan), isEmpty);
      expect(calls.map((call) => call.key), wallets);
    },
  );

  test('requests for the kind still running after its partner settled join '
      'it', () async {
    final wallets = [
      ..._wallets(SyncKind.bitcoin, 1),
      ..._wallets(SyncKind.liquid, 1),
    ];
    final gates = {
      SyncKind.bitcoin: Completer<void>(),
      SyncKind.liquid: Completer<void>(),
    };
    final reads = <SyncKind?>[];
    final calls = <_Call>[];
    final coordinator = _coordinator(wallets, (call) async {
      calls.add(call);
      await gates[_kindOf(call.key)]?.future;
    }, onRead: reads.add);
    addTearDown(coordinator.dispose);
    final pair = coordinator.sync(only: {SyncKind.bitcoin, SyncKind.liquid});
    await pumpEventQueue();
    gates[SyncKind.liquid]?.complete();
    await pumpEventQueue();
    var bitcoinDone = false;
    var pollDone = false;
    final bitcoin = coordinator
        .sync(only: {SyncKind.bitcoin})
        .then((_) => bitcoinDone = true);
    final poll = coordinator
        .pollWallet('bitcoin-0', isActive: () => true)
        .then((_) => pollDone = true);
    await pumpEventQueue();
    expect(bitcoinDone, isFalse);
    expect(pollDone, isFalse);
    gates[SyncKind.bitcoin]?.complete();
    await Future.wait([pair, bitcoin, poll]);
    expect(reads, [SyncKind.bitcoin, SyncKind.liquid]);
    expect(calls.map((call) => call.key), wallets);
  });

  test('a bitcoin discovery queued behind the pair never runs alongside the '
      'running bitcoin pass', () async {
    final wallets = [
      ..._wallets(SyncKind.bitcoin, 1),
      ..._wallets(SyncKind.liquid, 1),
    ];
    var now = DateTime.utc(2026, 11, 29);
    var gates = <SyncKind, Completer<void>>{};
    final calls = <_Call>[];
    var bitcoinInside = 0;
    var bitcoinPeak = 0;
    final coordinator = _coordinator(wallets, (call) async {
      calls.add(call);
      final kind = _kindOf(call.key);
      if (kind == SyncKind.bitcoin) {
        bitcoinInside++;
        bitcoinPeak = max(bitcoinPeak, bitcoinInside);
      }
      try {
        await gates[kind]?.future;
      } finally {
        if (kind == SyncKind.bitcoin) bitcoinInside--;
      }
    }, now: () => now);
    addTearDown(coordinator.dispose);
    await coordinator.sync(only: {SyncKind.bitcoin});
    calls.clear();
    now = now.add(const Duration(seconds: 3));
    gates = {
      SyncKind.bitcoin: Completer<void>(),
      SyncKind.liquid: Completer<void>(),
    };
    final pair = coordinator.sync(only: {SyncKind.bitcoin, SyncKind.liquid});
    await pumpEventQueue();
    final discovery = coordinator.sync(
      only: {SyncKind.bitcoin},
      trigger: SyncTrigger.user,
    );
    await pumpEventQueue();
    gates[SyncKind.liquid]?.complete();
    await pumpEventQueue();
    expect(
      calls.where(
        (call) => _kindOf(call.key) == SyncKind.bitcoin && call.discover,
      ),
      isEmpty,
    );
    gates[SyncKind.bitcoin]?.complete();
    await Future.wait([pair, discovery]);
    expect(bitcoinPeak, 1);
    expect(
      calls
          .where((call) => _kindOf(call.key) == SyncKind.bitcoin)
          .map((call) => call.discover),
      [false, true],
    );
  });

  test(
    'one failed kind leaves the other kind settled and stamped on its own',
    () async {
      await _replaceLog();
      final wallets = [
        ..._wallets(SyncKind.bitcoin, 1),
        ..._wallets(SyncKind.liquid, 1),
      ];
      final now = DateTime.utc(2026, 11, 29);
      final failure = WalletSnapshotException(const SyncConnectionFailure());
      final bitcoin = Completer<void>();
      final liquid = Completer<void>();
      final reads = <SyncKind?>[];
      final coordinator = _coordinator(
        wallets,
        (call) async {
          if (_kindOf(call.key) == SyncKind.bitcoin) {
            await bitcoin.future;
            throw failure;
          }
          await liquid.future;
        },
        now: () => now,
        onRead: reads.add,
      );
      addTearDown(coordinator.dispose);
      final sync = coordinator.sync(only: {SyncKind.bitcoin, SyncKind.liquid});
      await pumpEventQueue();
      liquid.complete();
      await pumpEventQueue();
      bitcoin.complete();
      try {
        await sync;
        fail('expected the bitcoin failure');
      } on SyncCoordinatorException catch (error) {
        expect(error.failures.keys, [SyncKind.bitcoin]);
        expect(error.failures[SyncKind.bitcoin], same(failure));
      }
      reads.clear();
      await expectLater(
        coordinator.sync(only: {SyncKind.bitcoin, SyncKind.liquid}),
        throwsA(isA<SyncCoordinatorException>()),
      );
      expect(reads, [SyncKind.bitcoin]);
      final rows = (await log.readLogs())
          .where((row) => row.contains('Sync pass finished'))
          .toList();
      expect(
        rows.where(
          (row) =>
              row.contains('kind=bitcoin') &&
              row.contains('outcome=failed wallets=1 category=connection'),
        ),
        hasLength(2),
      );
      expect(
        rows.where(
          (row) =>
              row.contains('kind=liquid') &&
              row.contains('outcome=settled wallets=1 category=none'),
        ),
        hasLength(1),
      );
    },
  );

  test('activity stays true from the first pass of the pair to the last queued '
      'item', () async {
    final wallets = [
      ..._wallets(SyncKind.bitcoin, 1),
      ..._wallets(SyncKind.liquid, 1),
    ];
    final gates = {
      SyncKind.bitcoin: Completer<void>(),
      SyncKind.liquid: Completer<void>(),
    };
    final swapsGate = Completer<void>();
    final coordinator = _coordinator(
      wallets,
      (call) async => gates[_kindOf(call.key)]?.future,
      syncSwaps: () => swapsGate.future,
    );
    addTearDown(coordinator.dispose);
    final activity = <bool>[];
    final subscription = coordinator.syncPassActivity.listen(activity.add);
    addTearDown(subscription.cancel);
    final sync = coordinator.sync(
      only: {SyncKind.bitcoin, SyncKind.liquid, SyncKind.swaps},
    );
    await pumpEventQueue();
    expect(coordinator.isSyncPassActive, isTrue);
    gates[SyncKind.liquid]?.complete();
    await pumpEventQueue();
    expect(coordinator.isSyncPassActive, isTrue);
    gates[SyncKind.bitcoin]?.complete();
    await pumpEventQueue();
    expect(coordinator.isSyncPassActive, isTrue);
    swapsGate.complete();
    await sync;
    expect(coordinator.isSyncPassActive, isFalse);
    expect(activity, [true, false]);
  });

  test(
    'a paused app drops requests while the pair runs and resume replays both '
    'kinds together',
    () async {
      final wallets = [
        ..._wallets(SyncKind.bitcoin, 1),
        ..._wallets(SyncKind.liquid, 1),
      ];
      var now = DateTime.utc(2026, 11, 29);
      var release = Completer<void>();
      final inside = <SyncKind>{};
      final reads = <SyncKind?>[];
      final coordinator = _coordinator(
        wallets,
        (call) async {
          final kind = _kindOf(call.key);
          inside.add(kind);
          try {
            await release.future;
          } finally {
            inside.remove(kind);
          }
        },
        now: () => now,
        onRead: reads.add,
      );
      addTearDown(coordinator.dispose);
      final pair = coordinator.sync(only: {SyncKind.bitcoin, SyncKind.liquid});
      await pumpEventQueue();
      binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await coordinator.sync(
        only: {SyncKind.bitcoin, SyncKind.liquid},
        trigger: SyncTrigger.user,
      );
      release.complete();
      await pair;
      expect(reads, [SyncKind.bitcoin, SyncKind.liquid]);
      reads.clear();
      now = now.add(const Duration(seconds: 3));
      release = Completer<void>();
      binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await pumpEventQueue();
      expect(inside, {SyncKind.bitcoin, SyncKind.liquid});
      release.complete();
      await pumpEventQueue();
      expect(reads, [SyncKind.bitcoin, SyncKind.liquid]);
      expect(inside, isEmpty);
      expect(coordinator.isSyncPassActive, isFalse);
    },
  );
}
