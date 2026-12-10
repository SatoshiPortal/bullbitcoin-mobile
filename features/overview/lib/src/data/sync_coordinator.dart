import 'package:sync/sync.dart'
    show WalletKey, SyncFailure, SyncReason, SyncBusyFailure;

import 'dart:async';

import 'dart:collection';

import 'package:primitives/primitives.dart' as network;

import 'package:bull_logger/bull_logger.dart';
import 'package:primitives/primitives.dart' show Err, Failure, Ok, Result;
import 'package:flutter/widgets.dart'
    show AppLifecycleListener, AppLifecycleState, WidgetsBinding;

import '../domain/sync_kind.dart';
import '../domain/sync_outcome.dart';
import '../domain/sync_trigger.dart';
import '../domain/wallet_discovery_failure.dart';
import 'overview_sync_exception.dart';

/// Wallets a pass should sync, and the failure that must fail that pass even
/// though these wallets were synced.
///
/// A selection read only in part — an unreadable row, a storage error on one
/// network — still syncs every wallet it could read, then fails the pass.
/// Reporting that pass as successful would stamp the throttle window and hide
/// the wallets it could not see until a user-triggered pass.
final class WalletRead<W extends Object, F extends Failure> {
  final List<W> wallets;
  final F? incomplete;

  const WalletRead(this.wallets, {this.incomplete});
}

