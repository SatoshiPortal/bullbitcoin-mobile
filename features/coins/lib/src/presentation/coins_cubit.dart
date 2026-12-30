import 'package:preferences/preferences.dart' show AmountDisplayPreferences;
import 'package:coins/src/domain/usecases/watch_coins_amount_display_usecase.dart';
import 'package:coins/src/domain/usecases/watch_wallet_revisions_usecase.dart';

import 'dart:async';

import 'package:primitives/primitives.dart';
import 'package:coins/src/domain/coins_failure.dart';
import 'package:coins/src/domain/usecases/add_coin_label_usecase.dart';
import 'package:coins/src/domain/usecases/freeze_utxos_usecase.dart';
import 'package:coins/src/domain/usecases/remove_coin_label_usecase.dart';
import 'package:coins/src/domain/usecases/get_utxos_usecase.dart';
import 'package:coins/src/domain/usecases/refresh_coins_usecase.dart';
import 'package:coins/src/domain/usecases/unfreeze_utxos_usecase.dart';
import 'package:coins/src/domain/utxo_sort_filter.dart';
import 'package:coins/src/presentation/coins_state.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:coins/src/domain/usecases/load_coin_label_filters_usecase.dart';

/// Debounce applied before reloading after a wallet sync finishes — a real
/// wait that keeps multiple finish events from each triggering a reload.
const _syncReloadDebounce = Duration(seconds: 3);

/// Reads in a row that may find the wallet mid-update before the list
/// reports a load failure.
const _busyRetryLimit = 5;

/// Thin presentation layer for the Coins view: calls the feature usecases,
/// holds UI state, derives the visible list via the pure sort/filter function,
/// and reacts to wallet syncs. No business decisions live here.
class CoinsCubit extends Cubit<CoinsState> {
  CoinsCubit({
    WatchWalletRevisionsUsecase? watchWalletRevisionsUsecase,
    WatchCoinsAmountDisplayUsecase? watchAmountDisplayUsecase,
    required String walletId,
    required this._getUtxosUsecase,
    required this._freezeUtxosUsecase,
    required this._unfreezeUtxosUsecase,
    required this._refreshCoinsUsecase,
    required this._loadCoinLabelFilters,
    required this._addCoinLabelUsecase,
    required this._removeCoinLabelUsecase,
    required Stream<String> startedSyncs,
    required Stream<String> finishedSyncs,
  }) : super(CoinsState(walletId: walletId)) {
    _amountDisplaySubscription = watchAmountDisplayUsecase?.execute().listen((
      preferences,
    ) {
      if (!isClosed) emit(state.copyWith(amountDisplay: preferences));
    });
    _startedSub = startedSyncs.listen((_) {
      if (!isClosed) emit(state.copyWith(syncing: true));
    });
    _revisionsSubscription = watchWalletRevisionsUsecase
        ?.execute(walletId: walletId)
        .listen((_) => _scheduleReload());
    _finishedSub = finishedSyncs.listen((_) => _scheduleReload());
  }

  final GetUtxosUsecase _getUtxosUsecase;
  final FreezeUtxosUsecase _freezeUtxosUsecase;
  final UnfreezeUtxosUsecase _unfreezeUtxosUsecase;
  final RefreshCoinsUsecase _refreshCoinsUsecase;
  final LoadCoinLabelFiltersUsecase _loadCoinLabelFilters;
  final AddCoinLabelUsecase _addCoinLabelUsecase;
  final RemoveCoinLabelUsecase _removeCoinLabelUsecase;

  late final StreamSubscription<AmountDisplayPreferences?>?
  _amountDisplaySubscription;
  StreamSubscription? _startedSub;
  StreamSubscription? _finishedSub;
  StreamSubscription? _revisionsSubscription;
  Timer? _debounceTimer;
  int _busyRetries = 0;
  bool _closing = false;

  @override
  Future<void> close() async {
    _closing = true;
    _debounceTimer?.cancel();
    await _amountDisplaySubscription?.cancel();
    await _revisionsSubscription?.cancel();
    await _startedSub?.cancel();
    await _finishedSub?.cancel();
    return super.close();
  }

  // ── Loading ───────────────────────────────────────────────────────────────

  /// [afterChange] hides a list that a busy read would leave showing freeze
  /// states from before the change.
  Future<void> load({bool afterChange = false}) async {
    _debounceTimer?.cancel();
    if (_closing) return;
    if (state.status == CoinsStatus.error) {
      emit(state.copyWith(status: CoinsStatus.loading, failure: null));
    }
    final result = await _getUtxosUsecase.execute(walletId: state.walletId);
    switch (result) {
      case Err(failure: CoinsBusyFailure()) when _busyRetries < _busyRetryLimit:
        _busyRetries++;
        if (afterChange && !isClosed) {
          emit(state.copyWith(status: CoinsStatus.loading));
        }
        await _scheduleReload();
      case Err(:final failure):
        _busyRetries = 0;
        if (!isClosed) {
          emit(
            state.copyWith(
              status: CoinsStatus.error,
              failure: failure,
              syncing: false,
            ),
          );
        }
      case Ok(:final value):
        _busyRetries = 0;
        final labels = await _loadCoinLabelFilters.execute();
        if (isClosed) return;

        final stillPresent = value.map(utxoOutpointKey).toSet();
        final prunedSelection = state.selectedOutpoints
            .where(stillPresent.contains)
            .toSet();

        emit(
          state.copyWith(
            utxos: value,
            allLabels: labels,
            selectedOutpoints: prunedSelection,
            status: value.isEmpty ? CoinsStatus.empty : CoinsStatus.ready,
            syncing: false,
            failure: null,
          ),
        );
    }
  }

