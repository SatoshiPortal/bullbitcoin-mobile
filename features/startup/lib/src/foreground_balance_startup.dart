import 'dart:async';

import 'package:meta/meta.dart';
import 'package:preferences/preferences.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/storage.dart';
import 'package:sync/inventory.dart';
import 'package:sync/sync.dart';
import 'package:sync/write.dart';

import 'balance_startup_probe.dart';

part 'foreground_balance_observation.dart';

typedef _Candidate = ({WalletCatalogueStamp catalogue, int environmentEpoch});

/// A selected wallet Startup observes without loading it: the balances its
/// owner publishes, the generation they belong to, and the catalogue-bound
/// local load that fills them. Opening and loading stay separate, so the
/// observation exists before the first frame is published.
typedef ForegroundBalanceHandle = ({
  Observed<WalletBalances> balances,
  int generation,
  Future<Result<WalletRevision, SyncFailure>> Function(WalletCatalogueStamp)
  load,
});

/// Opens one selected wallet without loading it. [ForegroundBalanceStartup.mount]
/// wires it to the runtime; a focused test supplies its own handles or holds
/// the open step.
typedef ForegroundBalanceOpen =
    Future<Result<ForegroundBalanceHandle, SyncFailure>> Function(
      WalletKey key,
    );

/// Owns the first and subsequent local balance loads, not the Sync owner. It
/// observes the shared values each opened handle publishes: it never maps a
/// balance itself and never demands a retained total.
final class ForegroundBalanceStartup {
  final WalletCatalogueSignal _catalogue;
  final ForegroundSession _session;
  final Stream<bool> _transitions;
  final bool Function() _environmentChanging;
  final Future<bool> Function()? _isUnprotected;
  final Future<NetworkEnv?> Function() _readEnvironment;
  final Future<Result<List<WalletKey>, SyncFailure>> Function(
    WalletCatalogueStamp,
  )
  _select;
  final ForegroundBalanceOpen _open;
  final Stream<WalletRevisionState> Function() _revisions;

  final _changes = StreamController<void>.broadcast();
  late final observation = ForegroundBalanceObservation._(this);
  ForegroundBalanceContext? _context;
  final _subscriptions = <StreamSubscription<void>>[];
  final _keys = <WalletKey>{};
  final _due = <WalletKey>{};
  final _stale = <WalletKey>{};
  final _handles = <WalletKey, ForegroundBalanceHandle>{};
  final _watchers = <WalletKey, StreamSubscription<WalletBalances>>{};
  final _probe = BalanceStartupProbe.enabled ? BalanceStartupProbe() : null;
  _Candidate? _candidate;
  var _environmentEpoch = 0;
  var _admitted = false;
  var _awaitingUnprotected = false;
  _Candidate? _unprotectedCandidate;
  var _selecting = false;
  var _ready = false;
  var _settled = false;
  var _disabled = false;

  /// The one catalogue/context pass. Selection stays ordered and single; it
  /// never waits for a wallet load.
  Future<void>? _selection;

  /// One in-flight open-and-load per key. A held wallet only delays its own
  /// task: every other selected key runs independently.
  final _running = <WalletKey, Future<void>>{};
  Future<void>? _checkingUnprotected;
  Future<void>? _disposing;

