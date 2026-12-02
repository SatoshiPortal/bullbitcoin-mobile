import 'dart:async';
import 'dart:math';

import 'package:bull_logger/bull_logger.dart';
import 'package:primitives/primitives.dart';
import 'package:silent/src/domain/usecases/clear_sp_scan_state_usecase.dart';
import 'package:silent/src/domain/usecases/generate_taproot_address_usecase.dart';
import 'package:silent/src/domain/usecases/load_sp_wallet_data_usecase.dart';
import 'package:silent/src/domain/usecases/restamp_sp_payment_times_usecase.dart';
import 'package:silent/src/domain/usecases/revoke_sp_wallet_usecase.dart';
import 'package:silent/src/domain/usecases/scan_sp_wallet_usecase.dart';
import 'package:silent/src/domain/usecases/stop_sp_scan_usecase.dart';
import 'package:silent/src/domain/usecases/watch_sp_updates_usecase.dart';
import 'package:silent/src/domain/entities/sp_update.dart';
import 'package:silent/src/watchers/sp_notifications_watcher.dart';
import 'package:silent/src/domain/usecases/get_sp_auto_scan_usecase.dart';
import 'package:silent/src/domain/usecases/get_sp_scan_server_tip_usecase.dart';
import 'package:silent/src/domain/usecases/set_sp_auto_scan_usecase.dart';
import 'package:silent/src/domain/entities/sp_notification.dart';
import 'package:silent/src/domain/sp_blindbit_lag.dart';
import 'package:silent/src/domain/silent_failure.dart';
import 'package:silent/src/presentation/sp_sync_estimator.dart';
import 'package:silent/src/presentation/sp_state.dart';
import 'package:silent/src/watchers/sp_header_retry_watcher.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// Thin presentation cubit: transforms between UI state and SP use cases.
/// No FFI access, no orchestration; all of that lives in the application
/// layer behind the `SpAccountRepository` port.
class SpCubit extends Cubit<SpState> {
  final LoadSpWalletDataUsecase _loadSpWalletDataUsecase;
  final GetSpScanServerTipUsecase _getScanServerTip;
  final RestampSpPaymentTimesUsecase _restampSpPaymentTimesUsecase;
  final SpNotificationsWatcher _spNotificationsWatcher;
  final ScanSpWalletUsecase _scanSpWalletUsecase;
  final StopSpScanUsecase _stopSpScanUsecase;
  final ClearSpScanStateUsecase _clearSpScanStateUsecase;
  final RevokeSpWalletUsecase _revokeSpWalletUsecase;
  final GenerateTaprootAddressUsecase _generateTaprootAddressUsecase;
  final SetSpAutoScanUsecase _setSpAutoScanUsecase;
  final GetSpAutoScanUsecase _getSpAutoScanUsecase;
  final WatchSpUpdatesUsecase _watchSpUpdatesUsecase;

  StreamSubscription<SpNotification>? _notificationSub;
  StreamSubscription<SilentUpdate>? _updateSub;
  final SpSyncEstimator _etaEstimator = SpSyncEstimator();

  // Synchronous re-entrancy guard for scan(). state.isScanning only flips true
  // on the ScanStarted notification, which arrives after scanOnce has already
  // spawned its background thread, so a double-tap in that window would slip
  // past the state check. This flag closes it at tap time.
  bool _scanInFlight = false;
  int? _scanStartToRetry;

  // The retry policy (attempts + backoff) lives in the watcher; the cubit only
  // reflects the outcome as a status.
  final SpHeaderRetryWatcher _headerRetryWatcher;

  SpCubit({
    required this._loadSpWalletDataUsecase,
    required this._getScanServerTip,
    required this._restampSpPaymentTimesUsecase,
    required this._spNotificationsWatcher,
    required this._scanSpWalletUsecase,
    required this._stopSpScanUsecase,
    required this._clearSpScanStateUsecase,
    required this._revokeSpWalletUsecase,
    required this._generateTaprootAddressUsecase,
    required this._setSpAutoScanUsecase,
    required this._headerRetryWatcher,
    required this._getSpAutoScanUsecase,
    required this._watchSpUpdatesUsecase,
  }) : super(const SpState());