/// Foreground sync orchestrator.
///
/// Schedules per-kind sync work (bitcoin and liquid) so that:
///  - the same kind is **never** run concurrently — duplicate requests are
///    dropped while one is queued or running;
///  - the wallets of a pass run through a bounded pool: at most
///    `maxConcurrentWallets` wallets (default [defaultMaxConcurrentWallets])
///    run at once, because each native
///    wallet store has its own writer lock, so several can make progress
///    without contending on a shared database writer. A routine Bitcoin pass
///    and the routine Liquid pass queued directly behind it share that pool
///    and run together. Swaps and Silent Payments stay ordered after every
///    wallet pass before them (FIFO, matching the [SyncKind] enum
///    declaration), and a wallet-scoped pass still runs alone;
///  - the pool is foreground-only: background tasks run in their own isolate,
///    one job at a time, and are not counted against it;
///  - sync requests issued while the app is not foreground-`resumed` (i.e.
///    `inactive`/`hidden`/`paused`/`detached`) are dropped — there is no point
///    burning bandwidth/CPU for a UI no-one is interacting with;
///  - returning to `resumed` triggers a fresh catch-up sync, replaying any
///    sync that was gated off while away (tracked via a single "was away since
///    last resumed" flag, independent of the exact intermediate state path);
///  - per-kind successes are throttled: a kind that completed within
///    [_minSyncInterval] is skipped on the next enqueue for an
///    [SyncTrigger.automatic] request; [SyncTrigger.user] requests
///    (pull-to-refresh and other explicit gestures) bypass the throttle.
///
/// Background tasks (`lib/background_bootstrap.dart`) intentionally
/// do **not** use this coordinator — they run in a separate Dart isolate with
/// a task-specific graph, so the lifecycle gate would actively block them.
/// They call the writer-backed Electrum path through BackgroundWalletSyncPort.
class SyncCoordinator<W extends Object, F extends Failure> {
  SyncCoordinator({
    required this._getWallets,
    required this._walletKey,
    required this._classifyFailure,
    required this._syncWallet,
    this._syncSwaps,
    this._syncSwapsOutcome,
    this._syncSp,
    this._syncSpOutcome,
    this._refreshRevisions,
    this._readNetwork,
    this._readWallet,
    this._maxConcurrentWallets = defaultMaxConcurrentWallets,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now {
    if (_maxConcurrentWallets < 1) {
      throw ArgumentError.value(
        _maxConcurrentWallets,
        'maxConcurrentWallets',
        'must be at least 1',
      );
    }
    _walletSlots = _WalletSlots(_maxConcurrentWallets);
    final lifecycleState = WidgetsBinding.instance.lifecycleState;
    // Gate syncs to the foreground-resumed state only. Default to allowed for
    // the brief startup window before the first lifecycle event arrives
    // (lifecycleState is null then) so the cold-start sync isn't gated off.
    _isAppResumed =
        lifecycleState == null || lifecycleState == AppLifecycleState.resumed;
    _lifecycleListener = AppLifecycleListener(
      onStateChange: _onLifecycleChange,
    );
  }

  /// Number of wallets a foreground pass syncs at once by default.
  ///
  /// Each native wallet store holds its own writer lock, so concurrent wallets
  /// do not share a database writer. Raise it through the constructor (or
  /// [OverviewSynchronization.open]) when the native stores can sustain more.
  /// Background tasks run in their own isolate, one job at a time, and are not
  /// counted against this limit.
  static const int defaultMaxConcurrentWallets = 4;

  /// Minimum time between successful syncs of the same kind. A second
  /// `sync()` call within this window is a no-op for that kind unless the
  /// caller passes [SyncTrigger.user].
  static const Duration _minSyncInterval = Duration(seconds: 2);

  /// Minimum time between automatic Bitcoin discovery attempts in one
  /// environment. Routine passes query revealed scripts only, so funds sent
  /// to an address this device never revealed stay invisible until a
  /// discovery pass. A pull always discovers; the first eligible automatic
  /// pass of the process discovers too, then at most one per window. Every
  /// discovery attempt opens the window when it is queued, failed ones and
  /// pulls included; a throttled or gated call opens nothing. This is not a
  /// timer: nothing runs without a sync call.
  static const Duration _automaticDiscoveryInterval = Duration(minutes: 10);

  final DateTime Function() _now;
  final int _maxConcurrentWallets;
  late final _WalletSlots _walletSlots;
  final Map<network.NetworkEnv, DateTime> _automaticDiscoveryAttemptAt = {};

  final Set<(network.NetworkEnv, SyncKind)> _unsupportedLogged = {};
  final Future<network.NetworkEnv> Function()? _readNetwork;
  final Future<Result<W, F>> Function(String)? _readWallet;
  final Future<Result<WalletRead<W, F>, F>> Function({
    bool? onlyBitcoin,
    bool? onlyLiquid,
  })
  _getWallets;
  final WalletKey Function(W wallet) _walletKey;
  final ({bool empty, String code}) Function(F failure) _classifyFailure;
  final Future<void> Function(
    W wallet, {
    bool discover,
    bool allowInitialScan,
    SyncReason reason,
  })
  _syncWallet;
  final Future<void> Function()? _syncSwaps;
  // The SP side of a sync tick: resume the chain scan when the SP feature's
  // policy allows it. The foreground setup resolves the wallet usecase lazily
  // at tick time, after SP and swap have registered their public facades.
  final Future<void> Function()? _syncSp;
  final Future<Result<void, F>> Function()? _syncSpOutcome;
  final Future<void> Function()? _refreshRevisions;
  final Future<SyncOutcome> Function()? _syncSwapsOutcome;

  SyncOutcome? lastSwapSyncOutcome;

  late final AppLifecycleListener _lifecycleListener;
  bool _isAppResumed = true;

  /// Tracks whether the app left the foreground-resumed state — to any of
  /// `inactive`/`hidden`/`paused`/`detached` — since the last `resumed`. Used
  /// to replay a catch-up sync on return, so a sync requested while the gate
  /// was closed is never lost.
  bool _wasAway = false;

  final Queue<_SyncPass> _queue = Queue<_SyncPass>();
  final Map<SyncKind, _SyncPass> _enqueued = {};
  final Map<String, _SyncPass> _manualPasses = {};
  final Set<_SyncPass> _running = <_SyncPass>{};
  bool _draining = false;
  final _activity = StreamController<bool>.broadcast(sync: true);

  Future<void>? _activeDrain;
  final Map<SyncKind, String> _lastOutcome = {};
  final Map<SyncKind, DateTime> _lastSuccessAt = <SyncKind, DateTime>{};

  /// Covers the whole foreground queue, including discovery and queued kinds.
  bool get isSyncPassActive => _draining;
  Stream<bool> get syncPassActivity => _activity.stream;

  /// Schedule `kinds` (or the trigger's default kinds when `only` is null) and
  /// resolve once every requested kind that actually runs has settled. Resolution tracks
  /// this call's own kinds (via per-kind completers), so it is correct even
  /// when those kinds are drained by a pass another caller started. Execution
  /// order follows the [SyncKind] enum declaration (bitcoin → liquid → swaps → sp).
  ///
  /// Pass [SyncTrigger.user] to bypass the per-kind throttle; reserved for
  /// explicit user gestures (pull-to-refresh). Default callers (route-aware
  /// triggers, lifecycle resumption) use [SyncTrigger.automatic].
  ///
  /// Returns immediately if the app is not foreground-resumed or every
  /// requested kind was deduped/throttled. Throws [SyncCoordinatorException]
  /// when any requested kind failed during the drain pass that satisfied this
  /// call.
  Future<void> sync({
    Set<SyncKind>? only,
    SyncTrigger trigger = SyncTrigger.automatic,
  }) async {
    final requestedKinds = only ?? _defaultKinds(trigger);
    if (requestedKinds.isEmpty) return;
    final readNetwork = _readNetwork;
    final network.NetworkEnv environment;
    if (readNetwork == null) {
      environment = network.NetworkEnv.mainnet;
    } else {
      try {
        environment = await readNetwork();
      } on Exception catch (error) {
        throw SyncCoordinatorException({
          for (final kind in requestedKinds) kind: error,
        });
      }
    }
    final requested = SyncKind.values
        .where(requestedKinds.contains)
        .where((kind) => _supports(kind, environment))
        .toList(growable: false);
    final dropped = <String>[];
    final waits = <SyncKind, Future<Object?>>{};
    for (final kind in requested) {
      final discover =
          kind == SyncKind.bitcoin && _discoveryDue(trigger, environment);
      final (pass, reason) = _enqueue(
        kind,
        trigger: trigger,
        discover: discover,
      );
      if (discover && pass != null && pass.discover) {
        _automaticDiscoveryAttemptAt[environment] = _now();
      }
      if (pass != null) {
        final completer = Completer<Object?>();
        pass.waiters.add(completer);
        waits[kind] = completer.future;
      } else {
        dropped.add('${kind.name}:$reason');
      }
    }
    if (dropped.isNotEmpty) {
      log.info('[SyncCoordinator] sync dropped (${dropped.join(', ')})');
    }
    unawaited(_drain());
    final settled = await Future.wait(
      waits.entries.map((e) async => MapEntry(e.key, await e.value)),
    );
    final failures = <SyncKind, Object>{
      for (final entry in settled) entry.key: ?entry.value,
    };
    if (failures.isEmpty) return;
    throw SyncCoordinatorException(failures);
  }

  bool _discoveryDue(SyncTrigger trigger, network.NetworkEnv scope) {
    if (trigger == SyncTrigger.user) return true;
    final last = _automaticDiscoveryAttemptAt[scope];
    return last == null ||
        _now().difference(last) >= _automaticDiscoveryInterval;
  }

  /// Explicit recovery is wallet-scoped, bypasses throttling and shares the
  /// foreground FIFO. It cannot join an already-running routine pass.
  Future<Result<void, WalletDiscoveryFailure>> discoverWallet(
    String walletId,
  ) async {
    if (!_isAppResumed) return const Err(WalletDiscoveryUnavailableFailure());
    try {
      var pass = _manualPasses[walletId];
      if (pass == null) {
        final result = await _getWallets();
        if (result case Err()) {
          return const Err(WalletDiscoveryUnavailableFailure());
        }
        final wallets = switch (result) {
          Ok(:final value) => value.wallets,
          Err() => <W>[],
        };
        final wallet = wallets
            .where((wallet) => _walletKey(wallet).id == walletId)
            .firstOrNull;
        if (wallet == null || !_isAppResumed) {
          return const Err(WalletDiscoveryUnavailableFailure());
        }
        final kind = _walletKey(wallet).network is network.LiquidNetwork
            ? SyncKind.liquid
            : SyncKind.bitcoin;
        if (!_supports(kind, _walletKey(wallet).network.env)) {
          return const Err(WalletDiscoveryUnavailableFailure());
        }
        // Admission can yield; another caller may have queued the same wallet.
        pass = _manualPasses[walletId];
        if (pass == null) {
          pass = _SyncPass(
            kind,
            _walletKey(wallet).network is network.BitcoinNetwork,
            SyncTrigger.user,
            walletId: walletId,
            walletNetwork: _walletKey(wallet).network,
          );
          _manualPasses[walletId] = pass;
          _queue.add(pass);
        }
      }
      final waiter = Completer<Object?>();
      pass.waiters.add(waiter);
      unawaited(_drain());
      final failure = await waiter.future;
      return switch (failure) {
        null => const Ok(null),
        WalletDiscoveryFailure() => Err(failure),
        _ => const Err(WalletDiscoverySyncFailure()),
      };
    } on Exception {
      return const Err(WalletDiscoverySyncFailure());
    }
  }

  /// Screen polling has its own cadence, independent of the global throttle.
  /// Await covered work in the FIFO without upgrading or duplicating it.
  Future<void> pollWallet(
    String walletId, {
    required bool Function() isActive,
  }) async {
    if (!_isAppResumed || !isActive()) return;
    final wallet = await _readPollingWallet(walletId);
    if (!_isAppResumed || !isActive()) return;
    if (wallet != null) {
      final kind = _walletKey(wallet).network is network.LiquidNetwork
          ? SyncKind.liquid
          : SyncKind.bitcoin;
      if (!_supports(kind, _walletKey(wallet).network.env)) return;
      bool covers(_SyncPass pass) =>
          pass.walletId == walletId ||
          (pass.walletId == null && pass.kind == kind);
      final covered =
          _running.where(covers).firstOrNull ??
          _queue
              .where((pass) => covers(pass) && (pass.isActive?.call() ?? true))
              .firstOrNull;
      if (covered != null) {
        final waiter = Completer<Object?>();
        covered.waiters.add(waiter);
        await waiter.future;
        // A queued screen request may have expired while we were waiting.
        // Its skipped admission is not the new screen's immediate sync.
        if (covered.wallets == 0 &&
            covered.isActive?.call() == false &&
            _isAppResumed &&
            isActive()) {
          await pollWallet(walletId, isActive: isActive);
        }
        return;
      }
      final pass = _SyncPass(
        kind,
        false,
        SyncTrigger.automatic,
        walletId: walletId,
        walletNetwork: _walletKey(wallet).network,
        isActive: isActive,
      );
      final waiter = Completer<Object?>();
      pass.waiters.add(waiter);
      _queue.add(pass);
      unawaited(_drain());
      // The pass and native boundary own diagnostics, including quiet busy.
      await waiter.future;
    }
  }

  Future<W?> _readPollingWallet(String walletId) async {
    // Polling must not hydrate unrelated wallets just to select its target.
    final result = await _readWallet?.call(walletId);
    if (result case Ok(:final value)) {
      final readNetwork = _readNetwork;
      final network.NetworkEnv environment;
      if (readNetwork == null) {
        environment = network.NetworkEnv.mainnet;
      } else {
        try {
          environment = await readNetwork();
        } on Exception {
          return null;
        }
      }
      if (_walletKey(value).network.env == environment) return value;
    }
    return null;
  }

  /// The sp kind only resumes the SP chain scan, which a user gesture must not
  /// start: the SP side of a pull-to-refresh is the snapshot read the wallet
  /// does right after.
  static Set<SyncKind> _defaultKinds(SyncTrigger trigger) => switch (trigger) {
    SyncTrigger.user => const {SyncKind.bitcoin, SyncKind.liquid},
    SyncTrigger.automatic => const {
      SyncKind.bitcoin,
      SyncKind.liquid,
      SyncKind.sp,
    },
  };

  bool _supports(SyncKind kind, network.NetworkEnv environment) {
    final bitcoin = network.BitcoinNetwork.values.singleWhere(
      (n) => n.env == environment,
    );
    final liquid = switch (environment) {
      network.NetworkEnv.mainnet => network.LiquidNetwork.mainnet,
      network.NetworkEnv.testnet => network.LiquidNetwork.testnet,
      network.NetworkEnv.regtest => network.LiquidNetwork.regtest,
      network.NetworkEnv.signet => null,
    };
    final network.Network? chain = kind == SyncKind.liquid ? liquid : bitcoin;
    final capability = switch (kind) {
      SyncKind.bitcoin ||
      SyncKind.liquid => network.NetworkCapability.softwareWallet,
      SyncKind.sp => network.NetworkCapability.silentPayments,
      SyncKind.swaps => network.NetworkCapability.swaps,
    };
    final supported =
        chain != null &&
        network.NetworkCapabilities.supports(chain, capability);
    if (!supported && _unsupportedLogged.add((environment, kind))) {
      log.config(
        'Wallet sync disabled network=${environment.name} kind=${kind.name}',
      );
    }
    return supported;
  }

  /// An active routine pass cannot satisfy discovery. Keep its waiters separate
  /// from the discovery pass queued behind it; queued passes can be upgraded.
  (_SyncPass?, String?) _enqueue(
    SyncKind kind, {
    required SyncTrigger trigger,
    required bool discover,
  }) {
    if (!_isAppResumed) return (null, 'gated');
    final queued = _enqueued[kind];
    if (queued != null) {
      queued.discover |= discover;
      if (trigger == SyncTrigger.user) queued.trigger = trigger;
      return (queued, null);
    }
    final running = _running
        .where(
          (pass) =>
              pass.kind == kind &&
              pass.walletId == null &&
              (!discover || pass.discover),
        )
        .firstOrNull;
    if (running != null) {
      return (running, null);
    }
    if (trigger == SyncTrigger.automatic) {
      final last = _lastSuccessAt[kind];
      if (last != null && _now().difference(last) < _minSyncInterval) {
        return (null, 'throttled');
      }
    }
    final pass = _SyncPass(kind, discover, trigger);
    _enqueued[kind] = pass;
    _queue.add(pass);
    return (pass, null);
  }

  Future<void> _drain() {
    final inFlight = _activeDrain;
    if (inFlight != null) return inFlight;
    final future = _drainOnce();
    _activeDrain = future;
    return future.whenComplete(() {
      if (identical(_activeDrain, future)) {
        _activeDrain = null;
      }
      if (_queue.isNotEmpty && !_draining) {
        unawaited(_drain());
      }
    });
  }

  Future<void> _drainOnce() async {
    if (_queue.isEmpty) return;
    _draining = true;
    _activity.add(true);
    try {
      while (_queue.isNotEmpty) {
        final passes = _takePasses();
        for (final pass in passes) {
          if (pass.walletId == null) _enqueued.remove(pass.kind);
          _running.add(pass);
        }
        try {
          // Every pass settles only once its own wallets have all finished.
          // A paired Bitcoin/Liquid batch settles in its original order.
          final errors = await Future.wait(passes.map(_executePass));
          for (var index = 0; index < passes.length; index++) {
            _settlePass(passes[index], errors[index]);
          }
        } finally {
          for (final pass in passes) {
            _running.remove(pass);
          }
        }
      }
    } finally {
      _draining = false;
      if (!_activity.isClosed) _activity.add(false);
    }
  }

  /// Pops the next pass, pairing a routine Bitcoin pass with the routine
  /// Liquid pass queued directly behind it so both share the wallet pool.
  /// Every other pass keeps the strict FIFO order.
  List<_SyncPass> _takePasses() {
    final first = _queue.removeFirst();
    if (!_isRoutineWalletPass(first) || first.kind != SyncKind.bitcoin) {
      return [first];
    }
    final next = _queue.isEmpty ? null : _queue.first;
    if (next == null ||
        !_isRoutineWalletPass(next) ||
        next.kind != SyncKind.liquid) {
      return [first];
    }
    _queue.removeFirst();
    return [first, next];
  }

  static bool _isRoutineWalletPass(_SyncPass pass) =>
      pass.walletId == null &&
      (pass.kind == SyncKind.bitcoin || pass.kind == SyncKind.liquid);

  /// Runs one pass and keeps any thrown error instead of letting it abort the
  /// passes it runs alongside.
  Future<Object?> _executePass(_SyncPass pass) async {
    pass.clock.start();
    try {
      return await _runTask(pass);
    } catch (error) {
      return error;
    }
  }

  void _settlePass(_SyncPass pass, Object? error) {
    if (error == null && pass.walletId == null) {
      _lastSuccessAt[pass.kind] = _now();
    }
    _settle(pass, error);
  }

  void _settle(_SyncPass pass, Object? error) {
    final busy =
        (error is OverviewSyncException && error.failure is SyncBusyFailure) ||
        error is SyncBusyFailure;
    final walletId = pass.walletId;
    if (walletId != null && pass.isActive == null) {
      _manualPasses.remove(walletId);
      log.fine(
        'Wallet discovery finished reason=manual outcome=${busy
            ? 'busy'
            : error == null
            ? 'settled'
            : 'failed'}',
      );
      for (final waiter in pass.waiters) {
        waiter.complete(error);
      }
      pass.waiters.clear();
      return;
    }
    final readFailure = error is F ? _classifyFailure(error) : null;
    if (readFailure?.empty == true) pass.wallets = 0;
    final outcome = pass.wallets == 0
        ? 'no_wallets'
        : busy
        ? 'busy'
        : error == null
        ? 'settled'
        : 'failed';
    final category = busy
        ? 'busy'
        : error is OverviewSyncException
        ? error.failure.logCode
        : error is SyncFailure
        ? error.logCode
        : readFailure != null
        ? readFailure.code
        : error == null
        ? 'none'
        : 'operation';
    // Native and repository boundaries own failures. This row describes the
    // completed queue pass; legacy void sync cannot prove a native success.
    if (outcome != 'no_wallets' || _lastOutcome[pass.kind] != outcome) {
      log.fine(
        'Sync pass finished kind=${pass.kind.name} reason=${pass.reason.name} outcome=$outcome wallets=${pass.wallets ?? 'unknown'} category=$category elapsed_ms=${pass.clock.elapsedMilliseconds}',
      );
    }
    _lastOutcome[pass.kind] = outcome;
    for (final completer in pass.waiters) {
      if (!completer.isCompleted) completer.complete(error);
    }
    pass.waiters.clear();
  }

  /// Syncs every wallet the read returns through the wallet pool, then returns
  /// the failure that must fail the pass: the read's own failure, or the one it
  /// reports for a selection it could only read in part.
  ///
  /// One wallet failing never stops or strands the others: every wallet that
  /// started runs to completion before the first thrown error is rethrown, so
  /// the pass fails only after all its work is done.
  ///
  /// Deliberately not degraded to an empty list: `_drainOnce` stamps
  /// `_lastSuccessAt` for any pass that completes normally, so a swallowed
  /// read failure would both report a successful sync to pull-to-refresh and
  /// count toward the throttle — suppressing the retries that would recover
  /// from a transient failure.
  Future<F?> _syncAll(
    Future<Result<WalletRead<W, F>, F>> read, {
    required _SyncPass pass,
  }) async {
    switch (await read) {
      case Ok(:final value):
        final wallets = value.wallets;
        pass.wallets = wallets.length;
        final failures = List<(Object, StackTrace)?>.filled(
          wallets.length,
          null,
        );
        await Future.wait([
          for (var index = 0; index < wallets.length; index++)
            () async {
              await _walletSlots.acquire();
              try {
                await _syncWallet(
                  wallets[index],
                  discover: pass.discover,
                  reason: pass.reason,
                );
              } catch (error, stackTrace) {
                failures[index] = (error, stackTrace);
              } finally {
                _walletSlots.release();
              }
            }(),
        ]);
        for (final failure in failures) {
          if (failure != null) {
            final (error, stackTrace) = failure;
            Error.throwWithStackTrace(error, stackTrace);
          }
        }
        return value.incomplete;
      case Err(:final failure):
        return failure;
    }
  }

  /// The wallet read failure that failed the round, or null. Any other failure
  /// is thrown, as before.
  Future<Object?> _runTask(_SyncPass pass) async {
    final walletId = pass.walletId;
    if (walletId != null) {
      final isActive = pass.isActive;
      if (isActive != null) {
        pass.wallets = 0;
        if (!_isAppResumed || !isActive()) return null;
        final wallet = await _readPollingWallet(walletId);
        if (!_isAppResumed ||
            !isActive() ||
            wallet == null ||
            _walletKey(wallet).network != pass.walletNetwork) {
          return null;
        }
        pass.wallets = 1;
        // Receive must not bootstrap an unscanned Bitcoin wallet.
        await _syncWallet(
          wallet,
          discover: false,
          allowInitialScan: false,
          reason: pass.reason,
        );
        return null;
      }
      log.fine('Wallet discovery started reason=manual');
      if (!_isAppResumed) return const WalletDiscoveryUnavailableFailure();
      // Re-resolve from the active environment after waiting in the queue.
      switch (await _getWallets()) {
        case Err():
          return const WalletDiscoveryUnavailableFailure();
        case Ok(:final value):
          final wallet = value.wallets
              .where((wallet) => _walletKey(wallet).id == walletId)
              .firstOrNull;
          if (wallet == null ||
              _walletKey(wallet).network != pass.walletNetwork) {
            return const WalletDiscoveryUnavailableFailure();
          }
          await _syncWallet(
            wallet,
            discover: _walletKey(wallet).network is network.BitcoinNetwork,
            reason: pass.reason,
          );
          return null;
      }
    }
    switch (pass.kind) {
      case SyncKind.bitcoin:
        return _syncAll(_getWallets(onlyBitcoin: true), pass: pass);
      case SyncKind.liquid:
        return _syncAll(_getWallets(onlyLiquid: true), pass: pass);
      case SyncKind.swaps:
        final outcomeCallback = _syncSwapsOutcome;
        if (outcomeCallback != null) {
          final outcome = await outcomeCallback();
          lastSwapSyncOutcome = outcome;
          if (outcome.failure case final failure?) throw failure;
        } else {
          final syncSwaps = _syncSwaps;
          if (syncSwaps == null) {
            throw StateError('Swap refresh is unavailable');
          }
          await syncSwaps();
        }
      case SyncKind.sp:
        final callback = _syncSpOutcome;
        if (callback != null) {
          if (await callback() case Err(:final failure)) return failure;
        } else {
          await _syncSp?.call();
        }
    }
    return null;
  }

  void _onLifecycleChange(AppLifecycleState state) {
    final isResumed = state == AppLifecycleState.resumed;
    // Leaving resumed for any reason (inactive/hidden/paused/detached) closes
    // the gate; remember it so the return-to-resumed below replays any sync
    // that was gated off while away.
    if (!isResumed) _wasAway = true;
    _isAppResumed = isResumed;
    if (isResumed && _wasAway) {
      _wasAway = false;
      unawaited(_refreshPersistedRevisions());
      // Each pass records its outcome; underlying boundaries own failures.
      // Lifecycle refresh is best-effort with no awaiting caller.
      sync().ignore();
    }
  }

  Future<void> _refreshPersistedRevisions() async {
    try {
      await _refreshRevisions?.call();
    } on Exception {
      log.warning(
        'Wallet resume revision read unavailable category=revision_read',
      );
    }
  }

  void dispose() {
    _lifecycleListener.dispose();
    unawaited(_activity.close());
  }
}

/// Thrown by [SyncCoordinator.sync] when any of the requested kinds failed
/// during the drain pass that satisfied the call.
class SyncCoordinatorException implements Exception {
  const SyncCoordinatorException(this.failures);