  factory ForegroundBalanceStartup.mount({
    required WalletNativeRuntime Function() runtime,
    required SecretsInventory inventory,
    required Preferences preferences,
    ForegroundBalanceOpen? open,
  }) {
    // [open] is a test seam only: it wraps the same runtime handle with a
    // barrier or a substituted load outcome, and never replaces the wiring.
    final catalog = SecretsWalletCatalog.foreground(inventory);
    return ForegroundBalanceStartup.testing(
      catalogue: inventory.walletCatalogue,
      session: inventory.foregroundSession,
      transitions: preferences.environmentTransitions,
      environmentChanging: () => preferences.isEnvironmentChanging,
      isUnprotected: () async =>
          (await inventory.isProtected()).fold((value) => !value, (_) => false),
      readEnvironment: () async => (await preferences.readActiveEnvironment())
          .fold((value) => value.networkEnv, (_) => null),
      select: (stamp) async {
        final bound = catalog.bindWalletCatalogue(stamp);
        if (bound == null) return const Err(SyncClosedFailure());
        return (await bound.list()).map(
          (descriptors) => descriptors.map((value) => value.key).toList(),
        );
      },
      revisions: () => runtime().changes.stream,
      open:
          open ??
          (key) async {
            final native = runtime();
            return (await native.wallet(key)).map(
              (wallet) => (
                balances: wallet.balances,
                generation: wallet.generation,
                load: (catalogue) =>
                    native.loadWalletFromCatalogue(wallet, catalogue),
              ),
            );
          },
    );
  }

  @visibleForTesting
  ForegroundBalanceStartup.testing({
    required this._catalogue,
    required this._session,
    required this._transitions,
    required this._environmentChanging,
    this._isUnprotected,
    required this._readEnvironment,
    required this._select,
    required this._open,
    required this._revisions,
  });

  /// Called by the accepted PIN continuation (or the explicit no-PIN path).
  /// Arm and capture before starting or waiting for anything.
  void admitUnlock() {
    if (_disabled) return;
    if (_subscriptions.isEmpty) {
      _probe?.arm();
      _subscriptions.addAll([
        _session.changes.listen((token) {
          if (token == null) {
            revokeUnlock();
          } else if (_awaitingUnprotected) {
            _awaitingUnprotected = false;
            _considerUnprotected(token);
          } else {
            _schedule();
          }
        }),
        _catalogue.changes.listen((_) => _schedule()),
        _transitions.listen((changing) {
          if (changing) {
            _environmentEpoch++;
            _retire();
            _probe?.invalidate();
          } else {
            _schedule();
          }
        }),
        _revisions().listen(_onRevision),
      ]);
    }
    if (_session.capture() == null) {
      // Access can finish the no-PIN route before its automatic reopen has
      // finished draining. Do not treat the next protected grant as success.
      _awaitingUnprotected = true;
      return;
    }
    _awaitingUnprotected = false;
    _unprotectedCandidate = null;
    _admitted = true;
    _schedule();
  }

  void revokeUnlock() {
    _admitted = false;
    _awaitingUnprotected = false;
    _unprotectedCandidate = null;
    _retire();
    _probe?.invalidate();
  }

  void _considerUnprotected(SessionToken token) {
    final check = _isUnprotected;
    if (_disabled || check == null) return;
    final stamp = _catalogue.capture();
    if (stamp == null || !identical(stamp.grant, token)) return;
    _unprotectedCandidate = (
      catalogue: stamp,
      environmentEpoch: _environmentEpoch,
    );
    if (_checkingUnprotected != null) return;
    _checkingUnprotected = Future<void>.microtask(() async {
      try {
        while (!_disabled) {
          final captured = _unprotectedCandidate;
          if (captured == null) return;
          final accepted =
              _session.isCurrent(captured.catalogue.grant) && await check();
          if (!identical(captured, _unprotectedCandidate)) continue;
          _unprotectedCandidate = null;
          if (accepted &&
              !_disabled &&
              _session.isCurrent(captured.catalogue.grant)) {
            _admitted = true;
            if (!_environmentChanging() &&
                captured.environmentEpoch == _environmentEpoch &&
                _catalogue.isCurrent(captured.catalogue)) {
              _install(captured);
            }
          }
        }
      } finally {
        _checkingUnprotected = null;
      }
    });
  }

  void initialized(Result<void, SyncFailure> result) {
    if (_disabled || _settled) return;
    _probe?.initialized(result is Ok);
    _settled = true;
    _ready = result is Ok;
    _wake();
  }