  Future<int?> scanServerTip() async =>
      (await _getScanServerTip.execute()).fold((tip) => tip, (_) => null);

  Future<void> load() async {
    if (isClosed) return;
    emit(state.copyWith(isLoading: true, error: null));
    final result = await _loadSpWalletDataUsecase.execute();
    if (isClosed) return;
    switch (result) {
      case Ok(:final value):
        emit(
          state.copyWith(
            isLoading: false,
            balance: value.wallet.balance,
            spAddress: value.wallet.spAddress,
            history: value.history,
            coins: value.coins,
            lastScannedHeight: value.wallet.lastScannedHeight,
            hasPendingScan: value.wallet.hasPendingScan,
            isScanPaused: value.wallet.isPendingScanPaused,
            network: value.network,
            chainTip: value.chainTip,
            minBirthdayHeight: value.minBirthdayHeight,
            isAutoScanEnabled: _getSpAutoScanUsecase.execute(),
          ),
        );
        // Whether a scan is running is never taken from this read: the
        // subscription replays the running scan and then follows it live, so
        // a read that raced the end of a scan cannot leave it "running".
        // A genuinely revoked wallet returns Err (below) and does not
        // re-subscribe, so the self-heal onDone cannot loop.
        _subscribeToNotifications();
      case Err(:final failure):
        log.warning('SpCubit.load: ${failure.logMessage}');
        // An amount that could not be re-read is unknown, not the last one.
        emit(state.copyWith(isLoading: false, balance: null, error: failure));
        if (failure is! SilentNotSetUp &&
            failure is! SilentRequiresSuperuser &&
            failure is! SilentRequiresDevMode) {
          _subscribeToNotifications();
        }
    }
  }

  /// After the backend config changed: forget what the old servers reported,
  /// then load the new session.
  Future<void> reloadAfterBackendChange() async {
    if (isClosed) return;
    _resetHeaderRetry();
    emit(
      state.copyWith(
        headerValidationStatus: SpHeaderValidationStatus.idle,
        headerValidationPhase: null,
        headerValidationFrom: null,
        headerValidationTo: null,
        headerValidationCurrent: null,
        blindbitLag: null,
      ),
    );
    await load();
  }

  /// Pull-to-refresh: local reads only. Payments the header store can now date
  /// get their time first, so the reload shows it.
  Future<void> pullToRefresh() async {
    if (_restampSpPaymentTimesUsecase.execute() case Err(:final failure)) {
      log.warning('SpCubit.pullToRefresh: restamp: ${failure.logMessage}');
    }
    await load();
  }

  /// Reveal a fresh taproot receive address (explicit user action). Each call
  /// hands out a new never-before-issued address, never re-displays a prior
  /// one, so an address is never given to two payers.
  Future<void> generateTaprootAddress() async {
    if (isClosed) return;
    emit(state.copyWith(isGeneratingAddress: true, error: null));
    final result = await _generateTaprootAddressUsecase.execute();
    if (isClosed) return;
    switch (result) {
      case Ok(:final value):
        emit(
          state.copyWith(
            isGeneratingAddress: false,
            taprootReceiveAddress: value,
          ),
        );
      case Err(:final failure):
        log.warning('SpCubit.generateTaprootAddress: ${failure.logMessage}');
        emit(state.copyWith(isGeneratingAddress: false, error: failure));
    }
  }

  void _subscribeToNotifications() {
    // A tip read from the header store arrives as an update, not a
    // notification: bwk did not report it.
    _updateSub ??= _watchSpUpdatesUsecase.execute().listen((update) {
      if (isClosed || update is! SilentChainTipChanged) return;
      emit(state.copyWith(chainTip: max(update.tip, state.chainTip ?? 0)));
    });
    unawaited(_notificationSub?.cancel());
    // The watcher owns the self-heal policy (re-establish + backoff + flap
    // cap); the cubit only maps events to state. On reconnect it reloads the
    // wallet data the new session exposes.
    _notificationSub = _spNotificationsWatcher
        .watch(onReconnect: () => unawaited(_refreshWalletData()))
        .listen(_onNotification);
  }

