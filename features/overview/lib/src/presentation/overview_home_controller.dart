import 'dart:async';

import 'package:bull_logger/bull_logger.dart';
import 'package:flutter/foundation.dart'
    show ValueListenable, ValueNotifier, VoidCallback, setEquals;
import 'package:preferences/preferences.dart' show AmountDisplayPreferences;
import 'package:primitives/primitives.dart' show BitcoinNetwork, NetworkEnv, Ok;
import 'package:silent/silent.dart' show SilentHomeObservation;
import 'package:swap_feature/swap_feature.dart'
    show SwapActivity, SwapHomeServerCheck;
import 'package:swaps/swaps.dart' show Swap, SwapServerConnectionEvent;
import 'package:sync/sync.dart' show WalletKey;

import '../domain/check_electrum_server_usecase.dart';
import '../domain/home_network_warnings.dart';
import '../domain/home_swap_server_warning.dart';
import '../domain/home_sync_pass.dart';
import '../domain/ongoing_swaps.dart';
import '../domain/overview_amount_display.dart';
import '../domain/overview_catalogue.dart';
import '../domain/overview_home_source.dart';
import '../domain/overview_load_failure.dart';
import '../domain/sync_trigger.dart';
import 'overview_home_state.dart';

/// Home's presentation and lifecycle coordinator.
///
/// It owns no data: the Overview catalogue stays the row and balance source,
/// and the Overview coordinator stays the only sync queue. This controller
/// copies the catalogue's current projection, joins the owner observations
/// Home needs (amount preferences, Electrum outcomes, Silent, swaps, backups)
/// and publishes one immutable [OverviewHomeState].
///
/// Everything it calls is either Overview's own domain or a narrow public
/// capability injected by the composition root. It never reads another
/// feature's internals and never opens a wallet itself.
final class OverviewHomeController
    implements ValueListenable<OverviewHomeState> {
  final OverviewHomeSource _catalogue;
  final HomeSyncPass _sync;
  final OverviewAmountDisplay _amountDisplay;
  final OngoingSwaps _ongoingSwaps;
  final SwapActivity? _swapActivity;
  final SwapHomeServerCheck _swapServerCheck;
  final Future<bool?> Function() _readBackupWarning;
  final Future<bool?> Function(WalletKey) _readPhysicalBackup;
  final Future<bool> Function() _proxyNeedsAttention;
  final CheckElectrumServerUsecase _checkElectrumServer;
  final SilentHomeObservation _silentHome;
  final DateTime Function() _clock;

  final ValueNotifier<OverviewHomeState> _state = ValueNotifier(
    const OverviewHomeState.initial(),
  );

  late final HomeNetworkWarnings _networkWarnings = HomeNetworkWarnings(
    serverOnline: _checkElectrumServer.execute,
    proxyNeedsAttention: _proxyNeedsAttention,
  );
  late final StreamSubscription<void> _catalogueSubscription;
  late final StreamSubscription<HomeSyncStart> _startedSubscription;
  late final StreamSubscription<WalletKey> _finishedSubscription;
  late final StreamSubscription<HomeElectrumOutcome> _electrumSubscription;
  late final StreamSubscription<bool> _activitySubscription;
  late final StreamSubscription<SwapServerConnectionEvent>
  _swapServerSubscription;
  Timer? _swapServerClear;
  final Map<String, StreamSubscription<Swap>> _swapWatches = {};
  late final StreamSubscription<AmountDisplayPreferences?>
  _amountDisplaySubscription;

  OverviewCatalogueStatus _status = OverviewCatalogueStatus.replacing;
  var _wallets = <OverviewHomeWallet>[];
  final _syncing = <WalletKey>{};
  final _syncRuns = <WalletKey, int>{};
  final _swaps = <Swap>[];
  final _swapServer = HomeSwapServerWarning();
  AmountDisplayPreferences? _amountPreferences;
  var _isRefreshing = false;
  var _isSyncPassActive = false;
  bool? _backupNeeded;
  Set<WalletKey> _backupKeys = {};
  Set<WalletKey> _defaultKeys = {};
  var _backupDismissed = false;
  var _silentVisible = false;
  var _silentConfigured = false;
  var _silentBalanceSat = 0;
  var _silentLoading = false;
  var _backupChecksStarted = false;

  Future<void> _electrumUpdates = Future.value();
  Future<void>? _refresh;
  var _refreshGeneration = 0;
  var _swapsReadVersion = 0;
  var _backupReadVersion = 0;
  var _silentRetired = false;
  String? _publishedMembership;
  var _closed = false;

  /// [syncStarted] and [syncFinished] carry per-wallet sync activity;
  /// [electrumResults] carries only outcomes worth warning about.
  OverviewHomeController({
    required this._catalogue,
    required this._sync,
    required this._amountDisplay,
    required this._ongoingSwaps,
    required this._swapServerCheck,
    required this._readBackupWarning,
    required this._readPhysicalBackup,
    required this._proxyNeedsAttention,
    required this._checkElectrumServer,
    required this._silentHome,
    required Stream<HomeSyncStart> syncStarted,
    required Stream<WalletKey> syncFinished,
    required Stream<HomeElectrumOutcome> electrumResults,
    this._swapActivity,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now {
    _catalogueSubscription = _catalogue.changes.listen(
      (_) => _onCatalogueChanged(),
    );
    _startedSubscription = syncStarted.listen(_onSyncStarted);
    _finishedSubscription = syncFinished.listen(_onSyncFinished);
    _electrumSubscription = electrumResults.listen(_enqueueElectrumOutcome);
    _activitySubscription = _sync.activity.listen(_onSyncActivity);
    _swapServerSubscription = _swapServerCheck.connection().listen(
      _onSwapServerConnection,
    );
    _amountDisplaySubscription = _amountDisplay.watch().listen(
      _onAmountDisplay,
    );
    _silentHome.observe(_refreshSilent);
    // The activity stream does not replay: a pass already draining when Home
    // mounts must still show its progress.
    _isSyncPassActive = _sync.isSyncPassActive;
    _onCatalogueChanged();
    unawaited(_readSwaps());
  }

  /// Starts backup reads only after their owners and wallet admission exist.
  /// Early catalogue or sync events need no queue: activation reads the
  /// current defaults. Repeated calls, including after close, are inert.
  void startBackupChecks() {
    if (_closed || _backupChecksStarted) return;
    _backupChecksStarted = true;
    unawaited(_verifyBackup());
  }

  /// The screen listens; nothing else mutates this state.
  ValueListenable<OverviewHomeState> get state => _state;

  @override
  OverviewHomeState get value => _state.value;

  /// Home's refreshing state for the onboarding slot.
  Stream<bool> refreshStates() {
    late final StreamController<bool> output;
    void publish() => output.add(value.isRefreshing);
    output = StreamController<bool>.broadcast(
      onListen: () {
        addListener(publish);
        publish();
      },
      onCancel: () => removeListener(publish),
    );
    return output.stream;
  }

  /// Emits when Home transitions out of a refresh.
  Stream<void> refreshCompletions() {
    late final StreamController<void> output;
    var wasRefreshing = value.isRefreshing;
    void publish() {
      final refreshing = value.isRefreshing;
      if (wasRefreshing && !refreshing) output.add(null);
      wasRefreshing = refreshing;
    }

    output = StreamController<void>.broadcast(
      onListen: () => addListener(publish),
      onCancel: () => removeListener(publish),
    );
    return output.stream;
  }

  @override
  void addListener(VoidCallback listener) {
    if (!_closed) _state.addListener(listener);
  }

  @override
  void removeListener(VoidCallback listener) {
    if (!_closed) _state.removeListener(listener);
  }

  OverviewHomeState get current => _state.value;

  bool get isClosed => _closed;

  /// Automatic visibility trigger: request the coordinator's routine pass
  /// without waiting for it. The indicator still tracks the round.
  void refreshVisible() {
    if (_closed) return;
    unawaited(_beginRefresh(trigger: SyncTrigger.automatic, retrySwaps: false));
  }

  /// Pull-to-refresh. Never throws: a failed round is already surfaced in
  /// [state], and a `RefreshIndicator` callback must not complete with an
  /// error. The returned future resolves once this round settled, so the
  /// spinner stops after bitcoin and liquid both ran.
  Future<void> refresh() async {
    if (_closed) return;
    if (_catalogue case final OverviewHomeMembershipRetry retry) {
      retry.retryMembership();
    }
    await _beginRefresh(trigger: SyncTrigger.user, retrySwaps: true);
  }

  /// Wait for the refresh already represented by the UI, without requesting
  /// another one. Used when the indicator auto-shows for a background round.
  Future<void> waitForRefresh() async {
    final pending = _refresh;
    if (pending != null) await pending;
  }

  /// Recheck backup status without requesting a sync or refreshing swaps.
  Future<void> verifyBackup() async {
    if (_closed) return;
    await _verifyBackup();
  }

  /// Session-scoped, like the legacy Home: dismissing hides the card until the
  /// next launch, it is not persisted.
  void dismissBackupWarning() {
    if (_closed || _backupDismissed) return;
    _backupDismissed = true;
    _publish();
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _refreshGeneration++;
    _networkWarnings.close();
    await _catalogueSubscription.cancel();
    await _startedSubscription.cancel();
    await _finishedSubscription.cancel();
    await _electrumSubscription.cancel();
    await _activitySubscription.cancel();
    await _swapServerSubscription.cancel();
    _swapServerClear?.cancel();
    await _amountDisplaySubscription.cancel();
    for (final watch in _swapWatches.values) {
      await watch.cancel();
    }
    _swapWatches.clear();
    await _silentHome.close();
    _state.dispose();
  }

  Future<void> _beginRefresh({
    required SyncTrigger trigger,
    required bool retrySwaps,
  }) {
    if (_closed) return Future.value();
    final generation = ++_refreshGeneration;
    _swapsReadVersion++;
    _isRefreshing = true;
    _publish();
    final refresh = _performRefresh(
      generation: generation,
      trigger: trigger,
      retrySwaps: retrySwaps,
    );
    _refresh = refresh;
    return refresh;
  }

  Future<void> _performRefresh({
    required int generation,
    required SyncTrigger trigger,
    required bool retrySwaps,
  }) async {
    if (retrySwaps) unawaited(_swapActivity?.retryOngoingSwaps());
    _refreshSilent();
    await _sync.sync(trigger: trigger);
    if (_closed || generation != _refreshGeneration) return;
    await _readSwaps();
    if (_closed || generation != _refreshGeneration) return;
    unawaited(_verifyBackup());
    _refreshSilent();
    if (generation == _refreshGeneration) _isRefreshing = false;
    _publish();
  }

  void _onCatalogueChanged() {
    if (_closed) return;
    final snapshot = _catalogue.snapshot;
    final retired =
        snapshot.status == OverviewCatalogueStatus.revoked ||
        snapshot.status == OverviewCatalogueStatus.replacing ||
        snapshot.status == OverviewCatalogueStatus.closed;
    if (retired) {
      _refreshGeneration++;
      _swapsReadVersion++;
      _isRefreshing = false;
      _swaps.clear();
      for (final watch in _swapWatches.values) {
        unawaited(watch.cancel());
      }
      _swapWatches.clear();
      _networkWarnings.reset();
      _syncRuns.clear();
    }
    final wasUnreadable = _status == OverviewCatalogueStatus.unreadable;
    _status = snapshot.status;
    _wallets = snapshot.wallets;
    final keys = {for (final wallet in _wallets) wallet.entry.key};
    final defaults = {
      for (final wallet in _wallets)
        if (wallet.entry.isDefault) wallet.entry.key,
    };
    if (retired ||
        !setEquals(keys, _backupKeys) ||
        !setEquals(defaults, _defaultKeys) ||
        (keys.isEmpty &&
            wasUnreadable != (_status == OverviewCatalogueStatus.unreadable))) {
      _backupKeys = retired ? {} : keys;
      _defaultKeys = retired ? {} : defaults;
      _backupReadVersion++;
      _backupNeeded = null;
      unawaited(_verifyBackup());
    }
    _syncing.removeWhere((key) => !keys.contains(key));
    _networkWarnings.retain(defaults);
    _updateSilent(snapshot);
    _publish();
  }

  Future<void> _readSwaps() async {
    final version = ++_swapsReadVersion;
    final result = await _ongoingSwaps.read();
    if (_closed || version != _swapsReadVersion) return;
    // A read failure is not evidence that there are no swaps in progress:
    // keep the last known notices instead of emptying them.
    if (result case Ok(:final value)) {
      _swaps
        ..clear()
        ..addAll(value);
      final settled = _watchSwaps();
      _publish();
      // A swap that left the list paid a wallet or was refunded to one:
      // the balances on screen are older than that.
      if (settled) {
        unawaited(
          _beginRefresh(trigger: SyncTrigger.automatic, retrySwaps: false),
        );
      }
    }
  }

  /// Follows every listed swap, so Home changes when the engine changes one
  /// and not only when a wallet sync happens to finish. Answers whether a
  /// followed swap is no longer listed.
  bool _watchSwaps() {
    final listed = {for (final swap in _swaps) swap.id};
    final ended = _swapWatches.keys
        .where((id) => !listed.contains(id))
        .toList();
    for (final id in ended) {
      unawaited(_swapWatches.remove(id)?.cancel());
    }
    for (final id in listed) {
      _swapWatches[id] ??= _ongoingSwaps
          .watch(id)
          .skip(1)
          .listen((_) => unawaited(_readSwaps()), onError: (Object _) {});
    }
    return ended.isNotEmpty;
  }

  void _onSwapServerConnection(SwapServerConnectionEvent event) {
    if (_closed) return;
    final changed = _swapServer.record(event);
    _swapServerClear?.cancel();
    if (_swapServer.clearsAt case final clearsAt?) {
      final wait = clearsAt.difference(_clock());
      _swapServerClear = Timer(
        wait.isNegative ? Duration.zero : wait,
        _publish,
      );
    }
    if (changed) _publish();
  }

  /// Keep the last completed decision for this wallet set while rereading.
  /// Only an unavailable RecoverBull answer falls back to the physical check.
  Future<void> _verifyBackup() async {
    // Unreadable membership does not mean there are no wallets to back up.
    if (_closed ||
        !_backupChecksStarted ||
        (_backupKeys.isEmpty &&
            _status != OverviewCatalogueStatus.unreadable)) {
      return;
    }
    final version = ++_backupReadVersion;
    final physical = _readPhysicalBackups(_defaultKeys);
    final needed = await _readBackupWarning();
    if (_closed || version != _backupReadVersion) return;
    if (needed == null) log.warning('recoverbull.backup.status.unavailable');
    final decision = needed ?? await physical;
    if (_closed || version != _backupReadVersion) return;
    _backupNeeded = decision;
    _publish();
  }

  Future<bool> _readPhysicalBackups(Set<WalletKey> defaults) async {
    final values = await Future.wait(
      defaults.map((key) async {
        try {
          return await _readPhysicalBackup(key);
        } on Exception {
          return null;
        }
      }),
    );
    return values.any((verified) => verified != true);
  }

  void _refreshSilent() {
    if (_closed) return;
    unawaited(
      _silentHome.refresh((update) {
        if (_closed) return;
        _silentVisible = update.visible ?? _silentVisible;
        _silentConfigured = update.configured ?? _silentConfigured;
        _silentBalanceSat = update.balanceSat ?? _silentBalanceSat;
        _silentLoading = update.loading;
        _publish();
      }),
    );
  }

  void _onSyncStarted(HomeSyncStart start) {
    if (_closed ||
        _status == OverviewCatalogueStatus.revoked ||
        _status == OverviewCatalogueStatus.replacing ||
        _status == OverviewCatalogueStatus.closed) {
      return;
    }
    _syncRuns[start.key] = start.runId;
    if (!_wallets.any((wallet) => wallet.entry.key == start.key)) return;
    if (_syncing.add(start.key)) _publish();
  }

  void _onSyncFinished(WalletKey key) {
    if (_closed) return;
    if (_status == OverviewCatalogueStatus.revoked ||
        _status == OverviewCatalogueStatus.replacing ||
        _status == OverviewCatalogueStatus.closed) {
      return;
    }
    if (!_wallets.any((wallet) => wallet.entry.key == key)) return;
    final changed = _syncing.remove(key);
    // A finished pass can change a swap's state and the backup answer even
    // when the balance stayed the same.
    unawaited(_readSwaps());
    unawaited(_verifyBackup());
    if (changed) _publish();
  }

  // A proxy wait on one chain must not discard a current outcome from the other.
  void _enqueueElectrumOutcome(HomeElectrumOutcome outcome) {
    _electrumUpdates = _electrumUpdates.then(
      (_) => _applyElectrumOutcome(outcome),
    );
    unawaited(_electrumUpdates);
  }

  bool _acceptsElectrumOutcome(HomeElectrumOutcome outcome) {
    return !_closed &&
        _status != OverviewCatalogueStatus.revoked &&
        _status != OverviewCatalogueStatus.replacing &&
        _status != OverviewCatalogueStatus.closed &&
        _wallets.any(
          (wallet) => wallet.entry.isDefault && wallet.entry.key == outcome.key,
        ) &&
        _syncRuns[outcome.key] == outcome.runId;
  }

  Future<void> _applyElectrumOutcome(HomeElectrumOutcome outcome) async {
    if (!_acceptsElectrumOutcome(outcome)) return;
    final applied = await _networkWarnings.update(
      key: outcome.key,
      isLiquid: outcome.isLiquid,
      success: outcome.success,
      isCurrent: () => _acceptsElectrumOutcome(outcome),
    );
    if (applied) _publish();
  }

  void _onSyncActivity(bool active) {
    if (_closed || _isSyncPassActive == active) return;
    _isSyncPassActive = active;
    _publish();
  }

  void _onAmountDisplay(AmountDisplayPreferences? preferences) {
    if (_closed) return;
    _amountPreferences = preferences;
    _publish();
  }

  void _updateSilent(OverviewHomeSnapshot snapshot) {
    switch (snapshot.status) {
      case OverviewCatalogueStatus.replacing ||
          OverviewCatalogueStatus.revoked ||
          OverviewCatalogueStatus.closed:
        if (!_silentRetired) {
          _silentRetired = true;
          _silentHome.catalogReplacing();
        }
        _publishedMembership = null;
        _silentVisible = false;
        _silentConfigured = false;
        _silentBalanceSat = 0;
        _silentLoading = false;
      case OverviewCatalogueStatus.ready ||
          OverviewCatalogueStatus.empty ||
          OverviewCatalogueStatus.partial ||
          OverviewCatalogueStatus.unreadable:
        _silentRetired = false;
        final membership = [
          for (final wallet in snapshot.wallets)
            '${wallet.entry.key.id}|${wallet.entry.key.network}',
        ]..sort();
        if (membership.join(',') == _publishedMembership) return;
        _publishedMembership = membership.join(',');
        _silentHome.catalogPublished({
          for (final wallet in snapshot.wallets) wallet.entry.key.network.env,
        });
        _refreshSilent();
    }
  }

  void _publish() {
    if (_closed) return;
    _state.value = OverviewHomeState(
      status: _status,
      rows: _rows(),
      totalSat: _total(),
      arkScope: _arkScope(),
      isRefreshing: _isRefreshing,
      isSyncPassActive: _isSyncPassActive,
      hideAmounts: _amountPreferences?.hideAmounts,
      networkWarnings: List.unmodifiable(
        _networkWarnings.visible(syncing: _syncing),
      ),
      swapServerUnreachable: _swapServer.visible(
        swapsInProgress: _swaps.isNotEmpty,
        now: _clock(),
      ),
      loadFailure: _loadFailure(),
      ongoingSwaps: List.unmodifiable(_swaps),
      backupCard: _backupNeeded == true,
      backupWarning: _showBackupWarning(),
      silent: (
        visible: _silentVisible,
        configured: _silentConfigured,
        balanceSat: _silentBalanceSat,
        loading: _silentLoading,
      ),
    );
  }

  List<OverviewHomeRow> _rows() => List.unmodifiable([
    for (final wallet in _wallets)
      (
        selection: (
          key: wallet.entry.key,
          label: wallet.entry.label,
          isDefault: wallet.entry.isDefault,
        ),
        signer: wallet.entry.signer,
        origin: _origin(wallet.entry.key),
        balanceSat: wallet.balanceSat,
        isSyncing: _syncing.contains(wallet.entry.key),
      ),
  ]);

  /// Identity for display only: the same fallback `Wallet.displayLabel` used,
  /// with the regtest suffix stripped by its producer.
  static String _origin(WalletKey key) =>
      key.network.env == NetworkEnv.regtest && key.id.endsWith(':regtest')
      ? key.id.substring(0, key.id.length - ':regtest'.length)
      : key.id;

  int? _total() {
    if (_status == OverviewCatalogueStatus.partial ||
        _status == OverviewCatalogueStatus.unreadable) {
      return null;
    }
    var total = (_silentVisible && _silentConfigured) ? _silentBalanceSat : 0;
    for (final wallet in _wallets) {
      final balance = wallet.balanceSat;
      if (balance == null) return null;
      total += balance;
    }
    return total;
  }

  String _arkScope() => [
    for (final wallet in _wallets)
      if (wallet.entry.isDefault &&
          wallet.entry.key.network == BitcoinNetwork.regtest)
        (wallet.entry.key.id, wallet.entry.masterFingerprint?.hex ?? ''),
  ].toString();

  /// A wallet missing from the list must never go unexplained: it would read
  /// as lost funds.
  OverviewLoadFailure? _loadFailure() => switch (_status) {
    OverviewCatalogueStatus.unreadable ||
    OverviewCatalogueStatus.partial => OverviewLoadFailure.loadFailed,
    _ when _networkWarnings.walletNotUpdated(syncing: _syncing) =>
      OverviewLoadFailure.balancesMayBeStale,
    _ => null,
  };

  /// Funds and no backup: the balances that can be read must hold something.
  /// An unknown balance, such as the moment a sync hands over to the new
  /// balances, never raises it; the home card still asks for the backup.
  bool _showBackupWarning() =>
      _backupNeeded == true && !_backupDismissed && _knownBalanceSat() > 0;

  int _knownBalanceSat() {
    var total = (_silentVisible && _silentConfigured) ? _silentBalanceSat : 0;
    for (final wallet in _wallets) {
      total += wallet.balanceSat ?? 0;
    }
    return total;
  }
}
