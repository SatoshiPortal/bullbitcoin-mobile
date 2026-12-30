import 'dart:async';

import 'package:primitives/primitives.dart';
import 'package:silent/src/domain/entities/sp_scan_status.dart';
import 'package:silent/src/domain/silent_failure.dart';
import 'package:silent/src/domain/usecases/get_sp_auto_scan_usecase.dart';
import 'package:silent/src/domain/usecases/get_sp_wallet_usecase.dart';
import 'package:silent/src/domain/usecases/scan_sp_wallet_usecase.dart';
import 'package:silent/src/domain/usecases/sync_sp_wallet_usecase.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../../sp_fakes.dart';

class _MockGetSpWalletUsecase extends Mock implements GetSpWalletUsecase {}

// These cover when the tick asks for the scanner at all. What the scan port
// does with the start is in the repository tests and scanning_switch_test.dart.
void main() {
  const tip = 900000;

  late FakeSpAccountRepository repo;
  late _MockGetSpWalletUsecase getWallet;
  late SyncSpWalletUsecase usecase;
  late FakeSpAutoScanRepository autoScanRepo;
  late bool isForeground;

  SyncSpWalletUsecase build() => SyncSpWalletUsecase(
    repository: repo,
    getSpWalletUsecase: getWallet,
    scanSpWalletUsecase: ScanSpWalletUsecase(
      getSpFeatureGateUsecase: FakeSpFeatureGateUsecase(),
      repository: repo,
      configRepository: FakeSpBackendConfigRepository(),
    ),
    getSpAutoScanUsecase: GetSpAutoScanUsecase(repository: autoScanRepo),
    isForeground: () => isForeground,
  );

  void walletAt(int? lastScannedHeight, {bool hasPendingScan = false}) {
    final wallet = spWallet(
      lastScannedHeight: lastScannedHeight,
      hasPendingScan: hasPendingScan,
    );
    repo.setScanSnapshot(wallet);
    when(() => getWallet.execute()).thenAnswer((_) async => Ok(wallet));
  }

  setUp(() {
    repo = FakeSpAccountRepository();
    getWallet = _MockGetSpWalletUsecase();
    autoScanRepo = FakeSpAutoScanRepository();
    repo.turnScanningOff = () => autoScanRepo.save(isEnabled: false);
    isForeground = true;
    walletAt(tip - 10);
    usecase = build();
  });

  group('SyncSpWalletUsecase asks for the scanner', () {
    test('however far behind the wallet is', () async {
      walletAt(tip - 500000);

      final result = await usecase.execute();

      expect(result, isA<Ok<void, SilentFailure>>());
      expect(repo.startScanCount, 1);
      expect(repo.lastScanWasAutomatic, isTrue);
      expect(autoScanRepo.isEnabledNow, isTrue);
    });

    test('as a start of its own', () async {
      final result = await usecase.execute();

      expect(result, isA<Ok<void, SilentFailure>>());
      expect(repo.startScanCount, 1);
      expect(repo.lastScanWasAutomatic, isTrue);
      expect(
        repo.lastScanStartHeight,
        isNull,
        reason: 'the scanner continues from the stored cursor',
      );
    });

    // How far behind the wallet is plays no part here: only the scan port
    // sees the range bwk is about to scan.
    test('whatever the header tip says, or does not say yet', () async {
      walletAt(tip - 100000);
      repo.chainTipValue = null;

      await usecase.execute();

      expect(repo.startScanCount, 1);
      expect(autoScanRepo.isEnabledNow, isTrue);
    });

    // The scanner ended on a failure; this tick is its retry.
    test('again after it failed', () async {
      repo.scanStatusValue = const SpScanStatus(
        activity: SpScanActivity.retrying,
        failure: SilentBackendUnreachable('down'),
      );

      await usecase.execute();

      expect(repo.startScanCount, 1);
    });

    // The app left and came back before the scanner had ended: nothing else
    // would start it again once it has.
    test('again when the app returns while it is still stopping', () async {
      repo.scanStatusValue = const SpScanStatus(
        activity: SpScanActivity.stopping,
      );

      await usecase.execute();

      expect(repo.startScanCount, 1);
    });

    test('once the app is back in front', () async {
      isForeground = false;
      await usecase.execute();
      isForeground = true;

      await usecase.execute();

      expect(repo.startScanCount, 1);
    });
  });

  group('SyncSpWalletUsecase leaves things as they are', () {
    test('while scanning is off', () async {
      await autoScanRepo.save(isEnabled: false);

      final result = await usecase.execute();

      expect(result, isA<Ok<void, SilentFailure>>());
      expect(repo.startScanCount, 0);
      expect(repo.stopScanCount, 0);
    });

    test('while scanning is off, even with a catch-up to resume', () async {
      await autoScanRepo.save(isEnabled: false);
      walletAt(tip - 2, hasPendingScan: true);

      await usecase.execute();

      expect(repo.startScanCount, 0);
    });

    for (final activity in [
      SpScanActivity.starting,
      SpScanActivity.scanning,
      SpScanActivity.watching,
    ]) {
      test('while the scanner is ${activity.name}', () async {
        repo.scanStatusValue = SpScanStatus(activity: activity);

        await usecase.execute();

        verifyNever(() => getWallet.execute());
        expect(repo.startScanCount, 0);
      });
    }

    test('when the wallet is not set up', () async {
      when(() => getWallet.execute()).thenAnswer((_) async => const Ok(null));

      final result = await usecase.execute();

      expect(result, isA<Ok<void, SilentFailure>>());
      expect(repo.startScanCount, 0);
      expect(autoScanRepo.isEnabledNow, isTrue);
    });

    test('and reports a wallet that could not be read', () async {
      when(() => getWallet.execute())
          .thenAnswer((_) async => const Err(SilentSessionBusy('closing')));

      final result = await usecase.execute();

      expect(result, isA<Err<void, SilentFailure>>());
      expect(repo.startScanCount, 0);
      expect(autoScanRepo.isEnabledNow, isTrue);
    });
  });

  group('SyncSpWalletUsecase and a start the scan port turns down', () {
    // The port turned scanning off rather than start a wallet only the user
    // may start. That is an answer, not a reason to ask again.
    test('takes scanning turned off for an answer', () async {
      walletAt(null);

      final result = await usecase.execute();

      expect(result, isA<Ok<void, SilentFailure>>());
      expect(repo.unaskedRefusals, 1);
      expect(repo.startScanCount, 0);
      expect(autoScanRepo.isEnabledNow, isFalse);
    });

    // A tip, or the end of an earlier scanner, moved the scan state while the
    // start was being decided. Nothing else would decide again: the event
    // that moved it joined this very tick.
    test('decides again when the state moved under it', () async {
      var moved = false;
      repo.beforeScanOnce = () {
        if (moved) return;
        moved = true;
        repo.scanRevisionValue++;
      };

      final result = await usecase.execute();

      expect(result, isA<Ok<void, SilentFailure>>());
      expect(repo.automaticRefusals, 1);
      expect(repo.startScanCount, 1);
    });

    // The status keeps reading "retrying" until the scanner started for the
    // retry has reached the server. It runs all the same, so the tick must not
    // take the unchanged status for a refused start and ask again.
    test('does not ask twice for a retry that was started', () async {
      repo.scanStatusValue = const SpScanStatus(
        activity: SpScanActivity.retrying,
        failure: SilentBackendUnreachable('down'),
      );
      repo.beforeScanOnce = () => repo.isScannerRunningValue = true;

      final result = await usecase.execute();

      expect(result, isA<Ok<void, SilentFailure>>());
      verify(() => getWallet.execute()).called(1);
    });

    test('reports busy when the state never settles', () async {
      repo.beforeScanOnce = () => repo.scanRevisionValue++;

      final result = await usecase.execute();

      expect(
        (result as Err<void, SilentFailure>).failure,
        isA<SilentScanBusy>(),
      );
      expect(repo.automaticRefusals, 3);
      expect(repo.startScanCount, 0);
    });

    test('does not decide again once the app has left the front', () async {
      repo.beforeScanOnce = () {
        repo.scanRevisionValue++;
        isForeground = false;
      };

      final result = await usecase.execute();

      expect(result, isA<Ok<void, SilentFailure>>());
      expect(repo.automaticRefusals, 1);
    });
  });

  group('SyncSpWalletUsecase only runs in the foreground', () {
    test('does not even read the wallet in the background', () async {
      isForeground = false;

      final result = await usecase.execute();

      expect(result, isA<Ok<void, SilentFailure>>());
      verifyNever(() => getWallet.execute());
      expect(repo.startScanCount, 0);
    });

    test(
      'does not start if the app backgrounds while reading the wallet',
      () async {
        final reading = Completer<void>();
        final release = Completer<void>();
        when(() => getWallet.execute()).thenAnswer((_) async {
          reading.complete();
          await release.future;
          return Ok(spWallet(lastScannedHeight: tip - 10));
        });

        final sync = usecase.execute();
        await reading.future;
        isForeground = false;
        release.complete();
        await sync;

        expect(repo.startScanCount, 0);
      },
    );

    test('leaving the foreground stops a scanner that only waits', () async {
      repo.scanStatusValue = const SpScanStatus(
        activity: SpScanActivity.watching,
      );

      await usecase.stopFollowing();

      expect(repo.stopFollowingCalls, 1);
      // Scanning stays on: the scanner starts again on return.
      expect(autoScanRepo.isEnabledNow, isTrue);
    });
  });

  group('SyncSpWalletUsecase serializes ticks', () {
    test('a tick arriving mid-flight joins the one already running', () async {
      // The tip watcher and the sync coordinator drive this independently, and
      // several awaits elapse before the scanner counts as running.
      final gate = Completer<void>();
      when(() => getWallet.execute()).thenAnswer((_) async {
        await gate.future;
        return Ok(spWallet(lastScannedHeight: tip - 10));
      });

      final first = usecase.execute();
      final second = usecase.execute();
      gate.complete();
      final results = await Future.wait([first, second]);

      expect(results.first, isA<Ok<void, SilentFailure>>());
      expect(results.last, isA<Ok<void, SilentFailure>>());
      verify(() => getWallet.execute()).called(1);
      expect(repo.startScanCount, 1);
    });

    test('a tick after the previous one settled runs again', () async {
      await usecase.execute();
      repo.scanStatusValue = SpScanStatus.idle;
      await usecase.execute();

      verify(() => getWallet.execute()).called(2);
    });
  });

  // bwk does not report a tip it reaches one block at a time. The screens
  // measure how far behind the wallet is against it, most of all with
  // scanning off.
  test('a tick reads the tip the header store knows, on or off', () async {
    repo.storeTipValue = tip + 1;
    await autoScanRepo.save(isEnabled: false);

    await usecase.execute();

    expect(repo.refreshChainTipCalls, 1);
    expect(repo.chainTipValue, tip + 1);
    expect(repo.startScanCount, 0);
  });

  // A scanner that waits says so once, with the scan server's tip of that
  // moment. If that server stops advancing, nothing else tells the app that
  // the chain moved on: the wallet would read as synced while it falls behind.
  test('a tick reads it while the scanner waits, too', () async {
    repo.scanStatusValue = const SpScanStatus(
      activity: SpScanActivity.watching,
      to: tip,
    );

    for (var blocks = 1; blocks <= 3; blocks++) {
      repo.storeTipValue = tip + blocks;
      await usecase.execute();
      expect(repo.chainTipValue, tip + blocks);
    }

    expect(repo.refreshChainTipCalls, 3);
    expect(repo.startScanCount, 0);
  });

  test('a tick in the background reads nothing', () async {
    repo.scanStatusValue = const SpScanStatus(
      activity: SpScanActivity.watching,
      to: tip,
    );
    isForeground = false;

    await usecase.execute();

    expect(repo.refreshChainTipCalls, 0);
  });

  test('a tick does not restart the electrum listener', () async {
    await usecase.execute();

    expect(repo.restartElectrumCount, 0);
  });
}