  void _onNotification(SpNotification n) {
    if (isClosed) return;
    switch (n) {
      case SpScanStarting():
        // Already showing for a scan this screen launched itself, or for one
        // that is reconnecting: that lasts until the server answers.
        if (!state.isScanning) _showScanStarting();
      case SpScanStarted(:final from, :final to, :final startedAt):
        _onScanStarted(from, to, startedAt ?? DateTime.now());
      case SpScanReceiveProgress(:final current, :final end):
        _onScanReceiveProgress(current, end);
      case SpScanSpendProgress(:final current, :final end, :final from):
        _onScanSpendProgress(current, end, from);
      case SpScanCompleted():
        _onScanCompleted();
      case SpScanStopped():
        _onScanStopped();
      case SpScanFailed(:final failure):
        _onScanFailed(failure);
      case SpNewOutput():
      case SpOutputSpent():
      case SpElectrumTx():
      case SpBroadcasted():
        // Defer per-coin refreshes during a scan to avoid churn; the
        // ScanCompleted case refreshes once when the scan ends.
        if (!state.isScanning) unawaited(_refreshWalletData());
      case SpBroadcastFailed(:final message):
        log.warning('SpCubit.broadcast: broadcast failed: $message');
      case SpPaymentHistoryUpdated():
      case SpReorg():
        unawaited(_refreshWalletData());
      case SpElectrumDisconnected():
      case SpElectrumConnected():
        break;
      case SpHeaderCheckpointMismatch():
        _onHeaderCheckpointMismatch();
      case SpHeaderProgressStarted(:final phase, :final start, :final end):
        _headerRetryWatcher.pause();
        _onHeaderProgress(phase, from: start, current: start, to: end);
      case SpHeaderProgress(:final phase, :final current, :final end):
        _resetHeaderRetry();
        _onHeaderProgress(
          phase,
          from: state.headerValidationFrom ?? current,
          current: current,
          to: end,
        );
      case SpHeaderProgressCompleted(:final phase):
        _onHeaderValidationCompleted(phase);
      case SpHeaderProgressFailed(:final phase):
        _onHeaderValidationFailed(phase);
    }
  }

  /// A scan is on its way but bwk has not reported it yet. Nothing is known
  /// about it, so it shows as starting, whoever launched it.
  void _showScanStarting() => emit(
    state.copyWith(
      isScanning: true,
      scanPhase: null,
      scanStartTime: null,
      scanFrom: null,
      scanCurrent: null,
      scanTo: null,
      scanEtaSecs: null,
      scanLastDurationSecs: null,
      error: null,
    ),
  );

  /// [to] is the Blindbit tip the scan runs up to.
  void _onScanStarted(int from, int to, DateTime startedAt) {
    // Once BWK starts the scan, the repository's pending start and the native
    // checkpoint own resumption. An explicit retry height is only for a launch
    // that failed before BWK started.
    _scanStartToRetry = null;
    _etaEstimator.reset();
    final chainTip = state.chainTip;
    // A scan that got the server back resumes where it failed: still the same
    // scan, so the bar and the elapsed time carry on instead of starting over.
    final resumed =
        state.isReconnecting &&
        state.scanPhase == SpScanPhase.receive &&
        (state.scanFrom ?? from + 1) <= from;
    emit(
      state.copyWith(
        isScanning: true,
        isReconnecting: false,
        isStoppingScan: false,
        isScanPaused: false,
        error: null,
        scanPhase: SpScanPhase.receive,
        scanStartTime: resumed ? state.scanStartTime : startedAt,
        scanEtaSecs: null,
        scanLastDurationSecs: null,
        scanFrom: resumed ? state.scanFrom : from,
        scanTo: to,
        scanCurrent: from,
        blindbitLag: chainTip == null
            ? null
            : SpBlindbitLag(blindbitTip: to, chainTip: chainTip),
      ),
    );
  }

