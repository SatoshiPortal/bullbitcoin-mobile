import 'package:silent/src/domain/usecases/get_sp_feature_gate_usecase.dart';

import 'dart:async';

import 'package:silent/src/domain/usecases/get_sp_secret_usecase.dart';
import 'package:silent/src/domain/entities/sp_backend_kind.dart';
import 'package:silent/src/domain/entities/sp_backend_defaults.dart';
import 'package:silent/src/domain/entities/sp_coin.dart';
import 'package:primitives/primitives.dart';
import 'package:silent/src/domain/entities/sp_notification.dart';
import 'package:silent/src/domain/entities/sp_scan_status.dart';
import 'package:silent/src/domain/entities/sp_payment.dart';
import 'package:silent/src/domain/entities/sp_recipient.dart';
import 'package:silent/src/domain/entities/sp_tx_draft.dart';
import 'package:silent/src/domain/ports/sp_account_files_port.dart';
import 'package:silent/src/domain/ports/sp_payments_port.dart';
import 'package:silent/src/domain/ports/sp_scan_control_port.dart';
import 'package:silent/src/domain/ports/sp_scan_port.dart';
import 'package:silent/src/domain/repositories/sp_account_repository.dart';
import 'package:silent/src/domain/repositories/sp_auto_scan_repository.dart';
import 'package:silent/src/domain/ports/sp_backend_probe_port.dart';
import 'package:silent/src/domain/repositories/sp_backend_config_repository.dart';
import 'package:silent/src/domain/entities/sp_backend_config.dart';
import 'package:silent/src/domain/entities/sp_balance.dart';
import 'package:silent/src/domain/sp_config.dart';
import 'package:silent/src/domain/silent_failure.dart';
import 'package:silent/src/domain/entities/sp_notif_log.dart';
import 'package:silent/src/domain/entities/sp_update.dart';
import 'package:silent/src/domain/entities/sp_wallet.dart';
import 'package:mocktail/mocktail.dart';
import 'package:secrets/secrets.dart';
import 'package:secrets/testing.dart';

/// Shared mocktail doubles + builders for the SP domain use case tests. The use
/// case tests need `verify()` on collaborator calls, so they mock these two
/// (rather than use the in-memory fakes above). Kept here so the declarations
/// and fixture values live once instead of being copy-pasted per file.
class MockSpAccountRepository extends Mock
    implements
        SpAccountRepository,
        SpAccountFilesPort,
        SpScanPort,
        SpScanControlPort,
        SpPaymentsPort {}

class MockGetSpSecretUsecase extends Mock implements GetSpSecretUsecase {}

/// A real handle over an in-memory keystore: `Secret` is final, so it cannot
/// be mocked, and a handle carries no words anyway.
Future<Secret> spSecret() async {
  FakeSecureStoragePlatform().install();
  final secrets = Secrets(
    authority: unlockedSessionAuthority(),
    scratchDirectory: () async => '/tmp',
  );
  final imported = await secrets.import(
    words: [...List.filled(11, 'abandon'), 'about'],
    language: Language.english,
  );
  return (imported as Ok<Secret, SecretFailure>).value;
}

SpBackendConfig spBackendConfig({
  BitcoinNetwork network = BitcoinNetwork.regtest,
  String blindbitUrl = 'http://blindbit.example',
  String electrumUrl = 'tcp://electrum.example:50001',
}) => SpBackendConfig(
  network: network,
  blindbitUrl: blindbitUrl,
  electrumUrl: electrumUrl,
);

SilentWallet spWallet({
  BitcoinNetwork? network = BitcoinNetwork.mainnet,
  String spAddress = 'sp1qexample',
  Sats? confirmedSat,
  Sats? totalUnifiedSat,
  bool isScanning = false,
  bool hasPendingScan = false,
  int? lastScannedHeight,
}) {
  final balance = SilentBalance(
    confirmedSat: confirmedSat ?? Sats.fromInt(10),
    totalUnifiedSat: totalUnifiedSat ?? Sats.fromInt(20),
    spendableSat: totalUnifiedSat ?? Sats.fromInt(20),
  );
  // The exact regression suite also runs against the pre-provenance API.
  try {
    return Function.apply(SilentWallet.new, const [], {
      #network: network,
      #spAddress: spAddress,
      #balance: balance,
      #isScanning: isScanning,
      #hasPendingScan: hasPendingScan,
      #lastScannedHeight: lastScannedHeight,
    }) as SilentWallet;
  } on NoSuchMethodError {
    return SilentWallet(
      spAddress: spAddress,
      balance: balance,
      isScanning: isScanning,
      lastScannedHeight: lastScannedHeight,
    );
  }
}

