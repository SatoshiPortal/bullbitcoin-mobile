import 'dart:async';

import 'package:silent/src/watchers/sp_header_retry_watcher.dart';
import 'package:silent/src/domain/silent_failure.dart';
import 'package:silent/src/watchers/sp_notifications_watcher.dart';
import 'package:silent/src/domain/usecases/clear_sp_scan_state_usecase.dart';
import 'package:silent/src/domain/usecases/ensure_sp_session_usecase.dart';
import 'package:silent/src/domain/usecases/generate_taproot_address_usecase.dart';
import 'package:silent/src/domain/usecases/load_sp_wallet_data_usecase.dart';
import 'package:silent/src/domain/usecases/restamp_sp_payment_times_usecase.dart';
import 'package:silent/src/domain/usecases/resync_sp_listener_usecase.dart';
import 'package:silent/src/domain/usecases/revoke_sp_wallet_usecase.dart';
import 'package:silent/src/domain/usecases/scan_sp_wallet_usecase.dart';
import 'package:silent/src/domain/usecases/stop_sp_scan_usecase.dart';
import 'package:silent/src/domain/usecases/watch_sp_notifications_usecase.dart';
import 'package:silent/src/domain/usecases/watch_sp_scan_status_usecase.dart';
import 'package:silent/src/domain/usecases/watch_sp_updates_usecase.dart';
import 'package:silent/src/domain/entities/sp_update.dart';
import 'package:silent/src/domain/entities/sp_scan_status.dart';
import 'package:silent/src/domain/entities/sp_coin.dart';
import 'package:primitives/primitives.dart';
import 'package:silent/src/domain/entities/sp_payment.dart';
import 'package:silent/src/domain/entities/sp_balance.dart';
import 'package:silent/src/domain/entities/sp_wallet.dart';
import 'package:silent/src/presentation/sp_cubit.dart';
import 'package:silent/src/domain/usecases/get_sp_auto_scan_usecase.dart';
import 'package:silent/src/domain/usecases/get_sp_scan_server_tip_usecase.dart';
import 'package:silent/src/domain/usecases/set_sp_auto_scan_usecase.dart';
import 'package:mocktail/mocktail.dart';

import 'sp_fakes.dart';

import 'package:silent/src/domain/entities/sp_wallet_data.dart';

/// Parameterized [SpWalletData] builder shared by the SP cubit + UI tests. A
/// test tweaks only the toggle it cares about; everything else keeps a sane
/// loaded-wallet default. [confirmedSat] defaults [totalUnifiedSat] so a single
/// number sets both.
SpWalletData spWalletData({
  String spAddress = 'sp1qtest',
  SilentBalance? balance,
  Sats? confirmedSat,
  Sats? totalUnifiedSat,
  bool isScanning = false,
  bool hasPendingScan = false,
  int? lastScannedHeight,
  List<SpPayment> history = const <SpPayment>[],
  List<SpCoin> coins = const <SpCoin>[],
  BitcoinNetwork? network = BitcoinNetwork.mainnet,
  int? chainTip,
  int minBirthdayHeight = 0,
  int? birthdayHeight,
}) => SpWalletData(
  wallet: SilentWallet(
    spAddress: spAddress,
    balance:
        balance ??
        SilentBalance(
          confirmedSat: confirmedSat ?? Sats.zero,
          totalUnifiedSat: totalUnifiedSat ?? confirmedSat ?? Sats.zero,
          spendableSat: totalUnifiedSat ?? confirmedSat ?? Sats.zero,
        ),
    isScanning: isScanning,
    hasPendingScan: hasPendingScan,
    lastScannedHeight: lastScannedHeight,
  ),
  history: history,
  coins: coins,
  network: network,
  chainTip: chainTip,
  minBirthdayHeight: minBirthdayHeight,
  birthdayHeight: birthdayHeight,
);

// Shared mocks + cubit wiring for the SP presentation cubit tests. Each test
// keeps its own stubbing (return values, throws); this only factors out the
// copy-pasted mock declarations and cubit construction.

class MockLoadSpWalletDataUsecase extends Mock
    implements LoadSpWalletDataUsecase {}

class MockGetSpScanServerTipUsecase extends Mock
    implements GetSpScanServerTipUsecase {}

class MockWatchSpNotificationsUsecase extends Mock
    implements WatchSpNotificationsUsecase {}

class MockScanSpWalletUsecase extends Mock implements ScanSpWalletUsecase {}

class MockSpUpdatesUsecase extends Mock implements WatchSpUpdatesUsecase {}

class MockWatchSpScanStatusUsecase extends Mock
    implements WatchSpScanStatusUsecase {}

class MockRestampSpPaymentTimesUsecase extends Mock
    implements RestampSpPaymentTimesUsecase {}

class MockResyncSpListenerUsecase extends Mock
    implements ResyncSpListenerUsecase {}