  void _onScanReceiveProgress(int current, int end) {
    _etaEstimator.update(current, end, DateTime.now());
    emit(
      state.copyWith(
        scanPhase: SpScanPhase.receive,
        scanCurrent: current,
        scanTo: end,
        scanEtaSecs: _etaEstimator.estimateSecs(),
      ),
    );
  }

  void _onScanSpendProgress(int current, int end, int? from) {
    // First spend update: switch to step 2 and rebase the bar to the spend
    // range so it runs 0 -> 100% again. [from] is where that range began, so
    // a screen that joins mid-phase draws the same bar.
    final entering = state.scanPhase != SpScanPhase.spend;
    // The receive-phase EMA/samples describe a higher height range, so seed the
    // spend ETA from scratch instead of the wrong rate.
    if (entering) _etaEstimator.reset();
    _etaEstimator.update(current, end, DateTime.now());
    emit(
      state.copyWith(
        scanPhase: SpScanPhase.spend,
        scanFrom: entering ? from ?? current : state.scanFrom,
        scanCurrent: current,
        scanTo: end,
        scanEtaSecs: _etaEstimator.estimateSecs(),
      ),
    );
  }

  void _onScanCompleted() {
    // The one-shot scan runs on a background thread, so ScanCompleted is the
    // real done signal (scanOnce returned long before). Refresh here; the lock
    // is free between the scanner's per-block work, so the read does not block.
    final start = state.scanStartTime;
    emit(
      state.copyWith(
        isScanning: false,
        isReconnecting: false,
        isStoppingScan: false,
        hasPendingScan: false,
        isScanPaused: false,
        scanLastDurationSecs: start == null
            ? null
            : DateTime.now().difference(start).inSeconds,
      ),
    );
    unawaited(_refreshWalletData());
  }

  void _onScanStopped() {
    // A scan only stops on request, and the request pauses it first. Reload so
    // lastScannedHeight reflects where it stopped; Resume continues from there.
    emit(
      state.copyWith(
        isScanning: false,
        isReconnecting: false,
        isStoppingScan: false,
        hasPendingScan: true,
        isScanPaused: true,
      ),
    );
    unawaited(_refreshWalletData());
  }

  void _onScanFailed(SilentFailure failure) {
    log.warning('SpCubit.scan: scan failed: ${failure.logMessage}');
    // SpTipWatcher retries a scan that lost the server until it gets through,
    // when automatic scanning is on. Show the scan as reconnecting meanwhile,
    // not an error that the retry would replace seconds later.
    final willRetry =
        failure is SilentBackendUnreachable &&
        state.isAutoScanEnabled &&
        !state.isStoppingScan;
    emit(
      willRetry
          ? state.copyWith(
              isScanning: true,
              isReconnecting: true,
              scanEtaSecs: null,
              error: null,
            )
          : state.copyWith(
              isScanning: false,
              isReconnecting: false,
              isStoppingScan: false,
              error: failure,
            ),
    );
    // A partial scan may still have updated the stores; refresh so the UI
    // reflects whatever landed before the failure (matches Completed/Stopped).
    unawaited(_refreshWalletData());
  }

  bool get _isInvalidChain =>
      state.headerValidationStatus == SpHeaderValidationStatus.invalidChain;

  void _onHeaderProgress(
    SpHeaderValidationPhase phase, {
    required int from,
    required int current,
    required int to,
  }) {
    // bwk keeps syncing against the same server, which refuses the chain again:
    // the user must still see why, not a fresh sync.
    if (_isInvalidChain) return;
    emit(
      state.copyWith(
        headerValidationStatus: SpHeaderValidationStatus.validating,
        headerValidationPhase: phase,
        headerValidationFrom: from,
        headerValidationTo: to,
        headerValidationCurrent: current,
        // Extending the chain down to older coins reports a range below the
        // tip (same phase as the first sync), so the tip only ever moves up.
        chainTip: max(to, state.chainTip ?? to),
      ),
    );
  }