  void _retire() {
    final hadContext = _context != null;
    _context = null;
    _candidate = null;
    _selecting = false;
    _keys.clear();
    _due.clear();
    _stale.clear();
    for (final subscription in _watchers.values) {
      unawaited(subscription.cancel());
    }
    _watchers.clear();
    _handles.clear();
    if (hadContext) _changes.add(null);
  }

  void _schedule() {
    if (_disabled || _environmentChanging()) return;
    if (!_admitted) {
      if (_unprotectedCandidate case final pending?) {
        _considerUnprotected(pending.catalogue.grant);
      }
      return;
    }
    final stamp = _catalogue.capture();
    if (stamp == null) return;
    final previous = _candidate;
    if (previous != null &&
        previous.environmentEpoch == _environmentEpoch &&
        identical(previous.catalogue.grant, stamp.grant) &&
        previous.catalogue.generation == stamp.generation) {
      return;
    }
    _install((catalogue: stamp, environmentEpoch: _environmentEpoch));
  }

  void _install(_Candidate candidate) {
    _retire();
    _candidate = candidate;
    _selecting = true;
    _wake();
  }

  bool _current(_Candidate candidate) =>
      !_disabled &&
      _admitted &&
      identical(_candidate, candidate) &&
      !_environmentChanging() &&
      _catalogue.isCurrent(candidate.catalogue);

  /// A published balance changed, or the handle stopped being observable. Every
  /// event is one observation change: readers re-read the shared value. An
  /// unavailable or closed handle is reopened once, to resolve a delete or
  /// re-import; a handle of the same generation is left alone, so a refused
  /// read cannot loop.
  void _onBalance(
    WalletKey key,
    ForegroundBalanceHandle handle,
    WalletBalances value,
  ) {
    final candidate = _candidate;
    if (candidate == null ||
        !_current(candidate) ||
        !identical(_handles[key], handle)) {
      return;
    }
    _changes.add(null);
    if (value.status != ValueStatus.unavailable &&
        value.status != ValueStatus.closed) {
      return;
    }
    _stale.add(key);
    _wake();
  }

  /// A commit for an admitted key never reloads a handle of its generation:
  /// the shared values reload their own frames. A key without a handle, or one
  /// whose handle still describes an older generation, is opened again.
  void _onRevision(WalletRevisionState state) {
    final candidate = _candidate;
    final key = state.stamp.key;
    if (candidate == null ||
        !_current(candidate) ||
        !_keys.contains(key) ||
        state.lifecycle != WalletLifecycle.active) {
      return;
    }
    final handle = _handles[key];
    if (handle == null) {
      _due.add(key);
    } else if (handle.generation != state.stamp.generation) {
      _stale.add(key);
    } else {
      return;
    }
    _wake();
  }

  void _wake() {
    final candidate = _candidate;
    if (candidate == null || !_current(candidate) || !_settled) return;
    if (_selection != null) return;
    if (_selecting) {
      _selection = Future<void>.microtask(() async {
        try {
          await _selectContext(candidate);
        } finally {
          _selection = null;
          _wake();
        }
      });
      return;
    }
    if (_due.isEmpty && _stale.isEmpty) return;
    // Independent keys run in parallel; a key already running coalesces its
    // next turn into that task's completion.
    for (final key in <WalletKey>{..._due, ..._stale}) {
      _start(key);
    }
  }

  /// Reads the environment and the catalogue in order for [candidate]. Never
  /// opens or loads a wallet, so it cannot be held behind one.
  Future<void> _selectContext(_Candidate candidate) async {
    _selecting = false;
    // The epoch was captured in the notification, before an older candidate
    // could select. Never adopt a read spanning a transition.
    final environment = await _readEnvironment();
    if (!_current(candidate)) return;
    _context = ForegroundBalanceContext._(environment, candidate);
    _changes.add(null);
    if (environment == null || !_ready) return;
    final selection = await _select(candidate.catalogue);
    if (!_current(candidate)) return;
    if (selection case Ok(:final value)) {
      _keys.addAll(value.where((key) => key.network.env == environment));
      _due.addAll(_keys);
    }
  }