  final Map<SyncKind, Object> failures;

  @override
  String toString() =>
      'SyncCoordinatorException(${failures.entries.map((e) => '${e.key}: ${e.value.runtimeType}').join(', ')})';
}

final class _SyncPass {
  final SyncKind kind;
  final String? walletId;
  final network.Network? walletNetwork;
  final bool Function()? isActive;
  bool discover;
  SyncTrigger trigger;
  int? wallets;
  final Stopwatch clock = Stopwatch();
  final List<Completer<Object?>> waiters = [];

  _SyncPass(
    this.kind,
    this.discover,
    this.trigger, {
    this.walletId,
    this.walletNetwork,
    this.isActive,
  });

  // Queued passes follow the user-trigger upgrade; joined running passes keep their original reason.
  SyncReason get reason => walletId != null && isActive == null
      ? SyncReason.manual
      : trigger == SyncTrigger.user
      ? SyncReason.pull
      : SyncReason.auto;
}

/// Counting semaphore bounding how many wallets a foreground pass syncs at
/// once. Wallets wait in FIFO order, so a limit of one reproduces a serial
/// pass in read order. Released slots transfer directly to the next waiter.
final class _WalletSlots {
  final int capacity;
  final Queue<Completer<void>> _waiters = Queue<Completer<void>>();
  int _inUse = 0;

  _WalletSlots(this.capacity);

  Future<void> acquire() {
    if (_inUse < capacity) {
      _inUse++;
      return Future<void>.value();
    }
    final waiter = Completer<void>();
    _waiters.add(waiter);
    return waiter.future;
  }

  void release() {
    if (_waiters.isNotEmpty) {
      _waiters.removeFirst().complete();
      return;
    }
    if (_inUse > 0) _inUse--;
  }
}