/// In-memory fake of [SpAccountRepository]. The repo-rule prefers fakes over
/// mocks for a datasource/repository: this behaves like a set-up, non-revoked
/// session and, crucially, counts every [startScan] call so a test can assert
/// exactly when a scan is and is not triggered.
///
/// Toggle [hasSessionValue] / [sentinel] to model a fresh, revoked, or
/// not-yet-established wallet. All async reads default to `Ok`.
class FakeSpAccountRepository
    implements
        SpAccountRepository,
        SpAccountFilesPort,
        SpScanPort,
        SpScanControlPort,
        SpPaymentsPort {
  FakeSpAccountRepository({
    SilentWallet? wallet,
    this.hasSessionValue = true,
    this.sentinel = false,
    this.accountDir = true,
    this.networkValue = BitcoinNetwork.regtest,
  }) : _wallet =
           wallet ??
           SilentWallet(
             spAddress: 'sp1qfake',
             balance: SilentBalance(
               confirmedSat: Sats.zero,
               totalUnifiedSat: Sats.zero,
               spendableSat: Sats.zero,
             ),
             isScanning: false,
           );

  SilentWallet _wallet;
  bool hasSessionValue;
  bool sentinel;
  bool accountDir;
  BitcoinNetwork? networkValue;

  /// How many times the Rust scan was reached. Stays 0 unless the user
  /// explicitly triggers a scan.
  int startScanCount = 0;

  /// Start height of the most recent scan, so a test can assert where it began.
  int? lastScanStartHeight;

  /// Live tip returned by [currentBlockHeight].
  int currentBlockHeightValue = 0;

  /// Model a live tip read that fails (no session, dead FFI).
  bool currentBlockHeightShouldFail = false;

  /// When set, [currentBlockHeight] returns this future instead, so a test can
  /// hold the read open (timeout and cancellation cases).
  Future<Result<int, SilentFailure>>? currentBlockHeightOverride;

  /// How many times a live session was created (setup / reconstruct).
  int createCount = 0;

  /// Model a create/wipe that fails on disk (used by the setup use case tests).
  bool createShouldFail = false;
  bool wipeShouldFail = false;

  final _notifications = StreamController<SpNotification>.broadcast();
  final _updates = StreamController<SilentUpdate>.broadcast();
  final _notifLog = StreamController<SpNotifLogLine>.broadcast();
  final _scanStatus = StreamController<SpScanStatus>.broadcast();

  void emitNotification(SpNotification n) => _notifications.add(n);

  /// What the scanner reports doing; a new listener gets it first, as with the
  /// live repository.
  SpScanStatus scanStatusValue = SpScanStatus.idle;

  void emitScanStatus(SpScanStatus status) {
    scanStatusValue = status;
    _scanStatus.add(status);
  }

  @override
  SpScanStatus get scanStatusNow => scanStatusValue;

  /// Follows the status, unless a test says otherwise: the live repository
  /// also counts a scanner started for a retry, whose status still reads
  /// retrying.
  bool? isScannerRunningValue;

  @override
  bool get isScannerRunning =>
      isScannerRunningValue ??
      switch (scanStatusValue.activity) {
        SpScanActivity.starting ||
        SpScanActivity.scanning ||
        SpScanActivity.watching => true,
        SpScanActivity.idle ||
        SpScanActivity.retrying ||
        SpScanActivity.stopping => false,
      };

  @override
  Stream<SpScanStatus> get scanStatus => Stream.multi((observer) {
    final live = _scanStatus.stream.listen(observer.add);
    observer.onCancel = live.cancel;
    observer.add(scanStatusValue);
  });

  Future<void> disposeStreams() async {
    await _notifications.close();
    await _updates.close();
    await _notifLog.close();
    await _scanStatus.close();
  }

  @override
  Future<Result<void, SilentFailure>> createFromSecret({
    required BitcoinNetwork network,
    required Secret secret,
    required String blindbitUrl,
    required String electrumUrl,
    int fetchConcurrencyFactor = SpConfig.defaultFetchConcurrencyFactor,
    int matchConcurrencyFactor = SpConfig.defaultMatchConcurrencyFactor,
    int minScanAmountSat = SpConfig.defaultMinScanAmountSat,
  }) async {
    if (createShouldFail) {
      return const Err(SilentUnexpected('SP account create failed'));
    }
    createCount++;
    hasSessionValue = true;
    return const Ok(null);
  }

  @override
  Future<Result<void, SilentFailure>> dispose() async {
    hasSessionValue = false;
    return const Ok(null);
  }

  @override
  bool get hasSession => hasSessionValue;

  @override
  bool get teardownInProgress => false;

  @override
  void beginTeardown() {}

  @override
  void endTeardown() {}

  @override
  Future<Result<bool, SilentFailure>> accountDirExists() async =>
      Ok(accountDir);

  @override
  Future<Result<void, SilentFailure>> writeRevokedSentinel({
    bool skipIfPresent = false,
  }) async {
    sentinel = true;
    return const Ok(null);
  }

  @override
  Future<Result<bool, SilentFailure>> backupAccountDir() async =>
      const Ok(false);

  @override
  Future<Result<bool, SilentFailure>> restoreAccountDir() async =>
      const Ok(false);

  @override
  Future<Result<void, SilentFailure>> discardBackup() async => const Ok(null);

  @override
  Future<Result<bool, SilentFailure>> adoptNewestBackup() async =>
      const Ok(false);

  @override
  Future<Result<void, SilentFailure>> deleteOrphanBackups() async =>
      const Ok(null);

  @override
  Future<Result<bool, SilentFailure>> hasRevokedSentinel() async =>
      Ok(sentinel);

  @override
  Future<Result<void, SilentFailure>> deleteAccountDir() async {
    if (wipeShouldFail) {
      return const Err(SilentUnexpected('account dir delete failed on disk'));
    }
    accountDir = false;
    sentinel = false;
    return const Ok(null);
  }

  @override
  Result<SilentWallet, SilentFailure> snapshot() => Ok(_wallet);

  @override
  Result<SilentBalance, SilentFailure> balance() => Ok(_wallet.balance);

  @override
  bool get isScanningCached => _wallet.isScanning;

  @override
  Future<Result<String, SilentFailure>> generateTaprootAddress() async =>
      const Ok<String, SilentFailure>('bcrt1pfake');

  @override
  Future<Result<List<SpPayment>, SilentFailure>> history() async =>
      const Ok<List<SpPayment>, SilentFailure>(<SpPayment>[]);

  @override
  Future<Result<List<SpCoin>, SilentFailure>> coins() async =>
      const Ok<List<SpCoin>, SilentFailure>(<SpCoin>[]);

  /// How many times the missing tx times were restamped.
  int restampCount = 0;

  @override
  Result<void, SilentFailure> restampMissingTimestamps() {
    restampCount++;
    return const Ok(null);
  }

  /// Revision reported for [scanRevision]. Bump it to model a session recycle
  /// or a scan-state change between a caller's decision and its launch.
  int scanRevisionValue = 0;

  /// Admissions refused because the state moved on since they were decided.
  int automaticRefusals = 0;

  /// Runs at the top of [startScan], before the admission check: models a
  /// session recycle or a scan-state change landing between the caller's
  /// decision and its launch.
  void Function()? beforeScanOnce;

  @override
  int get scanRevision => scanRevisionValue;

  void setScanSnapshot(SilentWallet wallet) => _wallet = wallet;

  /// Whether the most recent start was one the app decided on its own (true)
  /// or one the user asked for (false); null before any start.
  bool? lastScanWasAutomatic;

  /// How many times the scanner was told to stop because scanning was turned
  /// off.
  int stopScanCount = 0;

  /// Starts the app asked for that only the user may ask for.
  int unaskedRefusals = 0;

  /// What the live repository is given to turn scanning off with.
  Future<void> Function()? turnScanningOff;

  @override
  Future<Result<void, SilentFailure>> startScan({
    int? startHeight,
    SpAutomaticScanAdmission? automatic,
  }) async {
    beforeScanOnce?.call();
    // Same admission the live repository applies, so a test that moves the
    // state must see the scan refused rather than merely unrecorded.
    if (automatic != null && automatic.revision != scanRevisionValue) {
      automaticRefusals++;
      return const Ok<void, SilentFailure>(null);
    }
    // The live repository turns scanning off rather than start, unasked, a
    // wallet that was never scanned.
    if (automatic != null &&
        !_wallet.hasPendingScan &&
        _wallet.lastScannedHeight == null) {
      unaskedRefusals++;
      await turnScanningOff?.call();
      return const Ok<void, SilentFailure>(null);
    }
    startScanCount++;
    lastScanStartHeight = startHeight;
    lastScanWasAutomatic = automatic != null;
    // A scanner that was started shows as starting, as with the live one.
    scanStatusValue = const SpScanStatus(activity: SpScanActivity.starting);
    return const Ok<void, SilentFailure>(null);
  }

  @override
  Future<Result<void, SilentFailure>> stopScan() async {
    stopScanCount++;
    scanStatusValue = SpScanStatus.idle;
    return const Ok(null);
  }

  @override
  Future<Result<void, SilentFailure>> clearScanState() async {
    _wallet = _withWallet(hasPendingScan: false);
    return const Ok<void, SilentFailure>(null);
  }

  /// How many times the listener was restarted.
  int restartElectrumCount = 0;

  @override
  Future<Result<void, SilentFailure>> restartElectrum() async {
    restartElectrumCount++;
    return const Ok(null);
  }

  /// Replace the snapshot the port reports, for the scan policy tests.
  void setWalletForTest(SilentWallet wallet) => _wallet = wallet;

  // Keeps every field this helper does not override: a test that flips the
  // scanning flag must not silently drop the pending-scan marker.
  SilentWallet _withWallet({bool? isScanning, bool? hasPendingScan}) =>
      SilentWallet(
        network: _wallet.network,
        spAddress: _wallet.spAddress,
        balance: _wallet.balance,
        isScanning: isScanning ?? _wallet.isScanning,
        hasPendingScan: hasPendingScan ?? _wallet.hasPendingScan,
        lastScannedHeight: _wallet.lastScannedHeight,
      );

  /// Model a scan already in flight, which owns the session.
  void setScanningForTest(bool isScanning) {
    _wallet = _withWallet(isScanning: isScanning);
  }

  @override
  Result<int, SilentFailure> minBirthdayHeight() => const Ok(0);

  @override
  Future<Result<SilentTxDraft, SilentFailure>> preparePsbt({
    required List<SilentRecipient> recipients,
    required BigInt feerateSatVb,
  }) async => const Err<SilentTxDraft, SilentFailure>(
    SilentUnexpected('not supported in fake'),
  );

  @override
  Future<Result<String, SilentFailure>> finalizeSignBroadcast({
    required SilentTxDraft draft,
  }) async => const Err<String, SilentFailure>(
    SilentUnexpected('not supported in fake'),
  );

  @override
  Result<BitcoinNetwork?, SilentFailure> network() => Ok(networkValue);

  /// Tip reported to the scan policy; null models "header store has not said".
  int? chainTipValue;

  @override
  int? chainTip() => chainTipValue;

  int stopFollowingCalls = 0;

  @override
  Future<void> stopFollowingWhenIdle() async {
    stopFollowingCalls++;
    scanStatusValue = SpScanStatus.idle;
  }

  /// Tip only the header store knows (bwk did not report it); a refresh reads
  /// it into [chainTipValue].
  int? storeTipValue;
  int refreshChainTipCalls = 0;

  @override
  Future<void> refreshChainTip() async {
    refreshChainTipCalls++;
    if (storeTipValue case final tip?) chainTipValue = tip;
  }

  @override
  Future<Result<int, SilentFailure>> currentBlockHeight() async {
    final override = currentBlockHeightOverride;
    if (override != null) return override;
    if (currentBlockHeightShouldFail) {
      return const Err(SilentUnexpected('no live session'));
    }
    return Ok(currentBlockHeightValue);
  }

  @override
  Stream<SpNotification> get notifications => _notifications.stream;

  @override
  List<SpNotifLogLine> get notificationLog => const <SpNotifLogLine>[];

  @override
  Stream<SpNotifLogLine> get notificationLogStream => _notifLog.stream;

  @override
  Stream<SilentUpdate> get updates => _updates.stream;

  @override
  void notifySetupChanged() => _updates.add(const SilentSetupChanged());

  @override
  void notifyBalanceChanged(Sats totalUnifiedSat) =>
      _updates.add(SilentBalanceChanged(totalUnifiedSat));

  void notifyChainTipChanged(int tip) =>
      _updates.add(SilentChainTipChanged(tip));
}