class MockStopSpScanUsecase extends Mock implements StopSpScanUsecase {}

class MockClearSpScanStateUsecase extends Mock
    implements ClearSpScanStateUsecase {}

class MockRevokeSpWalletUsecase extends Mock implements RevokeSpWalletUsecase {}

class MockGenerateTaprootAddressUsecase extends Mock
    implements GenerateTaprootAddressUsecase {}

class MockEnsureSpSessionUsecase extends Mock
    implements EnsureSpSessionUsecase {}

/// Holds the SpCubit collaborator mocks and builds the cubit. Stubbing stays in
/// the test's `setUp`.
class SpCubitHarness {
  final loadUsecase = MockLoadSpWalletDataUsecase();
  final scanTipUsecase = MockGetSpScanServerTipUsecase();
  final restampUsecase = MockRestampSpPaymentTimesUsecase();
  final watchUsecase = MockWatchSpNotificationsUsecase();
  final ensureUsecase = MockEnsureSpSessionUsecase();
  // Turning scanning on reaches the scan use case, turning it off the stop
  // one, both through the real SetSpAutoScanUsecase.
  final scanUsecase = MockScanSpWalletUsecase();
  final stopUsecase = MockStopSpScanUsecase();
  final clearScanStateUsecase = MockClearSpScanStateUsecase();
  final revokeUsecase = MockRevokeSpWalletUsecase();
  final generateUsecase = MockGenerateTaprootAddressUsecase();
  final resyncUsecase = MockResyncSpListenerUsecase();
  final autoScanRepo = FakeSpAutoScanRepository();
  final updatesUsecase = MockSpUpdatesUsecase();
  final scanStatusUsecase = MockWatchSpScanStatusUsecase();
  // Repository updates (a chain tip read from the header store) for the test
  // to push.
  final updates = StreamController<SilentUpdate>.broadcast();
  final _scanStatus = StreamController<SpScanStatus>.broadcast();
  SpScanStatus _scanStatusNow = SpScanStatus.idle;
  late final autoScanUsecase = SetSpAutoScanUsecase(
    repository: autoScanRepo,
    scanSpWalletUsecase: scanUsecase,
    stopSpScanUsecase: stopUsecase,
  );
  late final getAutoScanUsecase = GetSpAutoScanUsecase(
    repository: autoScanRepo,
  );

  SpCubitHarness() {
    // Turning scanning on or off succeeds unless a test says otherwise. Set
    // here, not in [build], so a stub the test makes before building wins.
    when(() => scanUsecase.execute(startHeight: any(named: 'startHeight')))
        .thenAnswer((_) async => const Ok<void, SilentFailure>(null));
    when(() => stopUsecase.execute())
        .thenAnswer((_) async => const Ok<void, SilentFailure>(null));
  }

  /// What the scanner reports doing. A cubit that subscribes later gets the
  /// latest value first, as the repository hands it out.
  void scan(SpScanStatus status) {
    _scanStatusNow = status;
    _scanStatus.add(status);
  }

  SpCubit build() {
    when(() => updatesUsecase.execute()).thenAnswer((_) => updates.stream);
    when(() => scanStatusUsecase.execute()).thenAnswer(
      (_) => Stream.multi((observer) {
        final live = _scanStatus.stream.listen(observer.add);
        observer.onCancel = live.cancel;
        observer.add(_scanStatusNow);
      }),
    );
    // Default: a re-establish (only fired when the notification stream closes)
    // finds no wallet, so the watcher does not re-subscribe. Tests override it.
    when(() => ensureUsecase.execute()).thenAnswer((_) async => const Ok(null));
    when(() => resyncUsecase.execute())
        .thenAnswer((_) async => const Ok<void, SilentFailure>(null));
    when(() => restampUsecase.execute())
        .thenReturn(const Ok<void, SilentFailure>(null));
    when(() => scanTipUsecase.execute())
        .thenAnswer((_) async => const Err(SilentBackendUnreachable()));
    return SpCubit(
      loadSpWalletDataUsecase: loadUsecase,
      getScanServerTip: scanTipUsecase,
      restampSpPaymentTimesUsecase: restampUsecase,
      spNotificationsWatcher: SpNotificationsWatcher(
        watchSpNotificationsUsecase: watchUsecase,
        ensureSpSessionUsecase: ensureUsecase,
      ),
      clearSpScanStateUsecase: clearScanStateUsecase,
      revokeSpWalletUsecase: revokeUsecase,
      generateTaprootAddressUsecase: generateUsecase,
      headerRetryWatcher: SpHeaderRetryWatcher(
        resyncSpListenerUsecase: resyncUsecase,
      ),
      setSpAutoScanUsecase: autoScanUsecase,
      getSpAutoScanUsecase: getAutoScanUsecase,
      watchSpUpdatesUsecase: updatesUsecase,
      watchSpScanStatusUsecase: scanStatusUsecase,
    );
  }
}
