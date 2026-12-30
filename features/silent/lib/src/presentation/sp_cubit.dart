import 'dart:async';
import 'dart:math';

import 'package:bull_logger/bull_logger.dart';
import 'package:primitives/primitives.dart';
import 'package:silent/src/domain/usecases/clear_sp_scan_state_usecase.dart';
import 'package:silent/src/domain/usecases/generate_taproot_address_usecase.dart';
import 'package:silent/src/domain/usecases/load_sp_wallet_data_usecase.dart';
import 'package:silent/src/domain/usecases/restamp_sp_payment_times_usecase.dart';
import 'package:silent/src/domain/usecases/revoke_sp_wallet_usecase.dart';
import 'package:silent/src/domain/usecases/watch_sp_scan_status_usecase.dart';
import 'package:silent/src/domain/usecases/watch_sp_updates_usecase.dart';
import 'package:silent/src/domain/entities/sp_scan_status.dart';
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
  final ClearSpScanStateUsecase _clearSpScanStateUsecase;
  final RevokeSpWalletUsecase _revokeSpWalletUsecase;
  final GenerateTaprootAddressUsecase _generateTaprootAddressUsecase;
  final SetSpAutoScanUsecase _setSpAutoScanUsecase;
  final GetSpAutoScanUsecase _getSpAutoScanUsecase;
  final WatchSpUpdatesUsecase _watchSpUpdatesUsecase;
  final WatchSpScanStatusUsecase _watchSpScanStatusUsecase;

  StreamSubscription<SpNotification>? _notificationSub;
  StreamSubscription<SilentUpdate>? _updateSub;
  StreamSubscription<SpScanStatus>? _scanStatusSub;
  StreamSubscription<bool>? _autoScanSub;
  final SpSyncEstimator _etaEstimator = SpSyncEstimator();

  // Turning scanning on or off takes a few awaits; a second tap in between
  // must not run it twice.
  bool _switchInFlight = false;
  // The first status is what the scanner was already doing when this screen
  // opened, not something that just happened.
  bool _hasScanStatus = false;

  /// How long a pass must have taken for the screens to say so. Shorter than
  /// this it was the next block or a few of them, which the scanner picks up
  /// all day: "Scanned in 0s" under every status says nothing.
  static const int _minReportedScanSecs = 5;

  // The retry policy (attempts + backoff) lives in the watcher; the cubit only
  // reflects the outcome as a status.
  final SpHeaderRetryWatcher _headerRetryWatcher;

  SpCubit({
    required this._loadSpWalletDataUsecase,
    required this._getScanServerTip,
    required this._restampSpPaymentTimesUsecase,
    required this._spNotificationsWatcher,
    required this._clearSpScanStateUsecase,
    required this._revokeSpWalletUsecase,
    required this._generateTaprootAddressUsecase,
    required this._setSpAutoScanUsecase,
    required this._headerRetryWatcher,
    required this._getSpAutoScanUsecase,
    required this._watchSpUpdatesUsecase,
    required this._watchSpScanStatusUsecase,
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
            network: value.network,
            chainTip: value.chainTip,
            minBirthdayHeight: value.minBirthdayHeight,
            birthdayHeight: value.birthdayHeight,
            isAutoScanEnabled: _getSpAutoScanUsecase.execute(),
          ),
        );
        // What the scanner is doing is never taken from this read: the scan
        // status hands over its current value and then follows it live, so a
        // read that raced the end of a scan cannot leave it "running".
        // A genuinely revoked wallet returns Err (below) and does not
        // re-subscribe, so the self-heal onDone cannot loop.
        _subscribeToNotifications();
      case Err(:final failure):
        log.warning('SpCubit.load: ${failure.runtimeType}');
        emit(state.copyWith(isLoading: false, error: failure));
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
      log.warning('SpCubit.pullToRefresh: restamp: ${failure.runtimeType}');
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
        log.warning('SpCubit.generateTaprootAddress: ${failure.runtimeType}');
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
    _scanStatusSub ??= _watchSpScanStatusUsecase.execute().listen(
      _onScanStatus,
    );
    // Scanning is also turned off without the user, for a wallet that was
    // never scanned.
    _autoScanSub ??= _getSpAutoScanUsecase.watch().listen((isEnabled) {
      if (!isClosed) emit(state.copyWith(isAutoScanEnabled: isEnabled));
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
      // The scan status says what the scanner is doing. These only mark the
      // moments the wallet data may have changed: a pass ended, whichever way.
      case SpScanCompleted():
      case SpScanStopped():
      case SpScanFailed():
        unawaited(_refreshWalletData());
      case SpScanStarting():
      case SpScanStarted():
      case SpScanReceiveProgress():
      case SpScanSpendProgress():
      case SpScanWaiting():
        break;
      case SpNewOutput():
      case SpOutputSpent():
      case SpElectrumTx():
      case SpBroadcasted():
        // Defer per-coin refreshes during a pass to avoid churn; the wallet
        // is refreshed once when the pass ends.
        if (state.scan.activity != SpScanActivity.scanning) {
          unawaited(_refreshWalletData());
        }
      case SpBroadcastFailed():
        log.warning('SpCubit.broadcast: broadcast failed');
      case SpPaymentHistoryUpdated():
      case SpReorg():
        unawaited(_refreshWalletData());
      case SpValidationFailed(:final kind):
        // The payment and the coin now read as failed; reload so they show it.
        log.warning('SpCubit: a server report was refused: ${kind.name}');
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

  void _onScanStatus(SpScanStatus status) {
    if (isClosed) return;
    final previous = state.scan;
    final now = DateTime.now();
    final isPass = status.activity == SpScanActivity.scanning;
    final isHandedOver = !_hasScanStatus;
    _hasScanStatus = true;
    // The estimate describes one phase of one pass: a new range starts over.
    if (!isPass ||
        previous.phase != status.phase ||
        previous.from != status.from) {
      _etaEstimator.reset();
    }
    final current = status.current;
    final target = status.to;
    if (isPass && current != null && target != null) {
      _etaEstimator.update(current, target, now);
    }
    final started = previous.startedAt;
    final took = started == null ? null : now.difference(started).inSeconds;
    final passCompleted =
        previous.activity == SpScanActivity.scanning &&
        status.activity == SpScanActivity.watching;
    final chainTip = state.chainTip;
    // The scanner names the Blindbit tip when a pass starts and when it has
    // caught up. Both are judged against the header tip of that moment:
    // comparing an old Blindbit tip with a header tip that kept moving would
    // warn every time a block lands.
    final reportsServerTip =
        target != null &&
        (status.activity == SpScanActivity.watching ||
            (isPass && previous.activity != SpScanActivity.scanning));
    emit(
      state.copyWith(
        scan: status,
        scanEtaSecs: isPass ? _etaEstimator.estimateSecs() : null,
        scanLastDurationSecs: passCompleted
            ? (took != null && took >= _minReportedScanSecs ? took : null)
            : (isPass ? null : state.scanLastDurationSecs),
        blindbitLag: reportsServerTip && chainTip != null
            ? SpBlindbitLag(blindbitTip: target, chainTip: chainTip)
            : state.blindbitLag,
        // A scanner that starts leaves an earlier failed start behind. Any
        // other error on screen stays until it is dismissed, and so does one
        // that was there when this screen opened onto a running scan.
        error:
            !isHandedOver &&
                (status.activity == SpScanActivity.starting ||
                    (isPass && previous.activity != SpScanActivity.scanning))
            ? null
            : state.error,
      ),
    );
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

  /// Turn scanning on or off: what the Scan screen's button and the settings
  /// switch both do. On, the scanner starts now and runs whenever the app is
  /// in front; off, it stops and nothing scans.
  ///
  /// [startHeight] is where a wallet that was never scanned begins.
  Future<void> setAutoScanEnabled({
    required bool isEnabled,
    int? startHeight,
  }) async {
    if (isClosed || _switchInFlight) return;
    _switchInFlight = true;
    try {
      emit(state.copyWith(error: null));
      final result = await _setSpAutoScanUsecase.execute(
        isEnabled: isEnabled,
        startHeight: startHeight,
      );
      if (isClosed) return;
      if (result case Err(:final failure)) {
        log.warning('SpCubit.setAutoScanEnabled: ${failure.runtimeType}');
      }
      emit(
        state.copyWith(
          isAutoScanEnabled: _getSpAutoScanUsecase.execute(),
          error: result.fold<SilentFailure?>((_) => null, (failure) => failure),
        ),
      );
    } finally {
      _switchInFlight = false;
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
            chainTip: value.chainTip,
          ),
        );
      // The wallet feature learns about this balance change independently, by
      // watching the SP repository's update stream (SilentBalanceChanged). SP
      // does not push to the wallet bloc.
      case Err(:final failure):
        log.warning('SpCubit._refreshWalletData: ${failure.runtimeType}');
    }
  }

  /// Eagerly reload balance/coins/history without touching the notification
  /// subscription. The send flow calls this after a broadcast for immediate
  /// spend feedback.
  Future<void> refresh() => _refreshWalletData();

  /// Forget how far the wallet was scanned. The next scan starts from a
  /// height the user picks, so scanning is off until they have picked it.
  Future<bool> clearScanState() async {
    if (isClosed || state.isScanning) return false;
    final result = await _clearSpScanStateUsecase.execute();
    if (isClosed) return false;
    switch (result) {
      case Ok():
        final off = await _setSpAutoScanUsecase.execute(isEnabled: false);
        if (isClosed) return true;
        if (off case Err(:final failure)) {
          log.warning('SpCubit.clearScanState: ${failure.runtimeType}');
        }
        emit(
          state.copyWith(
            error: null,
            lastScannedHeight: null,
            isAutoScanEnabled: _getSpAutoScanUsecase.execute(),
            scanEtaSecs: null,
            scanLastDurationSecs: null,
          ),
        );
        return true;
      case Err(:final failure):
        log.warning('SpCubit.clearScanState: ${failure.runtimeType}');
        emit(state.copyWith(error: failure));
        return false;
    }
  }

  Future<bool> revokeWallet() async {
    if (isClosed) return false;
    emit(state.copyWith(isRevoking: true, error: null));
    if (await _revokeSpWalletUsecase.execute() case Err(:final failure)) {
      log.warning('SpCubit.revokeWallet: ${failure.runtimeType}');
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
    emit(state.copyWith(scanLastDurationSecs: null));
  }

  @override
  Future<void> close() async {
    _resetHeaderRetry();
    await _notificationSub?.cancel();
    await _updateSub?.cancel();
    await _scanStatusSub?.cancel();
    await _autoScanSub?.cancel();
    await _spNotificationsWatcher.dispose();
    return super.close();
  }
}