/// In-memory fake of [SpBackendConfigRepository]. Holds one config; [fetch]
/// returns it (or `Ok(null)` when absent). Set [failFetch] to model a corrupt
/// stored config.
class FakeSpBackendConfigRepository implements SpBackendConfigRepository {
  bool _isSetUp = false;

  @override
  bool get isSetUpNow => _isSetUp;

  @override
  void setIsSetUpNow({required bool isSetUp}) => _isSetUp = isSetUp;

  SpBackendConfig? _config;

  /// The birthday kept beside the config.
  int? birthday;

  /// Model a birthday write that fails on disk.
  bool birthdaySaveShouldFail = false;

  /// Model a corrupt stored config: callers fold this to "not configured".
  bool failFetch = false;

  /// Model the storage read itself failing (a locked keystore). Kept apart from
  /// [failFetch]: this one must never read as "no wallet".
  bool readShouldFail = false;

  /// Model a save that fails on disk (used by the setup use case tests).
  bool saveShouldFail = false;

  @override
  Future<Result<void, SilentFailure>> save(SpBackendConfig config) async {
    if (saveShouldFail) {
      return const Err(SilentUnexpected('save failed on disk'));
    }
    _config = config;
    return const Ok(null);
  }

  @override
  Future<Result<SpBackendConfig?, SilentFailure>> fetch() async {
    if (readShouldFail) {
      return const Err<SpBackendConfig?, SilentFailure>(
        SilentUnexpected('config read failed'),
      );
    }
    if (failFetch) {
      return const Err<SpBackendConfig?, SilentFailure>(
        SilentConfigInvalid('corrupt stored config'),
      );
    }
    return Ok<SpBackendConfig?, SilentFailure>(_config);
  }