  void _start(WalletKey key) {
    if (_disabled || _running.containsKey(key)) return;
    late final Future<void> task;
    task = Future<void>.microtask(() async {
      try {
        await _process(key);
      } finally {
        if (identical(_running[key], task)) _running.remove(key);
        _wake();
      }
    });
    _running[key] = task;
  }

  /// Opens [key] if needed and loads it at [WalletKey]'s own pace. Every await
  /// rechecks the candidate and the handle it started with, so a retire, a
  /// generation change or a replacement catalogue ends the task instead of
  /// publishing under a stale context.
  Future<void> _process(WalletKey key) async {
    final candidate = _candidate;
    if (candidate == null || !_current(candidate)) return;
    // One task consumes both flags: a key queued as due and stale is reopened
    // and loaded once, never twice.
    final stale = _stale.remove(key);
    final due = _due.remove(key);
    if (!stale && !due) return;
    if (!_keys.contains(key)) return;
    if (stale) {
      // A delete or a re-import ends the generation: only a handle of another
      // generation is rebuilt and loaded again.
      if (!await _reopen(candidate, key)) return;
    } else if (_handles[key] == null) {
      if (!await _openMissing(candidate, key)) return;
    }
    final handle = _handles[key];
    if (handle == null || !_current(candidate)) return;
    if (_probe case final probe?) await probe.beforeDemand();
    if (!_current(candidate) || !identical(_handles[key], handle)) return;
    _probe?.attempt();
    final result = await handle.load(candidate.catalogue);
    if (!_current(candidate)) return;
    _probe?.completed(result is Ok, liquid: key.network is LiquidNetwork);
  }

  /// Opens [key] for the first time and starts observing it before anything is
  /// loaded. The subscription is installed before the caller loads, so no
  /// publication is missed.
  Future<bool> _openMissing(_Candidate candidate, WalletKey key) async {
    final opened = await _open(key);
    if (!_current(candidate) || !_keys.contains(key)) return false;
    switch (opened) {
      case Err():
        await _drop(key);
        return false;
      case Ok(:final value):
        _watch(key, value);
        return true;
    }
  }

  /// Replaces [key]'s handle only when its generation changed. A handle of the
  /// same generation is left in place: it is what the published values say it
  /// is, and reloading it here would repeat a refused read.
  Future<bool> _reopen(_Candidate candidate, WalletKey key) async {
    final opened = await _open(key);
    if (!_current(candidate) || !_keys.contains(key)) return false;
    switch (opened) {
      case Err():
        await _drop(key);
        return false;
      case Ok(:final value):
        final previous = _handles[key];
        if (previous != null && previous.generation == value.generation) {
          return false;
        }
        _watch(key, value);
        return true;
    }
  }

  void _watch(WalletKey key, ForegroundBalanceHandle handle) {
    final previous = _watchers.remove(key);
    if (previous != null) unawaited(previous.cancel());
    _handles[key] = handle;
    _watchers[key] = handle.balances.stream.listen(
      (value) => _onBalance(key, handle, value),
    );
  }

  Future<void> _drop(WalletKey key) async {
    _handles.remove(key);
    _stale.remove(key);
    await _watchers.remove(key)?.cancel();
  }

  Future<void> dispose() => _disposing ??= _dispose();

  Future<void> _dispose() async {
    _disabled = true;
    _unprotectedCandidate = null;
    final watchers = _watchers.values.toList();
    _retire();
    _probe?.release();
    await Future.wait([
      ..._subscriptions.map((subscription) => subscription.cancel()),
      ...watchers.map((subscription) => subscription.cancel()),
    ]);
    await _checkingUnprotected;
    await _selection;
    // Every started open-and-load finishes or observes retirement; nothing new
    // can start once [_disabled] is set.
    await Future.wait(_running.values.toList());
    unawaited(_changes.close());
  }
}
