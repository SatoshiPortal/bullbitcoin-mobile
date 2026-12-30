import 'dart:async';
import 'dart:io';

import 'package:bull_logger/bull_logger.dart';
import 'package:silent/src/data/bwk_sp_account_repository.dart';
import 'package:silent/src/data/datasources/bwk_sp_account_datasource.dart';
import 'package:silent/src/data/datasources/sp_account_files_datasource.dart';
import 'package:silent/src/data/sp_storage_names.dart';
import 'package:silent/src/domain/entities/sp_notification.dart' as dom;
import 'package:silent/src/domain/entities/sp_scan_status.dart';
import 'package:silent/src/domain/entities/sp_tx_draft.dart';
import 'package:silent/src/domain/entities/sp_update.dart';
import 'package:silent/src/domain/entities/sp_wallet.dart';
import 'package:silent/src/domain/silent_failure.dart';
import 'package:rust_bindings/bwk.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:silent/src/domain/sp_config.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/secrets.dart' show Secret, SecretFailure;

import '../sp_fakes.dart';

// Tests for the live-session side of the adapter. No real FFI session is ever
// established: the datasource is injected, so a fake stands in for the Rust
// account and every error the boundary is supposed to map can be thrown at it.
// The account directory has its own adapter and its own test.

/// Stands in for the bwk FFI. [disposeError] models a "dispose timed out",
/// where the inner lock is still held.
class _FakeFfiDatasource extends BwkSpAccountDatasource {
  _FakeFfiDatasource({
    this.session = true,
    this.disposeError,
    this.stopScanError,
    this.restampError,
    this.notifications = const Stream.empty(),
  });

  final Object? disposeError;
  final Object? stopScanError;
  Object? scanError;
  Object? clearScanError;
  final Object? restampError;
  final Stream<SpNotification> notifications;
  bool session;
  int restampCalls = 0;
  int balanceReads = 0;
  int stopCalls = 0;
  int clearCalls = 0;
  int? lastScannedHeightValue;
  BigInt? changeDustThreshold;
  // Holds restartElectrum open until completed, when set.
  Completer<void>? restart;

  @override
  bool get hasSession => session;

  @override
  String spAddress() => 'sp1test';

  @override
  int? lastScannedHeight() => lastScannedHeightValue;

  /// The start height of every scanner bwk was asked for.
  final scanStarts = <int?>[];

  @override
  Future<void> scanContinuous({int? startHeight}) async {
    if (scanError case final error?) throw error;
    scanStarts.add(startHeight);
  }

  int? headerTipValue;
  int headerTipReads = 0;

  @override
  Future<int?> headerTip() async {
    headerTipReads++;
    return headerTipValue;
  }

  @override
  Future<void> clearScanState() async {
    clearCalls++;
    if (clearScanError case final error?) throw error;
  }

  @override
  Future<void> dispose() async {
    final error = disposeError;
    if (error != null) throw error;
    session = false;
  }

  @override
  Future<void> stopScan() async {
    stopCalls++;
    final error = stopScanError;
    if (error != null) throw error;
  }

  @override
  Stream<SpNotification> init() => notifications;

  @override
  bool restampMissingTimestamps() {
    restampCalls++;
    final error = restampError;
    if (error != null) throw error;
    return true;
  }

  @override
  Future<void> restartElectrum() => restart?.future ?? Future.value();

  @override
  SpBalanceView unifiedBalance() {
    balanceReads++;
    return SpBalanceView(
      confirmedSat: BigInt.from(1000),
      totalUnifiedSat: BigInt.from(1000),
      spendableSat: BigInt.from(1000),
      lastScannedHeight: 709656,
    );
  }

  @override
  Future<(String, TxSimulation)> preparePsbt({
    required List<RecipientView> recipients,
    required BigInt feerateSatVb,
    required BigInt changeDustThreshold,
  }) async {
    this.changeDustThreshold = changeDustThreshold;
    return (
      '0',
      TxSimulation(
        inputs: const [],
        outputs: const [],
        feeSat: BigInt.zero,
        changeSat: BigInt.zero,
      ),
    );
  }
}

class _OpeningDatasource extends _FakeFfiDatasource {
  _OpeningDatasource({super.notifications}) : super(session: false);

  final entered = Completer<void>();
  final releaseOpen = Completer<void>();

  @override
  Future<Result<void, SecretFailure>> createFromSecret({
    required SpNetwork network,
    required Secret secret,
    required String blindbitUrl,
    required String electrumUrl,
    required String dataDir,
    required int fetchConcurrencyFactor,
    required int matchConcurrencyFactor,
    int minScanAmountSat = SpConfig.defaultMinScanAmountSat,
    required SpHeaderCheckpoint? headerCheckpoint,
  }) async {
    entered.complete();
    await releaseOpen.future;
    session = true;
    return const Ok(null);
  }

  @override
  void setElectrumUrl(String url) {}

  @override
  Future<void> startElectrum() async {}
}

/// A create that leaves an account dir behind, as bwk does.
class _CreatingDatasource extends _OpeningDatasource {
  _CreatingDatasource(this._accountDir) {
    releaseOpen.complete();
  }

  final Directory _accountDir;
  bool? sawAccountDirAtCreate;

  @override
  Future<Result<void, SecretFailure>> createFromSecret({
    required SpNetwork network,
    required Secret secret,
    required String blindbitUrl,
    required String electrumUrl,
    required String dataDir,
    required int fetchConcurrencyFactor,
    required int matchConcurrencyFactor,
    int minScanAmountSat = SpConfig.defaultMinScanAmountSat,
    required SpHeaderCheckpoint? headerCheckpoint,
  }) {
    sawAccountDirAtCreate = _accountDir.existsSync();
    _accountDir.createSync(recursive: true);
    return super.createFromSecret(
      network: network,
      secret: secret,
      blindbitUrl: blindbitUrl,
      electrumUrl: electrumUrl,
      dataDir: dataDir,
      fetchConcurrencyFactor: fetchConcurrencyFactor,
      matchConcurrencyFactor: matchConcurrencyFactor,
      minScanAmountSat: minScanAmountSat,
      headerCheckpoint: headerCheckpoint,
    );
  }
}

/// Lets a test hold or fail a marker write, to prove the launch/stop ordering.
class _PendingScanFiles extends SpAccountFilesDatasource {
  Future<void> Function(({int? startHeight})?)? beforeWrite;
  void Function(({int? startHeight})?)? afterWrite;

  @override
  Future<void> writePendingScan(
    String dataDir,
    ({int? startHeight})? pending,
  ) async {
    await beforeWrite?.call(pending);
    await super.writePendingScan(dataDir, pending);
    afterWrite?.call(pending);
  }
}

// What the sync tick carries: the app may scan this many blocks unasked.
const _maxBlocks = 4320;

/// Fails the marker read while [isUnreadable] says so, as a flaky disk would.
class _UnreadableOnce extends _PendingScanFiles {
  _UnreadableOnce(this.isUnreadable);
  final bool Function() isUnreadable;

  @override
  Future<({int? startHeight})?> readPendingScan(String dataDir) {
    if (isUnreadable()) throw const FileSystemException('read failed');
    return super.readPendingScan(dataDir);
  }
}