  @override
  Future<Result<void, SilentFailure>> delete() async {
    _config = null;
    birthday = null;
    return const Ok(null);
  }

  @override
  Future<Result<int?, SilentFailure>> birthdayHeight() async {
    if (readShouldFail) {
      return const Err(SilentUnexpected('birthday read failed'));
    }
    return Ok(_config == null ? null : birthday);
  }

  @override
  Future<Result<void, SilentFailure>> recordBirthdayHeight(int height) async {
    if (birthdaySaveShouldFail) {
      return const Err(SilentUnexpected('birthday save failed on disk'));
    }
    final known = birthday;
    if (_config != null && (known == null || height < known)) birthday = height;
    return const Ok(null);
  }
}

/// In-memory fake of [SpBackendProbePort]. Connecting always succeeds; the
/// regtest fetch resolves to whatever the test set.
class FakeSpBackendProbe implements SpBackendProbePort {
  /// What the regtest fetch resolves to. Left null it fails, which is what the
  /// tests that never take the regtest branch want.
  Result<SpBackendDefaults, SilentFailure>? regtestDefaults;
  int fetchRegtestDefaultsCalls = 0;

  @override
  Future<Result<void, SilentFailure>> blindbitTip(String url) async =>
      const Ok(null);

  @override
  Future<Result<void, SilentFailure>> testBackend(
    SpBackendKind kind,
    String url,
  ) async => const Ok(null);