  Future<void> refresh() async {
    await _refreshCoinsUsecase.execute(walletId: state.walletId);
    await load();
  }

  Future<void> _scheduleReload() async {
    _debounceTimer?.cancel();
    if (_closing) return;
    _debounceTimer = Timer(_syncReloadDebounce, load);
  }

  // ── Selection ───────────────────────────────────────────────────────────────

  void enterSelect({String? seedOutpoint}) {
    emit(
      state.copyWith(
        selecting: true,
        selectedOutpoints: seedOutpoint != null ? {seedOutpoint} : {},
      ),
    );
  }

  void exitSelect() {
    emit(state.copyWith(selecting: false, selectedOutpoints: {}));
  }

  void toggle(String outpoint) {
    final next = Set<String>.from(state.selectedOutpoints);
    if (!next.remove(outpoint)) next.add(outpoint);
    emit(state.copyWith(selectedOutpoints: next));
  }

  /// Selects every unfrozen coin in the currently visible list.
  void selectAllUnfrozen() {
    final unfrozen = state.visible
        .where((u) => !u.isFrozen)
        .map(utxoOutpointKey)
        .toSet();
    emit(state.copyWith(selectedOutpoints: unfrozen));
  }

  // ── Filtering ───────────────────────────────────────────────────────────────

  void applyFilter(CoinsFilter filter) => _filter(filter);

  /// Drops from the selection the coins the filter now hides, after a label
  /// change took them out of it.
  void keepVisibleSelection() => _filter(state.filter);

  void clearFilters() => _filter(CoinsFilter(sort: state.filter.sort));

  /// A coin the filter hides leaves the selection: Freeze, Sweep and Send
  /// only ever act on coins the user can see.
  void _filter(CoinsFilter filter) {
    final visible = sortAndFilterUtxos(
      state.utxos,
      filter,
    ).map(utxoOutpointKey).toSet();
    emit(
      state.copyWith(
        filter: filter,
        selectedOutpoints: state.selectedOutpoints.intersection(visible),
      ),
    );
  }

  // ── Freeze / Unfreeze ─────────────────────────────────────────────────────

  /// Returns `true` on success, `false` if the freeze failed.
  /// Callers must gate any success UI on the return value rather than
  /// re-reading [state] — the UI listener clears [CoinsState.failure]
  /// before an awaiting caller's continuation runs.
  Future<bool> freeze(List<String> outpointKeys) async {
    final result = await _freezeUtxosUsecase.execute(
      walletId: state.walletId,
      outpoints: _toOutpoints(outpointKeys),
    );
    switch (result) {
      case Err(:final failure):
        if (!isClosed) emit(state.copyWith(failure: failure));
        return false;
      case Ok():
        await load(afterChange: true);
        if (!isClosed) exitSelect();
        return true;
    }
  }

  /// Returns `true` on success, `false` if the unfreeze failed (error emitted).
  /// See [freeze] for why callers must use the return value, not [state].
  Future<bool> unfreeze(List<String> outpointKeys) async {
    final result = await _unfreezeUtxosUsecase.execute(
      walletId: state.walletId,
      outpoints: _toOutpoints(outpointKeys),
    );
    switch (result) {
      case Err(:final failure):
        if (!isClosed) emit(state.copyWith(failure: failure));
        return false;
      case Ok():
        await load(afterChange: true);
        if (!isClosed) exitSelect();
        return true;
    }
  }

  // ── Labels ────────────────────────────────────────────────────────────────

  /// Gives every selected coin [label]. Resolves to whether it was kept; the
  /// caller reports a failure, so none is put in [state].
  Future<bool> addSelectedLabel(String label) async {
    if (state.selectedUtxos.isEmpty) return false;
    final result = await _addCoinLabelUsecase.execute(
      walletId: state.walletId,
      outpoints: _selectedOutpoints(),
      label: label,
    );
    return _afterLabelChange(result);
  }

  /// Takes [label] off every selected coin. Resolves to whether it was kept.
  Future<bool> removeSelectedLabel(String label) async {
    if (state.selectedUtxos.isEmpty) return false;
    final result = await _removeCoinLabelUsecase.execute(
      outpoints: _selectedOutpoints(),
      label: label,
    );
    return _afterLabelChange(result);
  }

  List<Outpoint> _selectedOutpoints() => [
    for (final utxo in state.selectedUtxos) (txId: utxo.txId, vout: utxo.vout),
  ];

  Future<bool> _afterLabelChange(Result<void, CoinsFailure> result) async {
    await load();
    return result is Ok;
  }

  /// Clears a transient failure after the UI has shown it.
  void clearFailure() {
    if (state.failure != null) emit(state.copyWith(failure: null));
  }

  List<Outpoint> _toOutpoints(List<String> keys) {
    return keys.map((k) {
      final i = k.lastIndexOf(':');
      final txId = k.substring(0, i);
      final vout = int.parse(k.substring(i + 1));
      return (txId: txId, vout: vout);
    }).toList();
  }
}