  void _onHeaderValidationCompleted(SpHeaderValidationPhase phase) {
    _resetHeaderRetry();
    emit(
      state.copyWith(
        headerValidationStatus: SpHeaderValidationStatus.valid,
        headerValidationPhase: phase,
        headerValidationCurrent: state.headerValidationTo,
      ),
    );
  }

  /// A replay failure is always a bad stored chain, so it surfaces at once. An
  /// initial-sync failure is usually just a dropped connection, so it shows as
  /// reconnecting while the listener restart is retried.
  void _onHeaderValidationFailed(SpHeaderValidationPhase phase) {
    if (_isInvalidChain) return;
    if (phase == SpHeaderValidationPhase.replay) {
      _resetHeaderRetry();
      emit(
        state.copyWith(
          headerValidationStatus: SpHeaderValidationStatus.failed,
          headerValidationPhase: phase,
        ),
      );
      return;
    }
    emit(
      state.copyWith(
        headerValidationStatus: SpHeaderValidationStatus.reconnecting,
        headerValidationPhase: phase,
      ),
    );
    _scheduleHeaderRetry(phase);
  }

  /// No retry: the same server serves the same chain. bwk repeats the
  /// notification while the store stays invalid, so a repeat changes nothing.
  void _onHeaderCheckpointMismatch() {
    if (_isInvalidChain) return;
    _resetHeaderRetry();
    emit(
      state.copyWith(
        headerValidationStatus: SpHeaderValidationStatus.invalidChain,
      ),
    );
  }

  void _scheduleHeaderRetry(SpHeaderValidationPhase phase) {
    _headerRetryWatcher.start(
      onGaveUp: () {
        if (isClosed) return;
        emit(
          state.copyWith(
            headerValidationStatus: SpHeaderValidationStatus.failed,
            headerValidationPhase: phase,
          ),
        );
      },
    );
  }

  void _resetHeaderRetry() => _headerRetryWatcher.reset();

  /// Turn automatic scanning on or off. With it off nothing resumes a scan on
  /// its own and the nudge stays away, since the user asked to drive it.
  Future<void> setAutoScanEnabled({required bool isEnabled}) async {
    final result = await _setSpAutoScanUsecase.execute(isEnabled: isEnabled);
    if (isClosed) return;
    switch (result) {
      case Ok():
        // Turned off while reconnecting: nothing will retry the scan any more,
        // so it shows as interrupted, for the user to resume.
        final dropRetry = !isEnabled && state.isReconnecting;
        emit(
          state.copyWith(
            isAutoScanEnabled: isEnabled,
            isScanning: state.isScanning && !dropRetry,
            isReconnecting: state.isReconnecting && !dropRetry,
          ),
        );
      case Err(:final failure):
        emit(state.copyWith(error: failure));
    }
  }

  Future<void> _refreshWalletData() async {
    final result = await _loadSpWalletDataUsecase.execute();
    if (isClosed) return;
    switch (result) {
      case Ok(:final value):
        emit(
          state.copyWith(
            balance: value.wallet.balance,
            history: value.history,
            coins: value.coins,
            lastScannedHeight: value.wallet.lastScannedHeight,
            hasPendingScan: value.wallet.hasPendingScan,
            isScanPaused: value.wallet.isPendingScanPaused,
            chainTip: value.chainTip,
          ),
        );
      // The wallet feature learns about this balance change independently, by
      // watching the SP repository's update stream (SilentBalanceChanged). SP
      // does not push to the wallet bloc.
      case Err(:final failure):
        log.warning('SpCubit._refreshWalletData: ${failure.logMessage}');
    }
  }

  /// Eagerly reload balance/coins/history without touching the notification
  /// subscription. The send flow calls this after a broadcast for immediate
  /// spend feedback.
  Future<void> refresh() => _refreshWalletData();