  @override
  Future<Result<SpBackendDefaults, SilentFailure>>
  fetchRegtestDefaults() async {
    fetchRegtestDefaultsCalls++;
    return regtestDefaults ??
        const Err(SilentUnexpected('fetchRegtestDefaults not used in tests'));
  }
}

SilentPaymentKeychain spKeychain(FakeSecureStoragePlatform platform) {
  platform.install();
  return Secrets(
    authority: unlockedSessionAuthority(),
    scratchDirectory: () async => '/tmp',
  ).silentPaymentKeychain;
}

/// In-memory fake of [SpAutoScanRepository]; the choice is not persisted in
/// tests.
class FakeSpAutoScanRepository implements SpAutoScanRepository {
  bool? stored;
  bool _isEnabled = true;
  final _changes = StreamController<bool>.broadcast();

  /// Model a keystore write that fails; the choice still holds in memory.
  bool saveShouldFail = false;

  // As in the live store: an explicit off holds for the session, whatever the
  // stored value reads back as.
  bool _sessionOptOut = false;

  @override
  bool get isEnabledNow => _isEnabled;

  @override
  Stream<bool> get changes => _changes.stream;

  void _set(bool isEnabled) {
    if (isEnabled == _isEnabled) return;
    _isEnabled = isEnabled;
    _changes.add(isEnabled);
  }

  @override
  Future<Result<void, SilentFailure>> warmUp() async {
    if (!_sessionOptOut) _set(stored ?? true);
    return const Ok(null);
  }

  @override
  Future<Result<void, SilentFailure>> save({required bool isEnabled}) async {
    _sessionOptOut = !isEnabled;
    _set(isEnabled);
    if (saveShouldFail) {
      return const Err(SilentUnexpected('Silent auto-scan write failed'));
    }
    stored = isEnabled;
    return const Ok(null);
  }
}

class FakeSpFeatureGateUsecase implements GetSpFeatureGateUsecase {
  bool allowed;
  FakeSpFeatureGateUsecase({this.allowed = true});
  @override
  Future<bool> execute({
    BitcoinNetwork? network,
    SpBackendConfig? config,
    bool allowUnconfigured = false,
  }) async => allowed;

  @override
  Future<Result<bool, SilentFailure>> check({
    BitcoinNetwork? network,
    SpBackendConfig? config,
    bool allowUnconfigured = false,
  }) async => Ok(allowed);
}