void main() {
  late Directory tempDir;

  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
  });

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('sp_repo_test_');
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (MethodCall call) async {
          return tempDir.path;
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          null,
        );
    if (tempDir.existsSync()) {
      try {
        tempDir.deleteSync(recursive: true);
      } catch (_) {
        // best-effort; some tests intentionally leave locked state
      }
    }
  });

  BwkSpAccountRepository makeRepo({
    BwkSpAccountDatasource? ffi,
    SpAccountFilesDatasource? files,
  }) => BwkSpAccountRepository(
    ffi: ffi ?? BwkSpAccountDatasource(),
    files: files ?? SpAccountFilesDatasource(),
    isScannerWanted: () => true,
    isForeground: () => true,
    turnScanningOff: () async {},
  );

  Directory accountDirOf() =>
      Directory('${tempDir.path}/${SpStorageNames.accountName}');

  File storageFormatFile() =>
      File('${accountDirOf().path}/${SpStorageNames.storageFormatFile}');

  /// The account dir as an earlier open by this app version left it.
  void existingAccountDir() {
    accountDirOf().createSync(recursive: true);
    storageFormatFile().writeAsStringSync('${SpStorageNames.storageFormat}');
  }

  Future<Result<void, SilentFailure>> createOn(
    BwkSpAccountRepository repo,
  ) async => repo.createFromSecret(
    network: BitcoinNetwork.mainnet,
    secret: await spSecret(),
    blindbitUrl: 'http://blindbit.example',
    electrumUrl: 'tcp://electrum.example:50001',
  );

  group('createFromSecret lock clearing', () {
    test(
      'clears every stale advisory lock before opening the account',
      () async {
        existingAccountDir();
        final locks = [
          for (final name in SpStorageNames.lockFiles)
            File('${accountDirOf().path}/$name')..writeAsStringSync(''),
        ];
        expect(locks.every((f) => f.existsSync()), isTrue);

        // The FFI create cannot run in a unit test, so it fails. The lock
        // clearing happens first, which is what this asserts.
        await createOn(makeRepo(ffi: _FakeFfiDatasource(session: false)));

        expect(locks.every((f) => f.existsSync()), isFalse);
      },
    );

    test('the header store lock is one of the cleared locks', () {
      expect(SpStorageNames.lockFiles, contains(SpStorageNames.headerLockFile));
    });
  });

  group('createFromSecret storage format', () {
    File accountDb() => File('${accountDirOf().path}/account.sqlite');

    test('data from an older format is deleted before the account opens', () async {
      accountDirOf().createSync();
      accountDb().writeAsStringSync('old');
      final pendingScan = File(
        '${accountDirOf().path}/${SpStorageNames.pendingScanFile}',
      )..writeAsStringSync('{"startHeight":900000,"isPaused":false}');
      final ffi = _CreatingDatasource(accountDirOf());
      final repo = makeRepo(ffi: ffi);

      expect(await createOn(repo), isA<Ok<void, SilentFailure>>());
      addTearDown(repo.dispose);

      expect(ffi.sawAccountDirAtCreate, isFalse);
      expect(accountDb().existsSync(), isFalse);
      // The scan the old data was in the middle of is gone with it: the wallet
      // opens unscanned instead of resuming into a store that starts empty.
      expect(pendingScan.existsSync(), isFalse);
      expect(
        (repo.snapshot() as Ok<SilentWallet, SilentFailure>)
            .value
            .hasPendingScan,
        isFalse,
      );
      expect(storageFormatFile().readAsStringSync(), '2');
    });

    test('data in the current format is kept', () async {
      existingAccountDir();
      accountDb().writeAsStringSync('current');
      final ffi = _CreatingDatasource(accountDirOf());
      final repo = makeRepo(ffi: ffi);

      expect(await createOn(repo), isA<Ok<void, SilentFailure>>());
      addTearDown(repo.dispose);

      expect(ffi.sawAccountDirAtCreate, isTrue);
      expect(accountDb().readAsStringSync(), 'current');
    });

    test('a marker naming another format is not the current one', () async {
      accountDirOf().createSync();
      accountDb().writeAsStringSync('old');
      storageFormatFile().writeAsStringSync('1');
      final repo = makeRepo(ffi: _CreatingDatasource(accountDirOf()));

      expect(await createOn(repo), isA<Ok<void, SilentFailure>>());
      addTearDown(repo.dispose);

      expect(accountDb().existsSync(), isFalse);
      expect(storageFormatFile().readAsStringSync(), '2');
    });

    test(
      'a marker that cannot be read keeps the data and fails the open',
      () async {
        accountDirOf().createSync();
        accountDb().writeAsStringSync('unknown');
        // A directory where the marker file belongs: present, but not readable.
        Directory(storageFormatFile().path).createSync();
        final ffi = _CreatingDatasource(accountDirOf());

        expect(
          await createOn(makeRepo(ffi: ffi)),
          isA<Err<void, SilentFailure>>(),
        );

        expect(ffi.sawAccountDirAtCreate, isNull);
        expect(accountDb().readAsStringSync(), 'unknown');
      },
    );

    test('a first open marks the format bwk just wrote', () async {
      final repo = makeRepo(ffi: _CreatingDatasource(accountDirOf()));

      expect(await createOn(repo), isA<Ok<void, SilentFailure>>());
      addTearDown(repo.dispose);

      expect(storageFormatFile().readAsStringSync(), '2');
    });

    test('a failed open is not marked', () async {
      accountDirOf().createSync();
      accountDb().writeAsStringSync('old');

      // The FFI create cannot run in a unit test, so it fails.
      await createOn(makeRepo(ffi: _FakeFfiDatasource(session: false)));

      expect(storageFormatFile().existsSync(), isFalse);
    });
  });

  group('createFromSecret single-owner guard', () {
    test('closing joins an in-flight open and refuses further opens', () async {
      final source = _OpeningDatasource();
      final repo = makeRepo(ffi: source);
      final opening = createOn(repo);
      await source.entered.future;
      final closedUpdates = expectLater(repo.updates, emitsDone);
      final closing = repo.close();
      expect(await createOn(repo), isA<Err<void, SilentFailure>>());
      source.releaseOpen.complete();

      expect(await opening, isA<Ok<void, SilentFailure>>());
      expect(await closing, isA<Ok<void, SilentFailure>>());
      expect(repo.hasSession, isFalse);
      await closedUpdates;
    });

    test('a live session is refused instead of opening a second one', () async {
      final repo = makeRepo(ffi: _FakeFfiDatasource());

      final created = await createOn(repo);

      expect(
        (created as Err<void, SilentFailure>).failure,
        isA<SilentSessionBusy>(),
        reason: 'a second live SpAccount would leak the first one',
      );
      expect(repo.hasSession, isTrue, reason: 'the guard disposes nothing');
      expect(accountDirOf().existsSync(), isFalse);
    });

    test('the refused create leaves the stale locks alone', () async {
      // The strong form of "bails before doing any work": lock clearing runs
      // right after the guard, so a surviving lock pins the early return.
      existingAccountDir();
      final lock = File('${accountDirOf().path}/${SpStorageNames.lockFile}')
        ..writeAsStringSync('');

      await createOn(makeRepo(ffi: _FakeFfiDatasource()));

      expect(lock.existsSync(), isTrue);
    });
  });

  group('dispose stream teardown', () {
    test(
      'a clean session dispose tears down the notification streams',
      () async {
        final repo = makeRepo(ffi: _FakeFfiDatasource());

        expect(await repo.dispose(), isA<Ok<void, SilentFailure>>());

        expect(repo.notifStreamTornDown, isTrue);
      },
    );

    test(
      'a timed-out session dispose keeps the streams and session live',
      () async {
        final repo = makeRepo(
          ffi: _FakeFfiDatasource(
            disposeError: const SpError.disposeTimedOut(),
          ),
        );

        final disposed = await repo.dispose();

        expect(
          (disposed as Err<void, SilentFailure>).failure,
          isA<SilentSessionBusy>(),
          reason: 'the timeout must reach the caller as its own failure',
        );
        // The stream plumbing is NOT torn down, so the still-live session keeps
        // pushing notifications instead of going dark on a transient timeout.
        expect(repo.notifStreamTornDown, isFalse);
        expect(repo.hasSession, isTrue);
        expect(repo.isScanningCached, isFalse);
      },
    );

    test('dispose with no session is a no-op', () async {
      final repo = makeRepo(ffi: _FakeFfiDatasource(session: false));

      expect(await repo.dispose(), isA<Ok<void, SilentFailure>>());
      expect(repo.notifStreamTornDown, isFalse);
    });
  });

  // With automatic scanning on, the scanner does not end at the tip: it keeps
  // watching for the next block (bwk's continuous mode).
  group('the scanner', () {
    // Two things decide whether the scanner may run: the app is in front,
    // and scanning is on.
    late bool inFront;
    late bool isOn;
    late int turnedOff;
    Completer<void>? holdTurnOff;
    late _PendingScanFiles files;
    late StreamController<SpNotification> native;
    late _OpeningDatasource ffi;
    late BwkSpAccountRepository repo;
    late List<SpScanStatus> statuses;
    late List<dom.SpNotification> seen;

    Future<void> open() async {
      inFront = true;
      isOn = true;
      turnedOff = 0;
      holdTurnOff = null;
      files = _PendingScanFiles();
      existingAccountDir();
      native = StreamController<SpNotification>();
      // A wallet that was scanned before: the app may start it unasked.
      ffi = _OpeningDatasource(notifications: native.stream)
        ..releaseOpen.complete()
        ..lastScannedHeightValue = 900000;
      repo = BwkSpAccountRepository(
        ffi: ffi,
        files: files,
        isScannerWanted: () => inFront && isOn,
        isForeground: () => inFront,
        turnScanningOff: () async {
          turnedOff++;
          isOn = false;
          await holdTurnOff?.future;
        },
      );
      expect(await createOn(repo), isA<Ok<void, SilentFailure>>());
      statuses = [];
      seen = [];
      final statusSub = repo.scanStatus.listen(statuses.add);
      final sub = repo.notifications.listen(seen.add);
      // The stream closes first, so a scanner still alive is not waited for.
      addTearDown(repo.dispose);
      addTearDown(sub.cancel);
      addTearDown(statusSub.cancel);
      addTearDown(native.close);
    }

    Future<void> startByTick() async {
      expect(
        await repo.startScan(
          automatic: (revision: repo.scanRevision, maxBlocks: _maxBlocks),
        ),
        isA<Ok<void, SilentFailure>>(),
      );
    }

    /// Send what bwk reports and let it reach the repository.
    Future<void> report(SpNotification notification) async {
      native.add(notification);
      await pumpEventQueue();
    }

    SpScanStatus status() => repo.scanStatusNow;

    test('starts in continuous mode and shows as starting', () async {
      await open();
      expect(status(), SpScanStatus.idle);

      await startByTick();
      await pumpEventQueue();

      expect(ffi.scanStarts, [null]);
      expect(repo.isFollowingChain, isTrue);
      expect(status().activity, SpScanActivity.starting);
      // No pass yet: the wallet's reads are not held back.
      expect(repo.isScanningCached, isFalse);

      // bwk's own report of the start says nothing new.
      await report(const SpNotification.scanStarting());
      expect(statuses.map((s) => s.activity), [
        SpScanActivity.idle,
        SpScanActivity.starting,
      ]);
    });

    test('a pass reports its range, then each phase its progress', () async {
      await open();
      await startByTick();

      await report(const SpNotification.scanStarted(from: 100, to: 200));
      expect(repo.isScanningCached, isTrue);
      final started = status();
      expect(started.activity, SpScanActivity.scanning);
      expect(started.phase, SpScanPhase.receive);
      expect((started.from, started.current, started.to), (100, 100, 200));
      expect(started.startedAt, isNotNull);

      await report(
        const SpNotification.scanReceiveProgress(current: 150, end: 200),
      );
      expect((status().from, status().current, status().to), (100, 150, 200));

      // The spend pass has its own range: the bar starts again.
      await report(
        const SpNotification.scanSpendProgress(current: 50, end: 190),
      );
      expect(status().phase, SpScanPhase.spend);
      expect((status().from, status().current, status().to), (50, 50, 190));
      await report(
        const SpNotification.scanSpendProgress(current: 85, end: 190),
      );
      expect((status().from, status().current, status().to), (50, 85, 190));
      expect(status().startedAt, started.startedAt);

      await report(const SpNotification.scanCompleted());
      expect(status().activity, SpScanActivity.watching);
      expect(repo.isScanningCached, isFalse);
      // The scanner lives on, watching for the next block.
      expect(repo.isFollowingChain, isTrue);

      await report(const SpNotification.scanWaiting(tipHeight: 201));
      expect(
        status(),
        const SpScanStatus(activity: SpScanActivity.watching, to: 201),
      );
    });

    test('a scanner that starts caught up goes straight to watching', () async {
      await open();
      await startByTick();

      await report(const SpNotification.scanWaiting(tipHeight: 500));

      expect(status().activity, SpScanActivity.watching);
      expect(status().to, 500);
      expect(repo.isFollowingChain, isTrue);
      expect(repo.isScanningCached, isFalse);
    });

    test('a listener that joins mid-scan gets the scan under way', () async {
      await open();
      await startByTick();
      await report(const SpNotification.scanStarted(from: 100, to: 200));
      await report(
        const SpNotification.scanReceiveProgress(current: 150, end: 200),
      );

      final joined = await repo.scanStatus.first;

      expect(joined, status());
      expect(joined.current, 150);
    });

    test('a start while the scanner runs changes nothing', () async {
      await open();
      await startByTick();

      expect(await repo.startScan(), isA<Ok<void, SilentFailure>>());
      await startByTick();

      expect(ffi.scanStarts, [null]);
    });

    test('a launch bwk refused is not shown as starting', () async {
      await open();
      ffi.scanError = const SpError.other(message: 'boom');

      final result = await repo.startScan();

      expect(
        (result as Err<void, SilentFailure>).failure,
        isA<SilentUnexpected>(),
      );
      expect(status(), SpScanStatus.idle);
      expect(repo.isFollowingChain, isFalse);
      expect(repo.isScanningCached, isFalse);
    });

    test('a scanner bwk still holds maps to busy and leaves none', () async {
      await open();
      ffi.scanError = const SpError.scannerAlreadyRunning();

      final result = await repo.startScan();

      expect(
        (result as Err<void, SilentFailure>).failure,
        isA<SilentScanBusy>(),
      );
      expect(repo.isFollowingChain, isFalse);
      expect(status(), SpScanStatus.idle);
    });

    group('that fails', () {
      Future<void> failMidPass() async {
        await open();
        await startByTick();
        await report(const SpNotification.scanStarted(from: 100, to: 200));
        await report(
          const SpNotification.scanReceiveProgress(current: 150, end: 200),
        );
        await report(
          const SpNotification.scanFailed(
            message: 'HTTP GET failed: timeout',
            noValidatedHeader: false,
          ),
        );
      }

      test('keeps the server text out of the persisted logs', () async {
        final directory = await Directory.systemTemp.createTemp(
          'sp-scanfail-log-',
        );
        addTearDown(() async {
          await log.flush();
          log = Logger.replace(directory: Directory.current);
          await directory.delete(recursive: true);
        });
        log = Logger.replace(directory: directory);
        await open();
        await startByTick();
        await report(
          const SpNotification.scanFailed(
            message: 'failed https://sentinel-blindbit.example',
            noValidatedHeader: false,
          ),
        );

        final lines = await log.readLogs();
        expect(
          lines.where(
            (line) => line.contains('SpAccountRepository: scan failed: '),
          ),
          isNotEmpty,
        );
        for (final line in lines) {
          expect(line, isNot(contains('sentinel-blindbit')));
        }
      });

      test('has ended, and shows as retrying with its progress', () async {
        await failMidPass();

        // bwk's scanner ends on a failure; nothing in bwk restarts it.
        expect(repo.isFollowingChain, isFalse);
        expect(repo.isScanningCached, isFalse);
        expect(status().activity, SpScanActivity.retrying);
        expect(status().failure, isA<SilentBackendUnreachable>());
        expect((status().from, status().current, status().to), (100, 150, 200));
      });

      test('carries on the same bar once a retry gets through', () async {
        await failMidPass();
        final startedAt = status().startedAt;

        // The retry is a plain tick. Until it reaches the server it still
        // shows as a retry, not as a fresh start.
        await startByTick();
        await report(const SpNotification.scanStarting());
        expect(status().activity, SpScanActivity.retrying);
        expect(ffi.scanStarts, [null, null]);

        // bwk resumes from its cursor; the newer tip moves the target.
        await report(const SpNotification.scanStarted(from: 151, to: 205));

        expect(status().activity, SpScanActivity.scanning);
        expect((status().from, status().current, status().to), (100, 151, 205));
        expect(status().startedAt, startedAt);
        expect(status().failure, isNull);
      });

      test('a retry that fails again is still a retry', () async {
        await failMidPass();
        await startByTick();

        await report(
          const SpNotification.scanFailed(
            message: 'HTTP GET failed: again',
            noValidatedHeader: false,
          ),
        );

        expect(status().activity, SpScanActivity.retrying);
        expect(status().current, 150);
        expect(repo.isFollowingChain, isFalse);
      });

      test('a retry with nothing left to scan goes to watching', () async {
        await failMidPass();
        await startByTick();

        await report(const SpNotification.scanWaiting(tipHeight: 200));

        expect(status().activity, SpScanActivity.watching);
      });

      test('any failure is retried, not only a lost server', () async {
        await open();
        await startByTick();

        await report(
          const SpNotification.scanFailed(
            message: 'bad block',
            noValidatedHeader: false,
          ),
        );

        expect(status().activity, SpScanActivity.retrying);
        expect(status().failure, isA<SilentUnexpected>());
      });

      test('while it is not wanted has simply ended', () async {
        await open();
        await startByTick();
        await report(const SpNotification.scanStarted(from: 1, to: 9));

        // The app left the foreground; nothing will start it again there.
        inFront = false;
        await report(
          const SpNotification.scanFailed(
            message: 'HTTP GET failed: frozen',
            noValidatedHeader: false,
          ),
        );

        expect(status(), SpScanStatus.idle);
        expect(repo.isFollowingChain, isFalse);
      });
    });

    group('turning scanning off', () {
      test('stops a pass at once and shows it as stopping', () async {
        await open();
        await startByTick();
        await report(const SpNotification.scanStarted(from: 100, to: 200));

        expect(await repo.stopScan(), isA<Ok<void, SilentFailure>>());

        expect(ffi.stopCalls, 1);
        expect(status().activity, SpScanActivity.stopping);
        // What it had reached stays on screen while it ends.
        expect((status().from, status().to), (100, 200));

        await report(const SpNotification.scanStopped());

        expect(status(), SpScanStatus.idle);
        expect(repo.isFollowingChain, isFalse);
        // The stop is passed on: the wallet reloads what the scan left.
        expect(seen.whereType<dom.SpScanStopped>(), hasLength(1));
      });

      test('keeps showing as stopping whatever the scanner reports', () async {
        await open();
        await startByTick();
        await report(const SpNotification.scanStarted(from: 100, to: 200));
        await repo.stopScan();

        await report(
          const SpNotification.scanReceiveProgress(current: 120, end: 200),
        );
        expect(status().activity, SpScanActivity.stopping);
        // bwk confirming a start the stop came right behind changes nothing.
        await report(const SpNotification.scanStarting());
        expect(status().activity, SpScanActivity.stopping);
        // A pass can complete before it sees the request.
        await report(const SpNotification.scanCompleted());
        expect(status().activity, SpScanActivity.stopping);

        await report(const SpNotification.scanStopped());
        expect(status(), SpScanStatus.idle);
      });

      test('ends a retry that was waiting', () async {
        await open();
        await startByTick();
        await report(
          const SpNotification.scanFailed(
            message: 'boom',
            noValidatedHeader: false,
          ),
        );
        expect(status().activity, SpScanActivity.retrying);

        expect(await repo.stopScan(), isA<Ok<void, SilentFailure>>());

        expect(status(), SpScanStatus.idle);
        expect(ffi.stopCalls, 0, reason: 'no scanner is left to stop');
      });

      test('with nothing running is not an error', () async {
        await open();

        expect(await repo.stopScan(), isA<Ok<void, SilentFailure>>());

        expect(ffi.stopCalls, 0);
        expect(status(), SpScanStatus.idle);
      });

      test('a start right behind it waits for the scanner to end', () async {
        await open();
        await startByTick();
        await report(const SpNotification.scanWaiting(tipHeight: 9));
        await repo.stopScan();

        final restart = repo.startScan();
        await pumpEventQueue();
        expect(ffi.scanStarts, [null], reason: 'bwk still holds the old one');

        await report(const SpNotification.scanStopped());

        expect(await restart, isA<Ok<void, SilentFailure>>());
        expect(ffi.scanStarts, [null, null]);
        expect(repo.isFollowingChain, isTrue);
        expect(status().activity, SpScanActivity.starting);
      });
    });

    // bwk only sees a stop between two requests to the server, so on a stalled
    // link the old scanner can outlive the wait.
    test('a start behind a scanner that will not end gives up as busy', () {
      fakeAsync((async) {
        final native = StreamController<SpNotification>();
        final ffi = _FakeFfiDatasource(notifications: native.stream)
          ..lastScannedHeightValue = 900000;
        final repo = makeRepo(ffi: ffi);
        final sub = repo.notifications.listen((_) {});
        Result<void, SilentFailure>? restart;

        unawaited(repo.startScan());
        async.flushMicrotasks();
        unawaited(repo.stopScan());
        async.flushMicrotasks();
        unawaited(repo.startScan().then((result) => restart = result));
        async.elapse(const Duration(seconds: 4));
        expect(restart, isNull);

        async.elapse(const Duration(seconds: 2));

        expect(
          (restart! as Err<void, SilentFailure>).failure,
          isA<SilentScanBusy>(),
        );
        expect(ffi.scanStarts, [null]);
        // Still the old scanner, still ending: not shown as a new start.
        expect(repo.scanStatusNow.activity, SpScanActivity.stopping);

        // Once it has ended, the next start goes through.
        native.add(const SpNotification.scanStopped());
        async.flushMicrotasks();
        unawaited(repo.startScan());
        async.flushMicrotasks();
        expect(ffi.scanStarts, [null, null]);

        unawaited(sub.cancel());
        unawaited(native.close());
        async.flushMicrotasks();
      });
    });

    test(
      'a launch that fails behind a stop does not show as stopping',
      () async {
        await open();
        await startByTick();
        await report(const SpNotification.scanWaiting(tipHeight: 9));
        await repo.stopScan();
        ffi.scanError = const SpError.other(message: 'boom');

        final restart = repo.startScan();
        await pumpEventQueue();
        await report(const SpNotification.scanStopped());

        expect(await restart, isA<Err<void, SilentFailure>>());
        expect(status(), SpScanStatus.idle);
        expect(repo.isFollowingChain, isFalse);
      },
    );

    group('when the app leaves the foreground', () {
      test('a scanner that only waits is stopped', () async {
        await open();
        await startByTick();
        await report(const SpNotification.scanWaiting(tipHeight: 9));

        inFront = false;
        final stopping = repo.stopFollowingWhenIdle();
        await pumpEventQueue();
        expect(ffi.stopCalls, 1);
        await report(const SpNotification.scanStopped());
        await stopping;

        expect(repo.isFollowingChain, isFalse);
        expect(status(), SpScanStatus.idle);
      });

      test('a pass in flight finishes before the scanner stops', () async {
        await open();
        await startByTick();
        await report(const SpNotification.scanStarted(from: 1, to: 9));

        inFront = false;
        await repo.stopFollowingWhenIdle();
        expect(ffi.stopCalls, 0);
        expect(status().activity, SpScanActivity.scanning);

        await report(const SpNotification.scanCompleted());
        expect(ffi.stopCalls, 1);
        await report(const SpNotification.scanStopped());
        expect(repo.isFollowingChain, isFalse);
        expect(status(), SpScanStatus.idle);
      });

      // The stop the app asked for has not ended when it is back in front.
      test('returning before it ended starts it again once it has', () async {
        await open();
        await startByTick();
        await report(const SpNotification.scanWaiting(tipHeight: 9));
        inFront = false;
        unawaited(repo.stopFollowingWhenIdle());
        await pumpEventQueue();
        expect(status().activity, SpScanActivity.stopping);

        inFront = true;
        final restart = repo.startScan(
          automatic: (revision: repo.scanRevision, maxBlocks: _maxBlocks),
        );
        await pumpEventQueue();
        expect(ffi.scanStarts, [null]);
        await report(const SpNotification.scanStopped());

        expect(await restart, isA<Ok<void, SilentFailure>>());
        expect(ffi.scanStarts, [null, null]);
        expect(repo.isFollowingChain, isTrue);
      });

      test('a restart is dropped if the app left again meanwhile', () async {
        await open();
        await startByTick();
        await report(const SpNotification.scanWaiting(tipHeight: 9));
        inFront = false;
        unawaited(repo.stopFollowingWhenIdle());
        await pumpEventQueue();

        inFront = true;
        final restart = repo.startScan(
          automatic: (revision: repo.scanRevision, maxBlocks: _maxBlocks),
        );
        await pumpEventQueue();
        inFront = false;
        await report(const SpNotification.scanStopped());

        expect(await restart, isA<Ok<void, SilentFailure>>());
        expect(ffi.scanStarts, [null]);
        expect(repo.isFollowingChain, isFalse);
      });

      test('a scanner that has not reported yet is stopped at once', () async {
        await open();
        await startByTick();

        inFront = false;
        unawaited(repo.stopFollowingWhenIdle());
        await pumpEventQueue();

        expect(ffi.stopCalls, 1);
      });

      // Back in front before the pass ended: it is wanted again, and stays.
      test('a pass that ends once the app is back keeps watching', () async {
        await open();
        await startByTick();
        await report(const SpNotification.scanStarted(from: 1, to: 9));
        inFront = false;
        await repo.stopFollowingWhenIdle();

        inFront = true;
        await report(const SpNotification.scanCompleted());

        expect(ffi.stopCalls, 0);
        expect(status().activity, SpScanActivity.watching);
      });

      test('a retry that was waiting is dropped', () async {
        await open();
        await startByTick();
        await report(
          const SpNotification.scanFailed(
            message: 'boom',
            noValidatedHeader: false,
          ),
        );

        inFront = false;
        await repo.stopFollowingWhenIdle();

        expect(status(), SpScanStatus.idle);
      });
    });

    group('started by the app, unasked', () {
      test('scans a wallet up to the limit behind', () async {
        await open();
        await startByTick();

        // Scanned up to 900000, and 4320 blocks to scan: both ends count.
        await report(
          const SpNotification.scanStarted(from: 900001, to: 900000 + 4320),
        );

        expect(ffi.stopCalls, 0);
        expect(turnedOff, 0);
        expect(status().activity, SpScanActivity.scanning);
      });

      test('one block past the limit is not scanned unasked', () async {
        await open();
        await startByTick();

        await report(
          const SpNotification.scanStarted(from: 900001, to: 900001 + 4320),
        );
        await pumpEventQueue();

        expect(turnedOff, 1);
        expect(ffi.stopCalls, 1);
      });

      // The range is bwk's own, against the server it follows: no header tip,
      // stale or fresh, takes part in the decision.
      test(
        'does not scan a wallet further behind: scanning turns off',
        () async {
          await open();
          await startByTick();

          await report(
            const SpNotification.scanStarted(from: 900001, to: 900002 + 4320),
          );

          expect(turnedOff, 1);
          expect(ffi.stopCalls, 1);
          expect(status().activity, SpScanActivity.stopping);

          await report(const SpNotification.scanStopped());
          expect(status(), SpScanStatus.idle);
          expect(repo.isFollowingChain, isFalse);
        },
      );

      test('does not start a wallet that was never scanned', () async {
        await open();
        ffi.lastScannedHeightValue = null;

        await startByTick();

        expect(ffi.scanStarts, isEmpty);
        expect(turnedOff, 1);
        expect(status(), SpScanStatus.idle);
      });

      // Judged once, on the first pass. What follows is one block at a time,
      // and a catch-up already let through is not judged again halfway.
      test('is judged on its first pass only', () async {
        await open();
        await startByTick();
        await report(
          const SpNotification.scanStarted(from: 900001, to: 900100),
        );
        await report(const SpNotification.scanCompleted());

        await report(const SpNotification.scanStarted(from: 1, to: 999999));

        expect(turnedOff, 0);
        expect(ffi.stopCalls, 0);
      });

      test('a scanner with nothing to scan is not judged later', () async {
        await open();
        await startByTick();
        await report(const SpNotification.scanWaiting(tipHeight: 900000));

        await report(const SpNotification.scanStarted(from: 1, to: 999999));

        expect(turnedOff, 0);
      });
    });

    group('started by the user', () {
      // Setting up a wallet to scan from now: the session's first tick is
      // still turning scanning off for a wallet that was never scanned when
      // the user's start arrives. Refused as busy, it would be lost.
      test('waits out a start the app has in flight', () async {
        await open();
        ffi.lastScannedHeightValue = null;
        holdTurnOff = Completer<void>();

        final byApp = repo.startScan(
          automatic: (revision: repo.scanRevision, maxBlocks: _maxBlocks),
        );
        await pumpEventQueue();
        final byUser = repo.startScan(startHeight: 800000);
        await pumpEventQueue();
        expect(ffi.scanStarts, isEmpty);
        holdTurnOff!.complete();

        expect(await byApp, isA<Ok<void, SilentFailure>>());
        expect(await byUser, isA<Ok<void, SilentFailure>>());
        expect(ffi.scanStarts, [800000]);
        expect(repo.isFollowingChain, isTrue);
      });

      // Turned on as the app is being left: the launch was still in flight
      // when the app said to stop anything idle. Nothing is launched in the
      // background, where the scanner would ask the server every two seconds
      // once it had caught up. The marker keeps the height the user chose, and
      // the next sync tick starts from it once the app is back.
      test('as the app leaves starts once the app is back', () async {
        await open();
        ffi.lastScannedHeightValue = null;
        final hold = Completer<void>();
        files.beforeWrite = (_) => hold.future;

        final starting = repo.startScan(startHeight: 800000);
        await pumpEventQueue();
        inFront = false;
        await repo.stopFollowingWhenIdle();
        hold.complete();
        expect(await starting, isA<Ok<void, SilentFailure>>());
        expect(ffi.scanStarts, isEmpty);
        expect(repo.isScannerRunning, isFalse);
        expect(await files.readPendingScan(tempDir.path), (
          startHeight: 800000,
        ));

        inFront = true;
        await startByTick();

        expect(ffi.scanStarts, [800000]);
        expect(turnedOff, 0);
      });

      test('in the background stops as soon as it has caught up', () async {
        await open();
        await repo.startScan(startHeight: 800000);
        await report(
          const SpNotification.scanStarted(from: 800000, to: 900000),
        );
        // The app left without telling the repository.
        inFront = false;

        await report(const SpNotification.scanCompleted());
        await report(const SpNotification.scanWaiting(tipHeight: 900000));

        expect(ffi.stopCalls, 1);
      });

      test('scans however far behind the wallet is', () async {
        await open();

        await repo.startScan(startHeight: 800000);
        await report(
          const SpNotification.scanStarted(from: 800000, to: 900000),
        );

        expect(turnedOff, 0);
        expect(ffi.stopCalls, 0);
        expect(status().activity, SpScanActivity.scanning);
      });

      test('starts a wallet that was never scanned', () async {
        await open();
        ffi.lastScannedHeightValue = null;

        await repo.startScan(startHeight: 800000);

        expect(ffi.scanStarts, [800000]);
        expect(turnedOff, 0);
      });

      // The retry and the relaunch are the app's, but the catch-up is still
      // the one the user asked for.
      test('is resumed by the app without being judged again', () async {
        await open();
        await repo.startScan(startHeight: 800000);
        await report(
          const SpNotification.scanStarted(from: 800000, to: 900000),
        );
        await report(
          const SpNotification.scanFailed(
            message: 'HTTP GET failed: timeout',
            noValidatedHeader: false,
          ),
        );

        await startByTick();
        await report(
          const SpNotification.scanStarted(from: 800500, to: 900010),
        );

        expect(turnedOff, 0);
        expect(ffi.stopCalls, 0);
        expect(status().activity, SpScanActivity.scanning);
      });
    });

    test('clearing the scan state stops the scanner first', () async {
      await open();
      await startByTick();
      await report(const SpNotification.scanCompleted());

      final clearing = repo.clearScanState();
      await pumpEventQueue();
      expect(ffi.stopCalls, 1);
      expect(ffi.clearCalls, 0);
      native.add(const SpNotification.scanStopped());

      expect(await clearing, isA<Ok<void, SilentFailure>>());
      expect(ffi.clearCalls, 1);
      expect(repo.isFollowingChain, isFalse);
    });

    test('the session ending leaves no scanner behind', () async {
      await open();
      await startByTick();
      await report(const SpNotification.scanStarted(from: 1, to: 9));

      await native.close();
      await pumpEventQueue();

      expect(repo.isFollowingChain, isFalse);
      expect(status(), SpScanStatus.idle);
    });

    test('a clean dispose leaves the status idle', () async {
      await open();
      await startByTick();
      await report(const SpNotification.scanStarted(from: 1, to: 9));
      await native.close();

      expect(await repo.dispose(), isA<Ok<void, SilentFailure>>());

      expect(status(), SpScanStatus.idle);
      expect(await repo.scanStatus.first, SpScanStatus.idle);
    });
  });

  group('header tip', () {
    test('a header extension below the tip does not lower it', () async {
      final ffi = StreamController<SpNotification>();
      addTearDown(ffi.close);
      final repo = makeRepo(ffi: _FakeFfiDatasource(notifications: ffi.stream));
      final tips = <int>[];
      final updates = repo.updates.listen((update) {
        if (update is SilentChainTipChanged) tips.add(update.tip);
      });
      addTearDown(updates.cancel);
      final sub = repo.notifications.listen((_) {});
      addTearDown(sub.cancel);

      ffi
        ..add(
          const SpNotification.headerProgressStarted(
            phase: HeaderProgressPhase.initialSync,
            start: 900000,
            end: 970180,
          ),
        )
        ..add(
          const SpNotification.headerProgressCompleted(
            phase: HeaderProgressPhase.initialSync,
          ),
        )
        // Extension down to an old coin: same phase, a range below the tip.
        ..add(
          const SpNotification.headerProgressStarted(
            phase: HeaderProgressPhase.initialSync,
            start: 800000,
            end: 899999,
          ),
        );
      await Future<void>.delayed(Duration.zero);

      expect(repo.chainTip(), 970180);
      expect(tips, [970180]);
    });

    // bwk names the tip only while it catches up two or more blocks.
    ({
      StreamController<SpNotification> native,
      _FakeFfiDatasource ffi,
      BwkSpAccountRepository repo,
      List<int> tips,
    })
    openTipSession() {
      final native = StreamController<SpNotification>();
      addTearDown(native.close);
      final ffi = _FakeFfiDatasource(notifications: native.stream);
      final repo = makeRepo(ffi: ffi);
      final tips = <int>[];
      final updates = repo.updates.listen((update) {
        if (update is SilentChainTipChanged) tips.add(update.tip);
      });
      addTearDown(updates.cancel);
      final sub = repo.notifications.listen((_) {});
      addTearDown(sub.cancel);
      return (native: native, ffi: ffi, repo: repo, tips: tips);
    }

    test('a run that names no tip reads it from the header store', () async {
      final s = openTipSession();
      s.ffi.headerTipValue = 978376;

      // A restart with a current store: the replay reports only its end.
      s.native.add(
        const SpNotification.headerProgressCompleted(
          phase: HeaderProgressPhase.replay,
        ),
      );
      await pumpEventQueue();

      expect(s.repo.chainTip(), 978376);
      expect(s.tips, [978376]);
    });

    test('a reconnect reads the tip, which never moves down', () async {
      final s = openTipSession();
      s.native.add(
        const SpNotification.headerProgressStarted(
          phase: HeaderProgressPhase.initialSync,
          start: 978000,
          end: 978377,
        ),
      );
      await pumpEventQueue();

      s.ffi.headerTipValue = 978370;
      s.native.add(const SpNotification.electrumConnected());
      await pumpEventQueue();
      expect(s.repo.chainTip(), 978377);

      // One new block arrived, which bwk does not report.
      s.ffi.headerTipValue = 978378;
      s.native.add(const SpNotification.electrumConnected());
      await pumpEventQueue();
      expect(s.repo.chainTip(), 978378);
      expect(s.tips, [978377, 978378]);
    });

    test('without a session the tip is not read', () async {
      final ffi = _FakeFfiDatasource(session: false)..headerTipValue = 1;
      final repo = makeRepo(ffi: ffi);

      await repo.refreshChainTip();

      expect(ffi.headerTipReads, 0);
      expect(repo.chainTip(), isNull);
    });
  });

  test(
    'observing without an account reports a stream error and closes',
    () async {
      final repo = makeRepo(ffi: BwkSpAccountDatasource());
      await expectLater(
        repo.notifications,
        emitsInOrder([emitsError(isA<StateError>()), emitsDone]),
      );
    },
  );

  group('balance read on notification', () {
    test('waits for an electrum restart to end', () async {
      final notifications = StreamController<SpNotification>();
      addTearDown(notifications.close);
      final ffi = _FakeFfiDatasource(notifications: notifications.stream)
        ..restart = Completer<void>();
      final repo = makeRepo(ffi: ffi);
      final balances = <SilentBalanceChanged>[];
      final updates = repo.updates.listen((update) {
        if (update is SilentBalanceChanged) balances.add(update);
      });
      addTearDown(updates.cancel);
      final sub = repo.notifications.listen((_) {});
      addTearDown(sub.cancel);

      final restarting = repo.restartElectrum();
      notifications.add(
        SpNotification.electrumTx(
          kind: CoinSource.sp,
          txid: 'cafe',
          amountSat: BigInt.from(1000),
        ),
      );
      await Future<void>.delayed(Duration.zero);

      expect(ffi.balanceReads, 0);
      expect(balances, isEmpty);

      ffi.restart!.complete();
      await restarting;
      await Future<void>.delayed(Duration.zero);

      expect(ffi.balanceReads, 1);
      expect(balances.single.totalUnified, Sats.fromInt(1000));
    });
  });

  group('teardown bracket', () {
    test('a nested teardown keeps the guard held for the outer one', () {
      final repo = makeRepo(ffi: _FakeFfiDatasource());

      repo.beginTeardown(); // recreate
      repo.beginTeardown(); // revoke, started while the recreate runs
      repo.endTeardown(); // revoke finishes first

      expect(
        repo.teardownInProgress,
        isTrue,
        reason: 'the recreate still holds it, so no self-heal may create',
      );

      repo.endTeardown();

      expect(repo.teardownInProgress, isFalse);
    });

    test('an unbalanced release cannot drive the depth negative', () {
      final repo = makeRepo(ffi: _FakeFfiDatasource());

      repo.endTeardown();
      repo.beginTeardown();

      expect(repo.teardownInProgress, isTrue);
    });
  });

  group('pending scan marker', () {
    Future<(BwkSpAccountRepository, _OpeningDatasource)> open(
      SpAccountFilesDatasource files, {
      StreamController<SpNotification>? native,
      bool Function()? isScannerWanted,
    }) async {
      existingAccountDir();
      final events = native ?? StreamController<SpNotification>();
      final ffi = _OpeningDatasource(notifications: events.stream)
        ..releaseOpen.complete();
      final repo = BwkSpAccountRepository(
        ffi: ffi,
        files: files,
        isScannerWanted: isScannerWanted ?? () => true,
        isForeground: () => true,
        turnScanningOff: () async {},
      );
      expect(await createOn(repo), isA<Ok<void, SilentFailure>>());
      // The stream closes first, so a scanner still alive is not waited for.
      addTearDown(repo.dispose);
      addTearDown(events.close);
      return (repo, ffi);
    }

    File markerFile() =>
        File('${accountDirOf().path}/${SpStorageNames.pendingScanFile}');

    bool hasPendingScan(BwkSpAccountRepository repo) =>
        (repo.snapshot() as Ok<SilentWallet, SilentFailure>)
            .value
            .hasPendingScan;

    test('a start the user asks for records where it began', () async {
      final files = _PendingScanFiles();
      final (repo, ffi) = await open(files);

      expect(
        await repo.startScan(startHeight: 975000),
        isA<Ok<void, SilentFailure>>(),
      );

      expect(ffi.scanStarts, [975000]);
      expect(await files.readPendingScan(tempDir.path), (startHeight: 975000));
      expect(hasPendingScan(repo), isTrue);
    });

    test('a start the app decided records nothing', () async {
      final files = _PendingScanFiles();
      final (repo, ffi) = await open(files);
      ffi.lastScannedHeightValue = 900000;

      final result = await repo.startScan(
        automatic: (revision: repo.scanRevision, maxBlocks: _maxBlocks),
      );

      expect(result, isA<Ok<void, SilentFailure>>());
      expect(ffi.scanStarts, [null]);
      expect(await files.readPendingScan(tempDir.path), isNull);
      expect(hasPendingScan(repo), isFalse);
    });

    test('a fresh open adopts the marker the last run left', () async {
      final files = _PendingScanFiles();
      existingAccountDir();
      await files.writePendingScan(tempDir.path, (startHeight: 900000));
      final (repo, _) = await open(files);

      final snapshot =
          (repo.snapshot() as Ok<SilentWallet, SilentFailure>).value;

      expect(snapshot.hasPendingScan, isTrue);
      expect(snapshot.lastScannedHeight, 709656);
    });

    test('a corrupt marker is deleted and the wallet still opens', () async {
      final files = _PendingScanFiles();
      existingAccountDir();
      final marker = markerFile()..writeAsStringSync('not a scan');
      final (repo, _) = await open(files);

      expect(marker.existsSync(), isFalse);
      expect(hasPendingScan(repo), isFalse);
    });

    // An earlier version kept the user's Stop in this file. That scan was
    // stopped, so it must not come back as one to resume.
    test('a marker an earlier version left paused approves nothing', () async {
      final files = _PendingScanFiles();
      existingAccountDir();
      final marker = markerFile()
        ..writeAsStringSync('{"startHeight":975000,"isPaused":true}');
      final (repo, _) = await open(files);

      expect(hasPendingScan(repo), isFalse);
      expect(marker.existsSync(), isFalse);
    });

    test('a marker an earlier version left unpaused still resumes', () async {
      final files = _PendingScanFiles();
      existingAccountDir();
      markerFile().writeAsStringSync('{"startHeight":975000,"isPaused":false}');
      final (repo, ffi) = await open(files);

      await repo.startScan(
        automatic: (revision: repo.scanRevision, maxBlocks: _maxBlocks),
      );

      expect(hasPendingScan(repo), isTrue);
      expect(ffi.scanStarts, [975000]);
    });

    // The marker only ever allows a resume, so one that cannot be read takes
    // nothing away: the scan policy decides, and the scanner still starts.
    test('a marker that cannot be read approves nothing', () async {
      final files = _PendingScanFiles();
      existingAccountDir();
      Directory(markerFile().path).createSync();
      final (repo, ffi) = await open(files);
      ffi.lastScannedHeightValue = 900000;

      expect(hasPendingScan(repo), isFalse);
      await repo.startScan(
        automatic: (revision: repo.scanRevision, maxBlocks: _maxBlocks),
      );
      expect(ffi.scanStarts, [null]);
    });

    test(
      'a resume starts from the marker until the cursor passed it',
      () async {
        final files = _PendingScanFiles();
        existingAccountDir();
        await files.writePendingScan(tempDir.path, (startHeight: 975000));
        final (repo, ffi) = await open(files);

        expect(
          await repo.startScan(
            automatic: (revision: repo.scanRevision, maxBlocks: _maxBlocks),
          ),
          isA<Ok<void, SilentFailure>>(),
        );

        expect(ffi.scanStarts, [975000]);
        // Adopted, not rewritten: the same thing is there to resume next time.
        expect(await files.readPendingScan(tempDir.path), (
          startHeight: 975000,
        ));
      },
    );

    test('a resume past the marker continues from the cursor', () async {
      final files = _PendingScanFiles();
      existingAccountDir();
      await files.writePendingScan(tempDir.path, (startHeight: 975000));
      final (repo, ffi) = await open(files);
      ffi.lastScannedHeightValue = 980000;

      await repo.startScan(
        automatic: (revision: repo.scanRevision, maxBlocks: _maxBlocks),
      );

      expect(ffi.scanStarts, [null]);
    });

    test('a launch that fails restores the marker it replaced', () async {
      final files = _PendingScanFiles();
      existingAccountDir();
      await files.writePendingScan(tempDir.path, (startHeight: 900000));
      final (repo, ffi) = await open(files);

      ffi.scanError = const SpError.other(message: 'boom');
      final failed = await repo.startScan(startHeight: 910000);

      expect(
        (failed as Err<void, SilentFailure>).failure,
        isA<SilentUnexpected>(),
      );
      expect(repo.isFollowingChain, isFalse);
      expect(await files.readPendingScan(tempDir.path), (startHeight: 900000));
    });

    test('a launch that fails drops the marker it wrote', () async {
      final files = _PendingScanFiles();
      final (repo, ffi) = await open(files);

      ffi.scanError = const SpError.other(message: 'boom');
      await repo.startScan(startHeight: 910000);

      expect(await files.readPendingScan(tempDir.path), isNull);
      expect(hasPendingScan(repo), isFalse);
    });

    test('a start still launches if the marker cannot be written', () async {
      final files = _PendingScanFiles()
        ..beforeWrite = (_) async {
          throw const FileSystemException('disk full');
        };
      final (repo, ffi) = await open(files);

      expect(
        await repo.startScan(startHeight: 975000),
        isA<Ok<void, SilentFailure>>(),
      );

      expect(ffi.scanStarts, [975000]);
    });

    for (final (name, caughtUp) in <(String, SpNotification)>[
      ('a completed pass', const SpNotification.scanCompleted()),
      (
        'a scanner with nothing left to scan',
        const SpNotification.scanWaiting(tipHeight: 975000),
      ),
    ]) {
      test('$name drops the marker', () async {
        final notifications = StreamController<SpNotification>();
        addTearDown(notifications.close);
        final files = _PendingScanFiles();
        final (repo, _) = await open(files, native: notifications);
        expect(
          await repo.startScan(startHeight: 975000),
          isA<Ok<void, SilentFailure>>(),
        );

        final removed = Completer<void>();
        files.afterWrite = (pending) {
          if (pending == null) removed.complete();
        };
        notifications.add(caughtUp);
        await removed.future;

        expect(await files.readPendingScan(tempDir.path), isNull);
        expect(hasPendingScan(repo), isFalse);
      });
    }

    test('a failure keeps the marker, so the retry resumes', () async {
      final notifications = StreamController<SpNotification>();
      addTearDown(notifications.close);
      final files = _PendingScanFiles();
      final (repo, ffi) = await open(files, native: notifications);
      await repo.startScan(startHeight: 975000);

      notifications.add(
        const SpNotification.scanFailed(
          message: 'HTTP GET failed: timeout',
          noValidatedHeader: false,
        ),
      );
      await pumpEventQueue();

      expect(await files.readPendingScan(tempDir.path), (startHeight: 975000));
      await repo.startScan(
        automatic: (revision: repo.scanRevision, maxBlocks: _maxBlocks),
      );
      expect(ffi.scanStarts, [975000, 975000]);
    });

    // Scanning turned off withdraws the go-ahead for a long catch-up: turned
    // back on by the app (never, today) it would be judged like any wallet.
    test('turning scanning off drops the marker', () async {
      final files = _PendingScanFiles();
      final (repo, ffi) = await open(files);
      await repo.startScan(startHeight: 975000);

      expect(await repo.stopScan(), isA<Ok<void, SilentFailure>>());

      expect(ffi.stopCalls, 1);
      expect(await files.readPendingScan(tempDir.path), isNull);
      expect(hasPendingScan(repo), isFalse);
    });

    // Unreadable at open, it approved nothing. It must not turn readable later
    // and resume a catch-up the user has since turned off.
    test(
      'turning scanning off deletes a marker that could not be read',
      () async {
        final files = _PendingScanFiles();
        existingAccountDir();
        await files.writePendingScan(tempDir.path, (startHeight: 975000));
        var unreadable = true;
        final guarded = _UnreadableOnce(() => unreadable);
        final (repo, _) = await open(guarded);
        expect(hasPendingScan(repo), isFalse);
        unreadable = false;

        expect(await repo.stopScan(), isA<Ok<void, SilentFailure>>());

        expect(await files.readPendingScan(tempDir.path), isNull);
      },
    );

    test('a stop still reaches bwk if the marker cannot be deleted', () async {
      final files = _PendingScanFiles();
      final (repo, ffi) = await open(files);
      await repo.startScan(startHeight: 975000);
      files.beforeWrite = (pending) async {
        if (pending == null) throw const FileSystemException('disk full');
      };

      expect(await repo.stopScan(), isA<Ok<void, SilentFailure>>());

      expect(ffi.stopCalls, 1);
    });

    test('clear is refused mid-pass, then drops the marker', () async {
      final notifications = StreamController<SpNotification>();
      addTearDown(notifications.close);
      final files = _PendingScanFiles();
      final (repo, ffi) = await open(files, native: notifications);
      expect(
        await repo.startScan(startHeight: 975000),
        isA<Ok<void, SilentFailure>>(),
      );
      notifications.add(const SpNotification.scanStarted(from: 975000, to: 9));
      await pumpEventQueue();

      expect(await repo.clearScanState(), isA<Err<void, SilentFailure>>());
      expect(ffi.clearCalls, 0);

      notifications.add(const SpNotification.scanStopped());
      await pumpEventQueue();

      expect(await repo.clearScanState(), isA<Ok<void, SilentFailure>>());
      expect(ffi.clearCalls, 1);
      expect(await files.readPendingScan(tempDir.path), isNull);
    });

    test('a clear that fails keeps the marker', () async {
      final files = _PendingScanFiles();
      existingAccountDir();
      await files.writePendingScan(tempDir.path, (startHeight: 975000));
      final (repo, ffi) = await open(files);
      ffi.clearScanError = const SpError.other(message: 'clear failed');

      expect(await repo.clearScanState(), isA<Err<void, SilentFailure>>());

      expect(ffi.clearCalls, 1);
      expect(await files.readPendingScan(tempDir.path), (startHeight: 975000));
      expect(hasPendingScan(repo), isTrue);
    });

    test('a clear that cannot drop the marker clears nothing', () async {
      final files = _PendingScanFiles();
      existingAccountDir();
      await files.writePendingScan(tempDir.path, (startHeight: 975000));
      final (repo, ffi) = await open(files);
      files.beforeWrite = (_) async {
        throw const FileSystemException('disk full');
      };

      expect(await repo.clearScanState(), isA<Err<void, SilentFailure>>());

      expect(ffi.clearCalls, 0);
    });
  });

  group('automatic scan admission', () {
    Future<(BwkSpAccountRepository, _OpeningDatasource)> open(
      SpAccountFilesDatasource files, {
      StreamController<SpNotification>? native,
      bool Function()? isScannerWanted,
    }) async {
      existingAccountDir();
      final events = native ?? StreamController<SpNotification>();
      // Scanned before: what refuses a start here is the admission, not the
      // rule about a wallet that was never scanned.
      final ffi = _OpeningDatasource(notifications: events.stream)
        ..releaseOpen.complete()
        ..lastScannedHeightValue = 900000;
      final repo = BwkSpAccountRepository(
        ffi: ffi,
        files: files,
        isScannerWanted: isScannerWanted ?? () => true,
        isForeground: () => true,
        turnScanningOff: () async {},
      );
      expect(await createOn(repo), isA<Ok<void, SilentFailure>>());
      // The stream closes first, so a scanner still alive is not waited for.
      addTearDown(repo.dispose);
      addTearDown(events.close);
      return (repo, ffi);
    }

    test('checks live admission again at the native launch boundary', () async {
      var wanted = true;
      final (repo, ffi) = await open(
        _PendingScanFiles(),
        isScannerWanted: () => wanted,
      );
      final launch = repo.startScan(
        automatic: (revision: repo.scanRevision, maxBlocks: _maxBlocks),
      );
      wanted = false;
      await launch;
      expect(ffi.scanStarts, isEmpty);
    });

    // The user's start is not the app's to refuse: it is what turns scanning
    // on.
    test('a start the user asks for needs no admission', () async {
      final (repo, ffi) = await open(
        _PendingScanFiles(),
        isScannerWanted: () => false,
      );

      expect(await repo.startScan(), isA<Ok<void, SilentFailure>>());

      expect(ffi.scanStarts, [null]);
    });

    test('a decision made before a stop is refused', () async {
      final files = _PendingScanFiles();
      final (repo, ffi) = await open(files);
      final revision = repo.scanRevision;
      expect(await repo.stopScan(), isA<Ok<void, SilentFailure>>());

      final result = await repo.startScan(
        automatic: (revision: revision, maxBlocks: _maxBlocks),
      );

      expect(result, isA<Ok<void, SilentFailure>>());
      expect(ffi.scanStarts, isEmpty);
      expect(
        repo.scanRevision,
        isNot(revision),
        reason: 'the stop moved the state the decision belonged to',
      );
    });

    test('a decision made before a clear is refused', () async {
      final files = _PendingScanFiles();
      final (repo, ffi) = await open(files);
      final revision = repo.scanRevision;
      expect(await repo.clearScanState(), isA<Ok<void, SilentFailure>>());

      final result = await repo.startScan(
        automatic: (revision: revision, maxBlocks: _maxBlocks),
      );

      expect(result, isA<Ok<void, SilentFailure>>());
      expect(ffi.scanStarts, isEmpty);
    });

    test('a decision made during Clear expires when Clear ends', () async {
      final entered = Completer<void>();
      final release = Completer<void>();
      final files = _PendingScanFiles();
      existingAccountDir();
      await files.writePendingScan(tempDir.path, (startHeight: 975000));
      final (repo, ffi) = await open(files);
      files.beforeWrite = (pending) async {
        if (pending != null) return;
        entered.complete();
        await release.future;
      };

      final clear = repo.clearScanState();
      await entered.future;
      final revision = repo.scanRevision;
      release.complete();
      expect(await clear, isA<Ok<void, SilentFailure>>());
      await repo.startScan(
        automatic: (revision: revision, maxBlocks: _maxBlocks),
      );
      expect(ffi.scanStarts, isEmpty);
    });

    test(
      'a newer header tip invalidates a queued automatic decision',
      () async {
        final events = StreamController<SpNotification>();
        addTearDown(events.close);
        final (repo, ffi) = await open(_PendingScanFiles(), native: events);
        final revision = repo.scanRevision;
        events.add(
          const SpNotification.headerProgressStarted(
            phase: HeaderProgressPhase.initialSync,
            start: 900000,
            end: 970181,
          ),
        );
        await Future<void>.delayed(Duration.zero);

        final result = await repo.startScan(
          automatic: (revision: revision, maxBlocks: _maxBlocks),
        );

        expect(result, isA<Ok<void, SilentFailure>>());
        expect(ffi.scanStarts, isEmpty);
      },
    );
  });

  group('restampMissingTimestamps', () {
    test('restamps through the live session', () {
      final ffi = _FakeFfiDatasource();
      final repo = makeRepo(ffi: ffi);

      final result = repo.restampMissingTimestamps();

      expect(result, isA<Ok<void, SilentFailure>>());
      expect(ffi.restampCalls, 1);
    });

    test('skips with no live session', () {
      final ffi = _FakeFfiDatasource(session: false);
      final repo = makeRepo(ffi: ffi);

      final result = repo.restampMissingTimestamps();

      expect(result, isA<Ok<void, SilentFailure>>());
      expect(ffi.restampCalls, 0);
    });

    test('skips while a scan pass runs', () async {
      final native = StreamController<SpNotification>();
      addTearDown(native.close);
      final ffi = _FakeFfiDatasource(notifications: native.stream);
      final repo = makeRepo(ffi: ffi);
      final sub = repo.notifications.listen((_) {});
      addTearDown(sub.cancel);
      native.add(const SpNotification.scanStarted(from: 1, to: 9));
      await pumpEventQueue();

      final result = repo.restampMissingTimestamps();

      expect(result, isA<Ok<void, SilentFailure>>());
      expect(ffi.restampCalls, 0);
    });

    test('skips while an electrum restart holds the account lock', () async {
      final ffi = _FakeFfiDatasource()..restart = Completer<void>();
      final repo = makeRepo(ffi: ffi);
      final restarting = repo.restartElectrum();

      final during = repo.restampMissingTimestamps();
      ffi.restart!.complete();
      await restarting;
      final after = repo.restampMissingTimestamps();

      expect(during, isA<Ok<void, SilentFailure>>());
      expect(after, isA<Ok<void, SilentFailure>>());
      expect(ffi.restampCalls, 1);
    });

    test('maps an FFI throw to a failure', () {
      final repo = makeRepo(
        ffi: _FakeFfiDatasource(
          restampError: const SpError.other(message: 'lock poisoned'),
        ),
      );

      final result = repo.restampMissingTimestamps();

      expect(
        (result as Err<void, SilentFailure>).failure,
        isA<SilentUnexpected>(),
      );
    });
  });

  group('preparePsbt', () {
    test('asks bwk to keep a change of 600 sats or more', () async {
      final ffi = _FakeFfiDatasource();
      final repo = makeRepo(ffi: ffi);

      final result = await repo.preparePsbt(
        recipients: const [],
        feerateSatVb: BigInt.one,
      );

      expect(result, isA<Ok<SilentTxDraft, SilentFailure>>());
      expect(ffi.changeDustThreshold, BigInt.from(600));
    });
  });

  group('FFI error mapping', () {
    // Asserted through a real call rather than the mapper in isolation, so the
    // test also pins that the boundary actually routes throws through it.
    Future<SilentFailure> failureFromStopScan(Object thrown) async {
      final repo = makeRepo(ffi: _FakeFfiDatasource(stopScanError: thrown));
      await repo.startScan();
      return (await repo.stopScan() as Err<void, SilentFailure>).failure;
    }

    test('a drifted simulation maps to SilentSimulationDrifted', () async {
      final failure = await failureFromStopScan(
        const SpError.simulationDrifted(detail: 'coin abc:0 not found'),
      );

      expect(failure, isA<SilentSimulationDrifted>());
      expect(failure.logMessage, contains('abc:0'));
    });

    test('a foreign FFI error keeps its text out of the failure', () async {
      final failure = await failureFromStopScan(
        StateError('sentinel https://electrum.example'),
      );

      expect(failure, isA<SilentUnexpected>());
      expect(failure.logMessage, 'StateError');
    });

    test('an Other error keeps its message out of the failure', () async {
      final failure = await failureFromStopScan(
        const SpError.other(message: 'sentinel https://blindbit.example'),
      );

      expect(failure, isA<SilentUnexpected>());
      expect(failure.logMessage, isNot(contains('sentinel')));
    });

    test('a dispose timeout maps to SilentSessionBusy', () async {
      expect(
        await failureFromStopScan(const SpError.disposeTimedOut()),
        isA<SilentSessionBusy>(),
      );
    });

    test('a running scanner maps to SilentScanBusy', () async {
      expect(
        await failureFromStopScan(const SpError.scannerAlreadyRunning()),
        isA<SilentScanBusy>(),
      );
    });

    test('anything else maps to the catch-all', () async {
      expect(
        await failureFromStopScan(const SpError.other(message: 'boom')),
        isA<SilentUnexpected>(),
      );
      expect(
        await failureFromStopScan(StateError('not an SpError')),
        isA<SilentUnexpected>(),
      );
    });
  });
}