  Future<void> scan({int? startHeight}) async {
    // Re-entrancy guard: two UI entry points plus a double-tap could invoke the
    // one-shot scan concurrently. Mirrors the send flow's isBroadcasting guard.
    if (_scanInFlight || state.isScanning) return;
    _scanInFlight = true;
    _scanStartToRetry = startHeight;
    try {
      if (isClosed) return;
      _showScanStarting();
      // scanOnce returns immediately (the one-shot scan runs on a background
      // thread); progress + the post-scan refresh are driven by notifications.
      final result = await _scanSpWalletUsecase.execute(
        startHeight: startHeight,
      );
      if (isClosed) return;
      if (result case Err(:final failure)) {
        log.warning('SpCubit.scan: ${failure.logMessage}');
        if (failure is SilentScanBusy) {
          emit(state.copyWith(error: failure));
        } else {
          emit(
            state.copyWith(
              isScanning: false,
              isStoppingScan: false,
              error: failure,
            ),
          );
        }
      }
    } finally {
      // Only this call (which passed the guard) started the scan, so only this
      // call clears the flag.
      _scanInFlight = false;
      // Stop was tapped while the launch was in flight.
      if (!isClosed && state.isScanning && state.isStoppingScan) {
        await _requestStop();
      }
    }
  }

  Future<void> retryScan() => scan(startHeight: _scanStartToRetry);

  Future<void> stopScan() async {
    if (isClosed || !state.canStopScan) return;
    emit(state.copyWith(isStoppingScan: true));
    // A launch still in flight is stopped once it returns; see scan().
    if (!_scanInFlight) await _requestStop();
  }

  Future<void> _requestStop() async {
    // Returns after flipping the cancel flag; the scan tears down
    // asynchronously and emits ScanStopped/ScanCompleted, at which point
    // `_onNotification` clears the scanning and stopping flags.
    if (await _stopSpScanUsecase.execute() case Err(:final failure)) {
      log.warning('SpCubit.stopScan: ${failure.logMessage}');
      if (isClosed) return;
      emit(state.copyWith(isStoppingScan: false, error: failure));
      return;
    }
    // While reconnecting nothing runs that could report the stop: the
    // repository paused the scan, so show it stopped. A retry that started
    // meanwhile reports its own stop.
    if (!isClosed && state.isReconnecting) _onScanStopped();
  }

  Future<bool> clearScanState() async {
    if (isClosed || state.isScanning) return false;
    final result = await _clearSpScanStateUsecase.execute();
    if (isClosed) return false;
    switch (result) {
      case Ok():
        emit(
          state.copyWith(
            error: null,
            lastScannedHeight: null,
            hasPendingScan: false,
            isScanPaused: false,
            scanPhase: null,
            scanStartTime: null,
            scanEtaSecs: null,
            scanLastDurationSecs: null,
            scanFrom: null,
            scanTo: null,
            scanCurrent: null,
          ),
        );
        return true;
      case Err(:final failure):
        log.warning('SpCubit.clearScanState: ${failure.logMessage}');
        emit(state.copyWith(error: failure));
        return false;
    }
  }

  Future<bool> revokeWallet() async {
    if (isClosed) return false;
    emit(state.copyWith(isRevoking: true, error: null));
    if (await _revokeSpWalletUsecase.execute() case Err(:final failure)) {
      log.warning('SpCubit.revokeWallet: ${failure.logMessage}');
      if (isClosed) return false;
      emit(state.copyWith(isRevoking: false, error: failure));
      return false;
    }
    if (isClosed) return true;
    emit(state.copyWith(isRevoking: false));
    return true;
  }

  void clearError() {
    if (isClosed) return;
    emit(state.copyWith(error: null));
  }

  void dismissScanCaughtUp() {
    if (isClosed) return;
    emit(
      state.copyWith(
        scanPhase: null,
        scanStartTime: null,
        scanEtaSecs: null,
        scanLastDurationSecs: null,
        scanFrom: null,
        scanTo: null,
        scanCurrent: null,
      ),
    );
  }

  @override
  Future<void> close() async {
    _resetHeaderRetry();
    await _notificationSub?.cancel();
    await _updateSub?.cancel();
    await _spNotificationsWatcher.dispose();
    return super.close();
  }
}
