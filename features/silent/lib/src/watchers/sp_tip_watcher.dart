import 'dart:async';
import 'dart:math';

import 'package:primitives/primitives.dart';
import 'package:silent/src/domain/silent_failure.dart';
import 'package:silent/src/domain/entities/sp_notif_log.dart';
import 'package:silent/src/domain/entities/sp_notification.dart';
import 'package:silent/src/domain/entities/sp_update.dart';
import 'package:silent/src/domain/usecases/sync_sp_wallet_usecase.dart';
import 'package:silent/src/domain/usecases/watch_sp_notification_log_usecase.dart';
import 'package:silent/src/domain/usecases/watch_sp_updates_usecase.dart';
import 'package:bull_logger/bull_logger.dart';

/// Keeps the scanner running while scanning is on and the app is in front: it
/// re-runs the SP sync when a session opens, when the chain tip lands, when the
/// app returns to the foreground, and after the scanner failed or was stopped.
///
/// A waiting scanner polls the server every two seconds, so it is stopped when
/// the app leaves the foreground. bwk ends its scanner on the first failure, so
/// it is started again here with a growing delay.
class SpTipWatcher {
  /// Doubles from 2 s, up to 8 s for a lost server and 64 s otherwise.
  static const int _maxDelayDoublingsUnreachable = 2;
  static const int _maxDelayDoublings = 5;

  /// Retries of a sync that fails before it starts any scanner. Past that, the
  /// next session, tip or return to the app tries again.
  static const int _maxSyncRetries = 5;

  final WatchSpUpdatesUsecase _watchSpUpdatesUsecase;
  final SyncSpWalletUsecase _syncSpWalletUsecase;
  final WatchSpNotificationLogUsecase _watchSpNotificationLogUsecase;
  final Stream<bool> _foregroundChanges;
  final bool Function() _isForeground;

  StreamSubscription<SilentUpdate>? _subscription;
  StreamSubscription<SpNotifLogLine>? _notificationSubscription;
  StreamSubscription<bool>? _foregroundSubscription;
  Timer? _retry;
  int _attempts = 0;
  int _syncFailures = 0;
  bool _foreground = false;
  int? _lastHandledTip;

  SpTipWatcher({
    required this._watchSpUpdatesUsecase,
    required this._syncSpWalletUsecase,
    required this._watchSpNotificationLogUsecase,
    required this._foregroundChanges,
    required this._isForeground,
  });

  void start() {
    // Read on every start: a stopped watcher does not hear the app come back.
    if (_foregroundSubscription == null) _foreground = _isForeground();
    _subscription ??= _watchSpUpdatesUsecase.execute().listen(_onUpdate);
    _notificationSubscription ??= _watchSpNotificationLogUsecase
        .execute()
        .updates
        .listen((line) {
          switch (line.notification) {
            case SpScanFailed(:final failure):
              _scheduleRetry(
                isUnreachable: failure is SilentBackendUnreachable,
              );
            case SpScanCompleted() || SpScanWaiting():
              _resetRetry();
            // The app may have stopped it on leaving and already be back. When
            // the user turned scanning off, the sync does nothing.
            case SpScanStopped():
              _resetRetry();
              if (_foreground) unawaited(_sync());
            default:
              break;
          }
        });
    _foregroundSubscription ??= _foregroundChanges.listen(_onForeground);
  }

  Future<void> dispose() async {
    _resetRetry();
    final cancels = [
      ?_notificationSubscription?.cancel(),
      ?_foregroundSubscription?.cancel(),
      ?_subscription?.cancel(),
    ];
    // Cleared first: a sync that returns meanwhile must find it stopped.
    _notificationSubscription = null;
    _foregroundSubscription = null;
    _subscription = null;
    _lastHandledTip = null;
    await Future.wait(cancels);
  }

  void _onUpdate(SilentUpdate update) {
    switch (update) {
      // A new session announces the same tip again: not a repeat.
      case SilentSetupChanged():
        _lastHandledTip = null;
        if (_foreground) unawaited(_sync());
      case SilentChainTipChanged(:final tip):
        // Header progress reports the same tip repeatedly.
        if (!_foreground || tip == _lastHandledTip) return;
        _lastHandledTip = tip;
        unawaited(_sync());
      case SilentBalanceChanged():
        break;
    }
  }

  void _onForeground(bool foreground) {
    if (foreground == _foreground) return;
    _foreground = foreground;
    _resetRetry();
    if (!foreground) {
      unawaited(_syncSpWalletUsecase.stopFollowing());
      return;
    }
    unawaited(_sync());
  }

  void _scheduleRetry({bool isUnreachable = false}) {
    if (!_foreground || _retry != null) return;
    final doublings = isUnreachable
        ? _maxDelayDoublingsUnreachable
        : _maxDelayDoublings;
    final delay = Duration(seconds: 2 << min(_attempts, doublings));
    _retry = Timer(delay, () {
      _retry = null;
      _attempts++;
      unawaited(_sync());
    });
  }

  void _resetRetry() {
    _retry?.cancel();
    _retry = null;
    _attempts = 0;
    _syncFailures = 0;
  }

  Future<void> _sync() async {
    final result = await _syncSpWalletUsecase.execute();
    if (_subscription == null) return;
    switch (result) {
      case Ok():
        _syncFailures = 0;
      case Err(:final failure):
        log.warning('SpTipWatcher: sync failed: ${failure.runtimeType}');
        if (++_syncFailures > _maxSyncRetries) return;
        _scheduleRetry(isUnreachable: failure is SilentBackendUnreachable);
    }
  }
}
