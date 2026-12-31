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
/// The scanner the sync starts keeps watching for new blocks by itself. It
/// asks the server every two seconds while it waits, so it is stopped when the
/// app leaves the foreground and started again by the sync on return.
///
/// The sync does nothing when the scanner already runs, so running it again
/// costs little, and each of these moments is one where it may not.
///
/// bwk's scanner ends on its first failure, so this starts it again, with a
/// growing delay, for as long as the app stays in front. A scan that lost the
/// server is retried every few seconds, since it picks up as soon as the
/// network returns; any other failure backs off to about a minute, since it
/// may well fail the same way again.
class SpTipWatcher {
  /// The delay doubles from 2 s. A lost server stops at 8 s: a retry costs the
  /// server one small request. Any other failure stops at 64 s.
  static const int _maxDelayDoublingsUnreachable = 2;
  static const int _maxDelayDoublings = 5;

  /// A sync that fails before it starts any scanner (the wallet cannot be
  /// read, the old scanner is still ending) is tried again this many times in
  /// a row. Past that it is something waiting will not fix: the next session,
  /// tip or return to the app tries again.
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
            // The scanner got through: nothing to retry.
            case SpScanCompleted() || SpScanWaiting():
              _resetRetry();
            // The scanner was stopped. When the user turned scanning off the
            // sync does nothing. When the app had stopped it on leaving the
            // foreground and is already back, nothing else starts it again.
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
    // Cleared before the cancels are awaited: a sync that returns meanwhile
    // must already find the watcher stopped.
    _notificationSubscription = null;
    _foregroundSubscription = null;
    _subscription = null;
    _lastHandledTip = null;
    await Future.wait(cancels);
  }

  void _onUpdate(SilentUpdate update) {
    switch (update) {
      // A new session has no scanner yet, and announces the tip the last one
      // already announced: forget that one, so it is not taken for a repeat.
      case SilentSetupChanged():
        _lastHandledTip = null;
        if (_foreground) unawaited(_sync());
      case SilentChainTipChanged(:final tip):
        // One sync per height: header progress reports the same tip
        // repeatedly while it works through a batch.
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
    // Disposed while the sync was in flight: nothing more is scheduled.
    if (_subscription == null) return;
    switch (result) {
      case Ok():
        _syncFailures = 0;
      case Err(:final failure):
        log.warning('SpTipWatcher: sync failed: ${failure.runtimeType}');
        // The scanner was not started, so no failure of its own will ask for
        // the next attempt.
        if (++_syncFailures > _maxSyncRetries) return;
        _scheduleRetry(isUnreachable: failure is SilentBackendUnreachable);
    }
  }
}
