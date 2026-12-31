import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:overview/overview.dart';
import 'package:preferences/preferences.dart' show PreferencesMissingFailure;
import 'package:primitives/primitives.dart';
import 'package:swaps/swaps.dart'
    show Swap, SwapServerConnection, SwapStatus, SwapType;
import 'package:sync/sync.dart' show WalletKey;

import '../support/overview_home_harness.dart';

OverviewHomeRow rowOf(OverviewHomeState state, String id) =>
    state.rows.singleWhere((row) => row.selection.key.id == id);

Swap pendingSwap(String id) => Swap.lnSend(
  id: id,
  keyIndex: 0,
  type: SwapType.liquidToLightning,
  status: SwapStatus.pending,
  network: LiquidNetwork.regtest,
  creationTime: DateTime.utc(2026, 1, 1),
  sendWalletId: 'liquid',
  invoice: 'lnbc1example',
  paymentAddress: 'lq1example',
  paymentAmount: 10000,
);

void main() {
  late OverviewHomeHarness h;

  setUp(() => h = OverviewHomeHarness());
  tearDown(() async => h.close());

  final bitcoinKey = WalletKey(
    id: 'btc:regtest',
    network: BitcoinNetwork.regtest,
  );
  final liquidKey = WalletKey(
    id: 'liquid:regtest',
    network: LiquidNetwork.regtest,
  );

  test(
    'backup activation ignores early events and reads current defaults once',
    () async {
      h.automaticBackupStart = false;
      h.manualBackups = true;
      h.physicalBackups.addAll({'first': true, 'second': false});
      h.source.publish(
        snapshot(OverviewCatalogueStatus.ready, [
          homeWallet('first', isDefault: true, balanceSat: 10),
        ]),
      );
      h.finished.add(bitcoinKey);
      h.source.publish(
        snapshot(OverviewCatalogueStatus.ready, [
          homeWallet('second', isDefault: true, balanceSat: 10),
        ]),
      );
      await flushEvents();
      expect(h.backupReadsStarted, 0);
      expect(h.physicalBackupReads, isEmpty);

      h.controller.startBackupChecks();
      h.controller.startBackupChecks();
      await flushEvents();
      expect(h.backupReadsStarted, 1);
      expect(h.backupReads, hasLength(1));
      expect(h.physicalBackupReads, ['second']);
      expect(h.sync.triggers, isEmpty);

      h.backupReads.single.complete(true);
      await flushEvents();
      expect(h.controller.current.backupCard, isTrue);
      expect(h.controller.current.backupWarning, isTrue);
    },
  );

  test('backup activation after close is inert', () async {
    h.automaticBackupStart = false;
    await h.controller.close();
    h.controller.startBackupChecks();
    await expectLater(h.controller.verifyBackup(), completes);
    expect(h.backupReadsStarted, 0);
    expect(h.physicalBackupReads, isEmpty);
  });

  test(
    'backup card remains due with zero balance and after dismissal',
    () async {
      await h.mount();
      h.source.publish(
        snapshot(OverviewCatalogueStatus.ready, [
          homeWallet('default', isDefault: true, balanceSat: 0),
        ]),
      );
      await flushEvents();
      expect(h.controller.current.backupCard, isTrue);
      expect(h.controller.current.backupWarning, isFalse);
      h.controller.dismissBackupWarning();
      expect(h.controller.current.backupCard, isTrue);
      expect(h.controller.current.backupWarning, isFalse);
    },
  );

  test('unavailable backup answer falls back to unverified default', () async {
    h.backupAnswer = null;
    h.physicalBackups['default'] = false;
    h.source.publish(
      snapshot(OverviewCatalogueStatus.ready, [
        homeWallet('default', isDefault: true, balanceSat: 10),
      ]),
    );
    await flushEvents();
    expect(h.controller.current.backupCard, isTrue);
    expect(h.controller.current.backupWarning, isTrue);
  });

  for (final userRefresh in [true, false]) {
    for (final needed in [true, false]) {
      test(
        'backup reread keeps $needed through '
        '${userRefresh ? 'refresh' : 'sync finish'} until fallback completes',
        () async {
          h.backupAnswer = needed;
          h.physicalBackups[bitcoinKey.id] = needed;
          h.source.publish(
            snapshot(OverviewCatalogueStatus.ready, [
              homeWallet(bitcoinKey.id, isDefault: true, balanceSat: 10),
            ]),
          );
          await flushEvents();
          expect(h.controller.current.backupWarning, needed);

          final emissions = <(bool, bool)>[];
          h.controller.addListener(() {
            final state = h.controller.current;
            emissions.add((state.backupCard, state.backupWarning));
          });
          h.manualBackups = true;
          h.manualPhysicalBackups = true;
          if (userRefresh) {
            await h.controller.refresh();
          } else {
            h.started.add((key: bitcoinKey, runId: 1));
            await flushEvents();
            h.finished.add(bitcoinKey);
          }
          await flushEvents();
          h.backupReads.single.complete(null);
          await flushEvents();
          expect(emissions, isNotEmpty);
          expect(emissions, everyElement((needed, needed)));

          emissions.clear();
          h.pendingPhysicalBackups.single.complete(needed);
          await flushEvents();
          expect(emissions, isNotEmpty);
          expect(emissions, everyElement((!needed, !needed)));

          emissions.clear();
          final pending = h.controller.verifyBackup();
          h.pendingPhysicalBackups.last.complete(!needed);
          await flushEvents();
          expect(emissions, everyElement((!needed, !needed)));
          h.backupReads.last.complete(needed);
          await pending;
          expect(emissions, isNotEmpty);
          expect(emissions, everyElement((needed, needed)));
        },
      );
    }
  }

  test(
    'refresh publishes an in-flight backup decision while sync is pending',
    () async {
      h.backupAnswer = false;
      h.source.publish(
        snapshot(OverviewCatalogueStatus.ready, [
          homeWallet(bitcoinKey.id, isDefault: true, balanceSat: 10),
        ]),
      );
      await flushEvents();
      expect(h.controller.current.backupWarning, isFalse);

      h.manualBackups = true;
      h.manualPhysicalBackups = true;
      final verification = h.controller.verifyBackup();
      h.sync.autoComplete = false;
      final refresh = h.controller.refresh();
      try {
        h.backupReads.single.complete(null);
        await flushEvents();
        h.pendingPhysicalBackups.single.complete(false);
        await verification;
        expect(h.controller.current.isRefreshing, isTrue);
        expect(h.controller.current.backupCard, isTrue);
        expect(h.controller.current.backupWarning, isTrue);
      } finally {
        h.manualBackups = false;
        h.manualPhysicalBackups = false;
        h.sync.completeAt(0, HomeSyncOutcome.completed);
        await refresh;
      }
    },
  );

  for (final change in [
    'wallet',
    'network',
    'member',
    'default',
    'empty',
    'revoked',
  ]) {
    test(
      'backup reread discards decisions and late reads on $change',
      () async {
        final first = homeWallet('first', isDefault: true, balanceSat: 10);
        h.source.publish(snapshot(OverviewCatalogueStatus.ready, [first]));
        await flushEvents();
        expect(h.controller.current.backupWarning, isTrue);
        h.manualBackups = true;
        h.manualPhysicalBackups = true;
        final pending = h.controller.verifyBackup();
        final emissions = <(bool, bool)>[];
        h.controller.addListener(() {
          final state = h.controller.current;
          emissions.add((state.backupCard, state.backupWarning));
        });

        h.source.publish(switch (change) {
          'wallet' => snapshot(OverviewCatalogueStatus.ready, [
            homeWallet('new', isDefault: true, balanceSat: 10),
          ]),
          'network' => snapshot(OverviewCatalogueStatus.ready, [
            homeWallet(
              'first',
              network: BitcoinNetwork.testnet,
              isDefault: true,
              balanceSat: 10,
            ),
          ]),
          'member' => snapshot(OverviewCatalogueStatus.ready, [
            first,
            homeWallet('additional'),
          ]),
          'default' => snapshot(OverviewCatalogueStatus.ready, [
            homeWallet('first', balanceSat: 10),
          ]),
          'empty' => emptySnapshot,
          _ => snapshot(OverviewCatalogueStatus.revoked, []),
        });
        await flushEvents();
        h.backupReads.first.complete(null);
        h.pendingPhysicalBackups.first.complete(false);
        await pending;
        await flushEvents();
        expect(emissions, isNotEmpty);
        expect(emissions, everyElement((false, false)));

        if (change == 'empty' || change == 'revoked') {
          expect(h.backupReads, hasLength(1));
        } else {
          expect(h.backupReads, hasLength(2));
          h.backupReads.last.complete(false);
          // Authoritative RecoverBull answer takes precedence even if the
          // current physical check finishes later and reports unverified.
          if (change != 'default') {
            h.pendingPhysicalBackups.last.complete(false);
          }
          await flushEvents();
          expect(emissions, everyElement((false, false)));
        }
      },
    );
  }

  test(
    'replacement resets backup and uses new default physical facts',
    () async {
      h.backupAnswer = null;
      h.physicalBackups.addAll({'first': false, 'second': true});
      h.source.publish(
        snapshot(OverviewCatalogueStatus.ready, [
          homeWallet('first', isDefault: true, balanceSat: 10),
        ]),
      );
      await flushEvents();
      expect(h.controller.current.backupCard, isTrue);
      h.source.publish(snapshot(OverviewCatalogueStatus.revoked, []));
      await flushEvents();
      expect(h.controller.current.backupCard, isFalse);
      h.source.publish(
        snapshot(OverviewCatalogueStatus.ready, [
          homeWallet('second', isDefault: true, balanceSat: 10),
        ]),
      );
      await flushEvents();
      expect(h.controller.current.backupCard, isFalse);
    },
  );

  test(
    'superseded refresh cannot publish failure or trigger follow-up work',
    () async {
      await h.mount();
      h.sync.autoComplete = false;
      final first = h.controller.refresh();
      final second = h.controller.refresh();
      await flushEvents();
      h.sync.completeAt(1, HomeSyncOutcome.completed);
      await second;
      final reads = h.swaps.reads;
      final backups = h.backupReadsStarted;
      h.sync.completeAt(0, HomeSyncOutcome.failed);
      await first;
      expect(h.controller.current.loadFailure, isNull);
      expect(h.swaps.reads, reads);
      expect(h.backupReadsStarted, backups);
    },
  );

  test(
    'superseding a refresh awaiting swaps does not expose its outcome',
    () async {
      await h.mount();
      h.swaps.manual = true;
      h.sync.outcome = HomeSyncOutcome.failed;
      final first = h.controller.refresh();
      await flushEvents();
      h.sync.outcome = HomeSyncOutcome.completed;
      final second = h.controller.refresh();
      final observed = h.controller.current.loadFailure;
      await flushEvents();
      h.swaps.complete(const Ok([]));
      h.swaps.complete(const Ok([]));
      await first;
      await second;
      expect(observed, isNull);
      expect(h.controller.current.loadFailure, isNull);
    },
  );

  for (final retired in [
    OverviewCatalogueStatus.revoked,
    OverviewCatalogueStatus.replacing,
  ]) {
    test(
      'retired $retired shows no swap card and ignores a late finish',
      () async {
        await h.mount();
        h.source.publish(
          snapshot(OverviewCatalogueStatus.ready, [
            homeWallet('old', isDefault: true, balanceSat: 10),
          ]),
        );
        await flushEvents();
        h.swapServer.emit(SwapServerConnection.connectFailed);
        h.swaps.manual = true;
        final refresh = h.controller.refresh();
        await flushEvents();
        h.source.publish(snapshot(retired, []));
        await flushEvents();
        final retiredReads = h.swaps.reads;
        final retiredBackups = h.backupReadsStarted;
        h.finished.add(WalletKey(id: 'old', network: BitcoinNetwork.regtest));
        await flushEvents();
        expect(h.swaps.reads, retiredReads);
        expect(h.backupReadsStarted, retiredBackups);
        h.source.publish(
          snapshot(OverviewCatalogueStatus.ready, [
            homeWallet('new', isDefault: true, balanceSat: 20),
          ]),
        );
        await flushEvents();
        final reads = h.swaps.reads;
        final backups = h.backupReadsStarted;
        h.finished.add(WalletKey(id: 'old', network: BitcoinNetwork.regtest));
        h.swapServer.emit(SwapServerConnection.connectFailed);
        h.swaps.complete(Ok([pendingSwap('swap')]));
        await refresh;
        await flushEvents();
        expect(h.controller.current.swapServerUnreachable, isFalse);
        expect(h.swaps.reads, reads);
        expect(h.backupReadsStarted, backups);
      },
    );
  }

  test('non-admitted sync finish starts no follow-up work', () async {
    await h.mount();
    h.source.publish(
      snapshot(OverviewCatalogueStatus.ready, [
        homeWallet('known', balanceSat: 10),
      ]),
    );
    await flushEvents();
    final reads = h.swaps.reads;
    final backups = h.backupReadsStarted;
    h.finished.add(WalletKey(id: 'other', network: BitcoinNetwork.regtest));
    await flushEvents();
    expect(h.swaps.reads, reads);
    expect(h.backupReadsStarted, backups);
  });

  test('revoked catalogue retires pending refresh outcome', () async {
    await h.mount();
    h.source.publish(
      snapshot(OverviewCatalogueStatus.ready, [
        homeWallet('default', isDefault: true, balanceSat: 10),
      ]),
    );
    await flushEvents();
    h.sync.autoComplete = false;
    final refresh = h.controller.refresh();
    h.source.publish(snapshot(OverviewCatalogueStatus.revoked, []));
    await flushEvents();
    final reads = h.swaps.reads;
    final backups = h.backupReadsStarted;
    h.sync.completeAt(0, HomeSyncOutcome.failed);
    await refresh;
    expect(h.controller.current.loadFailure, isNull);
    expect(h.swaps.reads, reads);
    expect(h.backupReadsStarted, backups);
  });

  test(
    'backup verification updates state without other refresh work',
    () async {
      h.backupAnswer = false;
      await h.mount();
      h.source.publish(
        snapshot(OverviewCatalogueStatus.ready, [
          homeWallet('btc:regtest', balanceSat: 10),
        ]),
      );
      await flushEvents();
      final swapsBefore = h.swaps.reads;
      expect(h.controller.current.backupCard, isFalse);
      h.backupAnswer = true;
      await h.controller.verifyBackup();
      expect(h.controller.current.backupCard, isTrue);
      expect(h.controller.current.backupWarning, isTrue);
      expect(h.sync.triggers, isEmpty);
      expect(h.swaps.reads, swapsBefore);
    },
  );

  test(
    'controller is a read-only listenable and stays safe after close',
    () async {
      await h.mount();
      var notifications = 0;
      void listener() => notifications++;
      h.controller.addListener(listener);
      h.source.publish(
        snapshot(OverviewCatalogueStatus.ready, [
          homeWallet('btc:regtest', balanceSat: 10),
        ]),
      );
      await flushEvents();
      expect(notifications, greaterThan(0));
      expect(h.controller.value, same(h.controller.current));
      h.controller.removeListener(listener);
      await h.controller.close();
      expect(h.controller.value.totalSat, 10);
      h.controller.addListener(listener);
      h.controller.removeListener(listener);
      await h.controller.verifyBackup();
    },
  );

  test('mount reads a sync pass already in progress', () async {
    h.sync.active = true;
    await h.mount();
    expect(h.controller.current.isSyncPassActive, isTrue);
    h.sync.setActive(false);
    await flushEvents();
    expect(h.controller.current.isSyncPassActive, isFalse);
  });

  test(
    'mount publishes catalogue rows and derives the aggregate total',
    () async {
      await h.mount();
      h.source.publish(
        snapshot(OverviewCatalogueStatus.ready, [
          homeWallet('btc:regtest', label: 'Stored', balanceSat: 100),
          homeWallet(
            'liquid:regtest',
            network: LiquidNetwork.regtest,
            balanceSat: 250,
          ),
        ]),
      );
      await flushEvents();

      final state = h.controller.current;
      expect(state.rows, hasLength(2));
      expect(state.rows.map((row) => row.origin), ['btc', 'liquid']);
      expect(state.rows.first.selection.label, 'Stored');
      expect(state.totalSat, 350);
      expect(state.isLoading, isFalse);
      expect(state.isEmpty, isFalse);
    },
  );

  test('an unknown balance stays unknown, never zero', () async {
    await h.mount();
    h.source.publish(
      snapshot(OverviewCatalogueStatus.ready, [
        homeWallet('btc:regtest', balanceSat: 100),
        homeWallet(
          'liquid:regtest',
          network: LiquidNetwork.regtest,
          balanceSat: null,
        ),
      ]),
    );
    await flushEvents();

    final state = h.controller.current;
    expect(state.totalSat, isNull);
    expect(rowOf(state, 'liquid:regtest').balanceSat, isNull);
  });

  test(
    'sync indicators follow started and finished for known wallets only',
    () async {
      await h.mount();
      h.source.publish(
        snapshot(OverviewCatalogueStatus.ready, [
          homeWallet('btc:regtest', balanceSat: 100),
          homeWallet(
            'liquid:regtest',
            network: LiquidNetwork.regtest,
            balanceSat: 100,
          ),
        ]),
      );
      await flushEvents();

      h.started.add((key: bitcoinKey, runId: 1));
      await flushEvents();
      expect(rowOf(h.controller.current, 'btc:regtest').isSyncing, isTrue);
      expect(rowOf(h.controller.current, 'liquid:regtest').isSyncing, isFalse);

      h.finished.add(bitcoinKey);
      await flushEvents();
      expect(rowOf(h.controller.current, 'btc:regtest').isSyncing, isFalse);

      // A pass for a wallet this catalogue does not hold must not add a row.
      h.started.add((
        key: WalletKey(id: 'ghost:regtest', network: BitcoinNetwork.regtest),
        runId: 2,
      ));
      await flushEvents();
      expect(h.controller.current.rows, hasLength(2));

      h.sync.setActive(true);
      await flushEvents();
      expect(h.controller.current.isSyncPassActive, isTrue);
      h.sync.setActive(false);
      await flushEvents();
      expect(h.controller.current.isSyncPassActive, isFalse);
    },
  );

  test('revocation and replacement retire rows without onboarding', () async {
    await h.mount();
    h.source.publish(
      snapshot(OverviewCatalogueStatus.ready, [
        homeWallet('a:regtest', balanceSat: 10),
      ]),
    );
    await flushEvents();
    expect(h.controller.current.rows, hasLength(1));

    h.source.publish(snapshot(OverviewCatalogueStatus.revoked, const []));
    await flushEvents();
    var state = h.controller.current;
    expect(state.rows, isEmpty);
    expect(state.isLoading, isTrue);
    expect(state.isEmpty, isFalse);

    h.source.publish(snapshot(OverviewCatalogueStatus.replacing, const []));
    await flushEvents();
    expect(h.controller.current.isLoading, isTrue);

    h.source.publish(
      snapshot(OverviewCatalogueStatus.ready, [
        homeWallet('b:regtest', balanceSat: 20),
      ]),
    );
    await flushEvents();
    state = h.controller.current;
    expect(state.rows.map((row) => row.selection.key.id), ['b:regtest']);
    expect(state.totalSat, 20);
    expect(state.isLoading, isFalse);
  });

  test('only an empty catalogue is onboarding', () async {
    await h.mount();
    h.source.publish(emptySnapshot);
    await flushEvents();
    expect(h.controller.current.isEmpty, isTrue);
    expect(h.controller.current.isLoading, isFalse);

    h.source.publish(snapshot(OverviewCatalogueStatus.unreadable, const []));
    await flushEvents();
    expect(h.controller.current.isEmpty, isFalse);
    expect(h.controller.current.loadFailure, OverviewLoadFailure.loadFailed);
  });

  test(
    'partial catalogue retains readable rows and reports the failed load',
    () async {
      await h.mount();
      h.source.publish(
        snapshot(OverviewCatalogueStatus.partial, [
          homeWallet('partial', balanceSat: null),
        ]),
      );
      await flushEvents();
      expect(h.controller.current.rows, hasLength(1));
      expect(h.controller.current.totalSat, isNull);
      expect(h.controller.current.isEmpty, isFalse);
      expect(h.controller.current.loadFailure, OverviewLoadFailure.loadFailed);
    },
  );

  test('Silent joins the total only while visible and configured', () async {
    // Silent payments are a mainnet/testnet capability.
    h.silent
      ..enabled = true
      ..setUp = true
      ..wallet = silentWallet(700, network: BitcoinNetwork.mainnet);
    await h.mount();
    h.source.publish(
      snapshot(OverviewCatalogueStatus.ready, [
        homeWallet('btc', network: BitcoinNetwork.mainnet, balanceSat: 100),
        homeWallet('liquid', network: LiquidNetwork.mainnet, balanceSat: 250),
      ]),
    );
    await flushEvents();

    var state = h.controller.current;
    expect(state.showSilentCard, isTrue);
    expect(state.silent.balanceSat, 700);
    expect(state.silent.configured, isTrue);
    expect(state.totalSat, 1050);

    h.silent.setUp = false;
    await h.controller.refresh();
    await flushEvents();

    state = h.controller.current;
    expect(state.showSilentCard, isFalse);
    expect(state.totalSat, 350);
  });

  test(
    'a failed Silent refresh hides its previously admitted balance',
    () async {
      h.silent
        ..enabled = true
        ..setUp = true
        ..wallet = silentWallet(700, network: BitcoinNetwork.mainnet);
      await h.mount();
      h.source.publish(
        snapshot(OverviewCatalogueStatus.ready, [
          homeWallet('btc', network: BitcoinNetwork.mainnet, balanceSat: 100),
        ]),
      );
      await flushEvents();
      expect(h.controller.current.silent.balanceSat, 700);
      expect(h.controller.current.totalSat, 800);

      h.silent.failRefresh = true;
      await h.controller.refresh();
      await flushEvents();

      expect(h.controller.current.showSilentCard, isFalse);
      expect(h.controller.current.silent.balanceSat, 0);
      expect(h.controller.current.silent.loading, isFalse);
      expect(h.controller.current.totalSat, 100);
    },
  );

  test('a silent wallet on another environment never joins Home', () async {
    await h.mount();
    h.silent
      ..enabled = true
      ..setUp = true
      ..wallet = silentWallet(700, network: BitcoinNetwork.mainnet);
    h.source.publish(
      snapshot(OverviewCatalogueStatus.ready, [
        homeWallet('btc:regtest', balanceSat: 100),
      ]),
    );
    await flushEvents();

    expect(h.controller.current.showSilentCard, isFalse);
    expect(h.controller.current.totalSat, 100);
  });

  test('a stale backup read cannot override the latest answer', () async {
    h.manualBackups = true;
    await h.mount();
    h.source.publish(
      snapshot(OverviewCatalogueStatus.ready, [
        homeWallet('btc:regtest', balanceSat: 100),
      ]),
    );
    await flushEvents();
    expect(h.backupReadsStarted, 1);
    expect(h.controller.current.backupWarning, isFalse);

    await h.controller.refresh();
    await flushEvents();
    expect(h.backupReadsStarted, 2);

    // The later read owns the answer even when the earlier one replies last.
    h.backupReads[1].complete(true);
    await flushEvents();
    expect(h.controller.current.backupWarning, isTrue);

    h.backupReads[0].complete(false);
    await flushEvents();
    expect(h.controller.current.backupWarning, isTrue);
  });

  test(
    'physical backup success ignores an older read for the same default',
    () async {
      // A verified vault can already suppress the warning before any physical
      // backup has been tested.
      h.backupAnswer = false;
      h.source.publish(
        snapshot(OverviewCatalogueStatus.ready, [
          homeWallet(bitcoinKey.id, isDefault: true, balanceSat: 100),
        ]),
      );
      await flushEvents();
      expect(h.controller.current.backupCard, isFalse);
      expect(h.controller.current.backupWarning, isFalse);

      final emissions = <(bool, bool)>[];
      h.controller.addListener(() {
        final state = h.controller.current;
        emissions.add((state.backupCard, state.backupWarning));
      });
      h.backupAnswer = null;
      final beforeWrite = Completer<bool?>();
      h.queuedPhysicalBackupAnswers.add(beforeWrite.future);
      final oldRead = h.controller.verifyBackup();
      await flushEvents();
      expect(h.queuedPhysicalBackupAnswers, isEmpty);

      // The success callback rereads the committed physical verification.
      h.physicalBackups[bitcoinKey.id] = true;
      await h.controller.verifyBackup();
      await flushEvents();
      expect(h.controller.current.backupCard, isFalse);
      expect(h.controller.current.backupWarning, isFalse);
      expect(h.physicalBackupReads, List.filled(3, bitcoinKey.id));
      expect(emissions, isNotEmpty);
      final emissionsAfterSuccess = emissions.length;

      beforeWrite.complete(false);
      await oldRead;
      await flushEvents();
      expect(emissions, hasLength(emissionsAfterSuccess));
      expect(emissions, everyElement((false, false)));
    },
  );

  test(
    'physical backup success stays hidden during the next sync reread',
    () async {
      h.source.publish(
        snapshot(OverviewCatalogueStatus.ready, [
          homeWallet(bitcoinKey.id, isDefault: true, balanceSat: 100),
        ]),
      );
      await flushEvents();
      expect(h.controller.current.backupCard, isTrue);
      expect(h.controller.current.backupWarning, isTrue);

      h.backupAnswer = null;
      h.physicalBackups[bitcoinKey.id] = true;
      await h.controller.verifyBackup();
      expect(h.controller.current.backupCard, isFalse);
      expect(h.controller.current.backupWarning, isFalse);

      final emissions = <(bool, bool)>[];
      h.controller.addListener(() {
        final state = h.controller.current;
        emissions.add((state.backupCard, state.backupWarning));
      });
      final syncPhysical = Completer<bool?>();
      h.queuedPhysicalBackupAnswers.add(syncPhysical.future);
      h.manualBackups = true;
      h.started.add((key: bitcoinKey, runId: 1));
      await flushEvents();
      h.finished.add(bitcoinKey);
      await flushEvents();
      expect(h.backupReads, hasLength(1));
      expect(h.queuedPhysicalBackupAnswers, isEmpty);
      final pendingDecision = (
        h.controller.current.backupCard,
        h.controller.current.backupWarning,
      );

      // An unavailable physical reread is not a decision while the primary
      // read is pending. Keep the warning hidden after physical success.
      syncPhysical.complete(null);
      await flushEvents();
      h.backupReads.single.complete(false);
      await flushEvents();
      expect(pendingDecision, (false, false));
      expect(emissions, isNotEmpty);
      expect(emissions, everyElement((false, false)));
    },
  );

  test(
    'backup warning needs funds and stays dismissed for the session',
    () async {
      await h.mount();
      h.backupAnswer = true;
      h.source.publish(
        snapshot(OverviewCatalogueStatus.ready, [
          homeWallet('btc:regtest', balanceSat: 100),
        ]),
      );
      await flushEvents();
      expect(h.controller.current.backupWarning, isTrue);

      h.controller.dismissBackupWarning();
      expect(h.controller.current.backupWarning, isFalse);

      await h.controller.refresh();
      await flushEvents();
      expect(h.controller.current.backupWarning, isFalse);
    },
  );

  test('a backup warning never sits over an empty wallet', () async {
    await h.mount();
    h.backupAnswer = true;
    h.source.publish(
      snapshot(OverviewCatalogueStatus.ready, [
        homeWallet('btc:regtest', balanceSat: 0),
      ]),
    );
    await flushEvents();
    expect(h.controller.current.totalSat, 0);
    expect(h.controller.current.backupWarning, isFalse);
  });

  test(
    'an empty wallet whose balance reads as unknown mid-sync shows no warning',
    () async {
      await h.mount();
      h.backupAnswer = true;
      h.source.publish(
        snapshot(OverviewCatalogueStatus.ready, [
          homeWallet('btc:regtest', balanceSat: 0),
          homeWallet(
            'liquid:regtest',
            network: LiquidNetwork.regtest,
            balanceSat: 0,
          ),
        ]),
      );
      await flushEvents();
      expect(h.controller.current.backupWarning, isFalse);

      h.source.publish(
        snapshot(OverviewCatalogueStatus.ready, [
          homeWallet('btc:regtest', balanceSat: 0),
          homeWallet(
            'liquid:regtest',
            network: LiquidNetwork.regtest,
            balanceSat: null,
          ),
        ]),
      );
      await flushEvents();
      expect(h.controller.current.totalSat, isNull);
      expect(h.controller.current.backupWarning, isFalse);

      h.source.publish(
        snapshot(OverviewCatalogueStatus.ready, [
          homeWallet('btc:regtest', balanceSat: 0),
          homeWallet(
            'liquid:regtest',
            network: LiquidNetwork.regtest,
            balanceSat: 500,
          ),
        ]),
      );
      await flushEvents();
      expect(h.controller.current.backupWarning, isTrue);
    },
  );

  test('an unknown balance never raises the warning, only the card', () async {
    await h.mount();
    h.backupAnswer = true;
    h.source.publish(
      snapshot(OverviewCatalogueStatus.ready, [
        homeWallet('btc:regtest', balanceSat: null),
      ]),
    );
    await flushEvents();
    expect(h.controller.current.totalSat, isNull);
    expect(h.controller.current.backupWarning, isFalse);
    expect(h.controller.current.backupCard, isTrue);
  });

  test('network warnings follow default electrum outcomes and the proxy diagnostic', () async {
    await h.mount();
    h.source.publish(
      snapshot(OverviewCatalogueStatus.ready, [
        homeWallet('btc:regtest', isDefault: true, balanceSat: 100),
        homeWallet(
          'liquid:regtest',
          network: LiquidNetwork.regtest,
          isDefault: true,
          balanceSat: 100,
        ),
      ]),
    );
    await h.controller.refresh();
    await flushEvents();

    h.emitElectrum(bitcoinKey, isLiquid: false, success: false);
    await flushEvents();
    expect(h.controller.current.networkWarnings, isEmpty);
    expect(h.controller.current.loadFailure, isNull);

    h.emitElectrum(bitcoinKey, isLiquid: false, success: false, runId: 2);
    await flushEvents();
    var warning = h.controller.current.networkWarnings.single;
    expect(warning.reason, ElectrumServerDown.bitcoin);
    expect(warning.action, WalletWarningAction.electrumSettings);
    expect(h.controller.current.loadFailure, isNull);

    h.proxyNeedsAttention = true;
    h.emitElectrum(bitcoinKey, isLiquid: false, success: false, runId: 3);
    await flushEvents();
    warning = h.controller.current.networkWarnings.single;
    expect(warning.action, WalletWarningAction.torSettings);

    h.emitElectrum(liquidKey, isLiquid: true, success: false, runId: 4);

    await flushEvents();
    h.emitElectrum(liquidKey, isLiquid: true, success: false, runId: 5);
    await flushEvents();
    warning = h.controller.current.networkWarnings.single;
    expect(warning.reason, ElectrumServerDown.both);

    h.emitElectrum(bitcoinKey, isLiquid: false, success: true, runId: 6);
    await flushEvents();
    warning = h.controller.current.networkWarnings.single;
    expect(warning.reason, ElectrumServerDown.liquid);

    h.emitElectrum(liquidKey, isLiquid: true, success: true, runId: 7);
    await flushEvents();
    expect(h.controller.current.networkWarnings, isEmpty);
    expect(h.controller.current.loadFailure, isNull);
  });

  test(
    'a syncing default wallet hides its warnings until it resolves',
    () async {
      await h.mount();
      h.source.publish(
        snapshot(OverviewCatalogueStatus.ready, [
          homeWallet('btc:regtest', isDefault: true, balanceSat: 100),
        ]),
      );
      await flushEvents();
      h.emitElectrum(bitcoinKey, isLiquid: false, success: false);
      await flushEvents();
      h.emitElectrum(bitcoinKey, isLiquid: false, success: false, runId: 2);
      await flushEvents();
      expect(h.controller.current.networkWarnings, hasLength(1));

      h.started.add((key: bitcoinKey, runId: 3));
      await flushEvents();
      expect(h.controller.current.networkWarnings, isEmpty);
      expect(h.controller.current.loadFailure, isNull);

      h.finished.add(bitcoinKey);
      h.electrum.add((
        key: bitcoinKey,
        runId: 3,
        isLiquid: false,
        success: false,
      ));
      await flushEvents();
      expect(h.controller.current.networkWarnings, hasLength(1));
      expect(h.controller.current.loadFailure, isNull);
    },
  );

  test('a non-default wallet never raises a warning', () async {
    await h.mount();
    h.source.publish(
      snapshot(OverviewCatalogueStatus.ready, [
        homeWallet('btc:regtest', isDefault: true, balanceSat: 100),
        homeWallet('other', balanceSat: 100),
      ]),
    );
    await flushEvents();
    final other = WalletKey(id: 'other', network: BitcoinNetwork.regtest);
    for (var run = 1; run <= 3; run++) {
      h.emitElectrum(other, isLiquid: false, success: false, runId: run);
      await flushEvents();
    }
    h.sync.outcome = HomeSyncOutcome.failed;
    await h.controller.refresh();
    await flushEvents();
    expect(h.controller.current.networkWarnings, isEmpty);
    expect(h.controller.current.loadFailure, isNull);
  });

  test('a swap the engine settles leaves Home at once and the balances are '
      'read again, without waiting for a wallet sync', () async {
    await h.mount();
    h.source.publish(
      snapshot(OverviewCatalogueStatus.ready, [
        homeWallet('btc:regtest', balanceSat: 100),
      ]),
    );
    await flushEvents();
    final swap = pendingSwap('swap-1');
    h.swaps.result = Ok([swap]);
    h.finished.add(bitcoinKey);
    await flushEvents();
    expect(h.controller.current.ongoingSwaps, hasLength(1));
    final syncsBefore = h.sync.triggers.length;

    h.swaps.result = const Ok([]);
    h.swaps.changes['swap-1']!.add(swap);
    await flushEvents();

    expect(h.controller.current.ongoingSwaps, isEmpty);
    expect(h.sync.triggers.skip(syncsBefore), [SyncTrigger.automatic]);
  });

  test('a retired catalogue stops following its swaps: the next catalogue '
      'starts no sync for them', () async {
    await h.mount();
    h.source.publish(
      snapshot(OverviewCatalogueStatus.ready, [
        homeWallet('old', balanceSat: 100),
      ]),
    );
    await flushEvents();
    h.swaps.result = Ok([pendingSwap('old-swap')]);
    h.finished.add(WalletKey(id: 'old', network: BitcoinNetwork.regtest));
    await flushEvents();
    expect(h.controller.current.ongoingSwaps, hasLength(1));

    h.source.publish(snapshot(OverviewCatalogueStatus.revoked, const []));
    await flushEvents();
    h.swaps.result = const Ok([]);
    h.source.publish(
      snapshot(OverviewCatalogueStatus.ready, [
        homeWallet('new', balanceSat: 100),
      ]),
    );
    await flushEvents();
    final syncsBefore = h.sync.triggers.length;
    h.finished.add(WalletKey(id: 'new', network: BitcoinNetwork.regtest));
    await flushEvents();

    expect(h.sync.triggers.skip(syncsBefore), isEmpty);
  });

  test(
    'replacement never republishes swaps from the retired catalogue',
    () async {
      await h.mount();
      h.source.publish(
        snapshot(OverviewCatalogueStatus.ready, [
          homeWallet('old', balanceSat: 100),
        ]),
      );
      await flushEvents();
      h.swaps.result = Ok([pendingSwap('old-swap')]);
      h.finished.add(WalletKey(id: 'old', network: BitcoinNetwork.regtest));
      await flushEvents();
      expect(h.controller.current.ongoingSwaps, hasLength(1));

      h.source.publish(snapshot(OverviewCatalogueStatus.revoked, const []));
      await flushEvents();
      expect(h.controller.current.ongoingSwaps, isEmpty);

      h.source.publish(
        snapshot(OverviewCatalogueStatus.ready, [
          homeWallet('new', balanceSat: 100),
        ]),
      );
      h.swaps.result = const Err(OngoingSwapsUnavailableFailure());
      h.finished.add(WalletKey(id: 'new', network: BitcoinNetwork.regtest));
      await flushEvents();
      expect(h.controller.current.ongoingSwaps, isEmpty);
    },
  );

  Future<void> answerProxies() async {
    for (var turn = 0; turn < 8; turn++) {
      for (final read in h.proxyReads) {
        if (!read.isCompleted) read.complete(false);
      }
      await flushEvents();
    }
  }

  test(
    'replacement retires a pending Electrum diagnostic and its facts',
    () async {
      final oldKey = WalletKey(id: 'old', network: BitcoinNetwork.regtest);
      final newLiquidKey = WalletKey(
        id: 'new-liquid',
        network: LiquidNetwork.regtest,
      );
      h.manualProxy = true;
      await h.mount();
      h.source.publish(
        snapshot(OverviewCatalogueStatus.ready, [
          homeWallet('old', isDefault: true, balanceSat: 100),
        ]),
      );
      await flushEvents();
      h.emitElectrum(oldKey, isLiquid: false, success: false);
      await flushEvents();
      h.emitElectrum(oldKey, isLiquid: false, success: false, runId: 2);
      await flushEvents();
      expect(h.proxyReads, hasLength(1));

      h.source.publish(snapshot(OverviewCatalogueStatus.replacing, const []));
      await flushEvents();
      h.source.publish(
        snapshot(OverviewCatalogueStatus.ready, [
          homeWallet('new', isDefault: true, balanceSat: 100),
          homeWallet(
            'new-liquid',
            network: LiquidNetwork.regtest,
            isDefault: true,
            balanceSat: 100,
          ),
        ]),
      );
      h.proxyReads.single.complete(false);
      await flushEvents();
      expect(h.controller.current.networkWarnings, isEmpty);
      expect(h.controller.current.loadFailure, isNull);

      h.emitElectrum(newLiquidKey, isLiquid: true, success: false, runId: 3);

      await flushEvents();
      h.emitElectrum(newLiquidKey, isLiquid: true, success: false, runId: 4);
      await flushEvents();
      final warning = h.controller.current.networkWarnings.single;
      expect(warning.reason, ElectrumServerDown.liquid);
      expect(warning.action, WalletWarningAction.electrumSettings);
      expect(h.proxyReads, hasLength(1));
    },
  );

  test(
    'late Electrum results stay excluded after same-key admission',
    () async {
      final key = WalletKey(id: 'same', network: BitcoinNetwork.regtest);
      await h.mount();
      h.source.publish(
        snapshot(OverviewCatalogueStatus.ready, [
          homeWallet('same', isDefault: true, balanceSat: 100),
        ]),
      );
      await flushEvents();
      h.started.add((key: key, runId: 1));
      await flushEvents();

      h.source.publish(snapshot(OverviewCatalogueStatus.revoked, const []));
      await flushEvents();
      h.electrum.add((key: key, runId: 1, isLiquid: false, success: false));
      await flushEvents();
      expect(h.controller.current.networkWarnings, isEmpty);

      h.source.publish(
        snapshot(OverviewCatalogueStatus.ready, [
          homeWallet('same', isDefault: true, balanceSat: 100),
        ]),
      );
      await flushEvents();
      h.electrum.add((key: key, runId: 1, isLiquid: false, success: false));
      await flushEvents();
      h.emitElectrum(key, isLiquid: false, success: false, runId: 2);
      await flushEvents();
      expect(h.controller.current.networkWarnings, isEmpty);

      h.emitElectrum(key, isLiquid: false, success: false, runId: 3);
      await flushEvents();
      expect(
        h.controller.current.networkWarnings.single.reason,
        ElectrumServerDown.bitcoin,
      );
    },
  );

  test('a newer run retires an older pending proxy diagnostic', () async {
    final key = WalletKey(id: 'same', network: BitcoinNetwork.regtest);
    h.manualProxy = true;
    await h.mount();
    h.source.publish(
      snapshot(OverviewCatalogueStatus.ready, [
        homeWallet('same', isDefault: true, balanceSat: 100),
      ]),
    );
    await flushEvents();

    h.emitElectrum(key, isLiquid: false, success: false, runId: 1);

    await flushEvents();
    h.emitElectrum(key, isLiquid: false, success: false, runId: 2);
    await flushEvents();
    expect(h.proxyReads, hasLength(1));
    h.started.add((key: key, runId: 3));
    await flushEvents();
    h.proxyReads.first.complete(false);
    await flushEvents();
    expect(h.controller.current.networkWarnings, isEmpty);

    h.finished.add(key);
    h.electrum.add((key: key, runId: 3, isLiquid: false, success: false));
    await flushEvents();
    expect(h.proxyReads, hasLength(2));
    h.proxyReads.last.complete(false);
    await flushEvents();
    expect(
      h.controller.current.networkWarnings.single.reason,
      ElectrumServerDown.bitcoin,
    );
  });

  test('a retired proxy result cannot contaminate another chain', () async {
    final bitcoin = WalletKey(id: 'btc', network: BitcoinNetwork.regtest);
    final liquid = WalletKey(id: 'liquid', network: LiquidNetwork.regtest);
    h.manualProxy = true;
    await h.mount();
    h.source.publish(
      snapshot(OverviewCatalogueStatus.ready, [
        homeWallet('btc', isDefault: true, balanceSat: 100),
        homeWallet(
          'liquid',
          network: LiquidNetwork.regtest,
          isDefault: true,
          balanceSat: 100,
        ),
      ]),
    );
    await flushEvents();

    h.emitElectrum(bitcoin, isLiquid: false, success: false, runId: 1);

    await flushEvents();
    h.emitElectrum(bitcoin, isLiquid: false, success: false, runId: 2);
    await flushEvents();
    expect(h.proxyReads, hasLength(1));
    h.started.add((key: bitcoin, runId: 3));
    await flushEvents();
    h.proxyReads.first.complete(false);
    await flushEvents();
    expect(h.controller.current.networkWarnings, isEmpty);

    h.emitElectrum(liquid, isLiquid: true, success: false, runId: 4);

    await flushEvents();
    h.emitElectrum(liquid, isLiquid: true, success: false, runId: 5);
    await flushEvents();
    expect(h.proxyReads, hasLength(1));
    expect(
      h.controller.current.networkWarnings.single.reason,
      ElectrumServerDown.liquid,
    );
  });

  test('current failures on both chains combine across a proxy wait', () async {
    final bitcoin = WalletKey(id: 'btc', network: BitcoinNetwork.regtest);
    final liquid = WalletKey(id: 'liquid', network: LiquidNetwork.regtest);
    h.manualProxy = true;
    await h.mount();
    h.source.publish(
      snapshot(OverviewCatalogueStatus.ready, [
        homeWallet('btc', isDefault: true, balanceSat: 100),
        homeWallet(
          'liquid',
          network: LiquidNetwork.regtest,
          isDefault: true,
          balanceSat: 100,
        ),
      ]),
    );
    await flushEvents();

    h.emitElectrum(liquid, isLiquid: true, success: false, runId: 1);
    await flushEvents();
    h.emitElectrum(bitcoin, isLiquid: false, success: false, runId: 2);
    await flushEvents();
    h.emitElectrum(bitcoin, isLiquid: false, success: false, runId: 3);
    await flushEvents();
    expect(h.proxyReads, hasLength(1));
    h.emitElectrum(liquid, isLiquid: true, success: false, runId: 4);
    await answerProxies();
    expect(
      h.controller.current.networkWarnings.single.reason,
      ElectrumServerDown.both,
    );
  });

  test('the swap server warning follows the live connection while a swap '
      'is in progress', () async {
    await h.mount();
    h.source.publish(
      snapshot(OverviewCatalogueStatus.ready, [
        homeWallet('btc:regtest', isDefault: true, balanceSat: 100),
      ]),
    );
    await flushEvents();
    h.swapServer.emit(SwapServerConnection.connectFailed);
    h.swapServer.emit(SwapServerConnection.connectFailed);
    await flushEvents();
    expect(h.controller.current.swapServerUnreachable, isFalse);

    h.swaps.result = Ok([pendingSwap('swap-1')]);
    h.finished.add(bitcoinKey);
    await flushEvents();
    expect(h.controller.current.swapServerUnreachable, isTrue);

    h.swaps.result = const Err(OngoingSwapsUnavailableFailure());
    h.finished.add(bitcoinKey);
    await flushEvents();
    expect(h.controller.current.ongoingSwaps, hasLength(1));
    expect(h.controller.current.swapServerUnreachable, isTrue);

    h.swapServer.emit(SwapServerConnection.connected);
    await flushEvents();
    expect(h.controller.current.swapServerUnreachable, isTrue);

    h.swapServer.emit(SwapServerConnection.closed);
    h.swapServer.emit(
      SwapServerConnection.connected,
      at: DateTime.now().subtract(HomeSwapServerWarning.heldAfter * 2),
    );
    await flushEvents();
    expect(h.controller.current.swapServerUnreachable, isFalse);

    h.swapServer.emit(SwapServerConnection.connectFailed);
    await flushEvents();
    expect(h.controller.current.swapServerUnreachable, isFalse);
  });

  test('a swap server that accepts and drops the socket still warns', () async {
    h.swaps.result = Ok([pendingSwap('swap-1')]);
    await h.mount();
    h.source.publish(
      snapshot(OverviewCatalogueStatus.ready, [
        homeWallet('btc:regtest', isDefault: true, balanceSat: 100),
      ]),
    );
    await flushEvents();
    expect(h.controller.current.ongoingSwaps, hasLength(1));
    for (var attempt = 0; attempt < 2; attempt++) {
      h.swapServer.emit(SwapServerConnection.connected);
      h.swapServer.emit(SwapServerConnection.closed);
    }
    await flushEvents();
    expect(h.controller.current.swapServerUnreachable, isTrue);
  });

  test('a held connection clears the swap server card on its own', () async {
    h.swaps.result = Ok([pendingSwap('swap-1')]);
    await h.mount();
    h.source.publish(
      snapshot(OverviewCatalogueStatus.ready, [
        homeWallet('btc:regtest', isDefault: true, balanceSat: 100),
      ]),
    );
    await flushEvents();
    final start = DateTime.now();
    h.swapServer.emit(
      SwapServerConnection.connectFailed,
      at: start.subtract(const Duration(seconds: 12)),
    );
    h.swapServer.emit(
      SwapServerConnection.connectFailed,
      at: start.subtract(const Duration(seconds: 11)),
    );
    h.swapServer.emit(
      SwapServerConnection.connected,
      at: start.subtract(
        HomeSwapServerWarning.heldAfter - const Duration(milliseconds: 300),
      ),
    );
    await flushEvents();
    expect(h.controller.current.swapServerUnreachable, isTrue);
    await Future<void>.delayed(const Duration(milliseconds: 500));
    await flushEvents();
    expect(h.controller.current.swapServerUnreachable, isFalse);
  });

  test(
    'an online server turns repeated failures into the wallet card only',
    () async {
      h.serverOnline = true;
      await h.mount();
      h.source.publish(
        snapshot(OverviewCatalogueStatus.ready, [
          homeWallet('btc:regtest', isDefault: true, balanceSat: 100),
        ]),
      );
      await flushEvents();
      h.emitElectrum(bitcoinKey, isLiquid: false, success: false);
      await flushEvents();
      expect(h.serverChecks, isEmpty);
      h.emitElectrum(bitcoinKey, isLiquid: false, success: false, runId: 2);
      await flushEvents();
      expect(h.serverChecks, hasLength(1));
      expect(h.controller.current.networkWarnings, isEmpty);
      expect(
        h.controller.current.loadFailure,
        OverviewLoadFailure.balancesMayBeStale,
      );

      h.started.add((key: bitcoinKey, runId: 3));
      await flushEvents();
      expect(h.controller.current.loadFailure, isNull);

      h.finished.add(bitcoinKey);
      h.electrum.add((
        key: bitcoinKey,
        runId: 3,
        isLiquid: false,
        success: true,
      ));
      await flushEvents();
      expect(h.controller.current.loadFailure, isNull);
      expect(h.controller.current.networkWarnings, isEmpty);
    },
  );

  test(
    'an offline server turns repeated failures into the server card only',
    () async {
      await h.mount();
      h.source.publish(
        snapshot(OverviewCatalogueStatus.ready, [
          homeWallet('btc:regtest', isDefault: true, balanceSat: 100),
        ]),
      );
      await flushEvents();
      h.emitElectrum(bitcoinKey, isLiquid: false, success: false);
      await flushEvents();
      h.emitElectrum(bitcoinKey, isLiquid: false, success: false, runId: 2);
      await flushEvents();
      expect(
        h.controller.current.networkWarnings.single.reason,
        ElectrumServerDown.bitcoin,
      );
      expect(h.controller.current.loadFailure, isNull);
    },
  );

  test(
    'a partly loaded list keeps the load card over the wallet card',
    () async {
      h.serverOnline = true;
      await h.mount();
      h.source.publish(
        snapshot(OverviewCatalogueStatus.partial, [
          homeWallet('btc:regtest', isDefault: true, balanceSat: 100),
        ]),
      );
      await flushEvents();
      h.emitElectrum(bitcoinKey, isLiquid: false, success: false);
      await flushEvents();
      h.emitElectrum(bitcoinKey, isLiquid: false, success: false, runId: 2);
      await flushEvents();
      expect(h.controller.current.loadFailure, OverviewLoadFailure.loadFailed);
    },
  );

  test('a failed refresh round alone raises no stale warning', () async {
    await h.mount();
    h.source.publish(
      snapshot(OverviewCatalogueStatus.ready, [
        homeWallet('btc:regtest', isDefault: true, balanceSat: 100),
      ]),
    );
    h.sync.outcome = HomeSyncOutcome.failed;
    await h.controller.refresh();
    await h.controller.refresh();
    await flushEvents();
    expect(h.controller.current.loadFailure, isNull);
    expect(h.controller.current.isRefreshing, isFalse);
  });

  test(
    'automatic refresh is waited for; the user pull retries swaps',
    () async {
      await h.mount();
      h.sync.autoComplete = false;
      h.controller.refreshVisible();
      await flushEvents();
      expect(h.sync.triggers, [SyncTrigger.automatic]);
      expect(h.controller.current.isRefreshing, isTrue);

      var waited = false;
      final waiting = h.controller.waitForRefresh().then((_) => waited = true);
      await flushEvents();
      expect(waited, isFalse);

      h.sync.completeNext(HomeSyncOutcome.completed);
      await waiting;
      await flushEvents();
      expect(h.controller.current.isRefreshing, isFalse);

      await h.controller.waitForRefresh();
      expect(waited, isTrue);

      final pull = h.controller.refresh();
      await flushEvents();
      expect(h.sync.triggers.last, SyncTrigger.user);
      verify(() => h.swapActivity.retryOngoingSwaps()).called(1);
      expect(h.controller.current.isRefreshing, isTrue);

      h.sync.completeNext(HomeSyncOutcome.completed);
      await pull;
      await flushEvents();
      expect(h.controller.current.isRefreshing, isFalse);
    },
  );

  test('a later round owns the indicator when rounds overlap', () async {
    await h.mount();
    h.sync.autoComplete = false;
    h.controller.refreshVisible();
    await flushEvents();
    final pull = h.controller.refresh();
    await flushEvents();
    expect(h.sync.pending, 2);

    // The automatic round settles first; the user round still owns the spinner.
    h.sync.completeNext(HomeSyncOutcome.completed);
    await flushEvents();
    expect(h.controller.current.isRefreshing, isTrue);

    h.sync.completeNext(HomeSyncOutcome.completed);
    await pull;
    await flushEvents();
    expect(h.controller.current.isRefreshing, isFalse);
  });

  test('late sync and swap answers after close change nothing', () async {
    await h.mount();
    h.sync.autoComplete = false;
    h.swaps.manual = true;
    h.source.publish(
      snapshot(OverviewCatalogueStatus.ready, [
        homeWallet('btc:regtest', balanceSat: 100),
      ]),
    );
    await flushEvents();

    h.controller.refreshVisible();
    h.finished.add(bitcoinKey);
    await flushEvents();
    expect(h.sync.pending, 1);

    await h.controller.close();
    expect(h.controller.isClosed, isTrue);

    h.sync.completeNext(HomeSyncOutcome.failed);
    h.swaps.complete(const Ok([]));
    await flushEvents();
    expect(h.controller.isClosed, isTrue);
  });

  test(
    'amount visibility comes from preferences and masks while unknown',
    () async {
      await h.mount();
      expect(h.controller.current.hideAmounts, isNull);

      h.amountPreferences.publish((
        bitcoinUnit: BitcoinUnit.sats,
        hideAmounts: true,
        currencyCode: 'USD',
      ));
      await flushEvents();
      expect(h.controller.current.hideAmounts, isTrue);

      h.amountPreferences.fail(const PreferencesMissingFailure());
      await flushEvents();
      expect(h.controller.current.hideAmounts, isNull);
    },
  );

  test(
    'the Ark scope is the default regtest wallets and their roots',
    () async {
      await h.mount();
      h.source.publish(
        snapshot(OverviewCatalogueStatus.ready, [
          homeWallet(
            'btc:regtest',
            isDefault: true,
            masterFingerprint: Fingerprint('aabbccdd'),
          ),
          homeWallet(
            'liquid:regtest',
            network: LiquidNetwork.regtest,
            isDefault: true,
            masterFingerprint: Fingerprint('11223344'),
          ),
        ]),
      );
      await flushEvents();

      final scope = h.controller.current.arkScope;
      expect(scope, contains('btc:regtest'));
      expect(scope, contains('aabbccdd'));
      expect(scope, isNot(contains('liquid:regtest')));
      expect(scope, isNot(contains('11223344')));
    },
  );
}
