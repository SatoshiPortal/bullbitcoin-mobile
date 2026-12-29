import 'package:preferences/preferences.dart' show AmountDisplayPreferences;
import 'package:coins/src/domain/wallet_utxo.dart';
import 'package:coins/src/domain/coins_failure.dart';
import 'package:coins/src/domain/utxo_sort_filter.dart';
import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:labels/labels.dart' show LabelSystem;

part 'coins_state.freezed.dart';

/// Top-level screen status. `ready`/`empty` are distinguished so the UI can
/// show the empty-state copy only after a completed load returned zero coins.
enum CoinsStatus { loading, ready, empty, error }

@freezed
abstract class CoinsState with _$CoinsState {
  const factory CoinsState({
    required String walletId,
    @Default(CoinsStatus.loading) CoinsStatus status,
    @Default([]) List<WalletUtxo> utxos,
    @Default({}) Set<String> allLabels,
    @Default(CoinsFilter()) CoinsFilter filter,
    @Default(false) bool selecting,
    @Default({}) Set<String> selectedOutpoints,
    @Default(false) bool syncing,
    CoinsFailure? failure,
    AmountDisplayPreferences? amountDisplay,
  }) = _CoinsState;

  const CoinsState._();

  /// The visible list — the pure sort/filter transform applied to [utxos].
  List<WalletUtxo> get visible => sortAndFilterUtxos(utxos, filter);

  /// The selected UTXO entities (intersection of selection with current utxos).
  List<WalletUtxo> get selectedUtxos => utxos
      .where((u) => selectedOutpoints.contains(utxoOutpointKey(u)))
      .toList();

  /// Total amount across all UTXOs, in sats.
  BigInt get totalSat => utxos.fold(BigInt.zero, (sum, u) => sum + u.amountSat);

  /// Total frozen amount, in sats.
  BigInt get frozenSat => utxos
      .where((u) => u.isFrozen)
      .fold(BigInt.zero, (sum, u) => sum + u.amountSat);

  /// Spendable (unfrozen) amount, in sats.
  BigInt get spendableSat => totalSat - frozenSat;

  bool get hasFrozen => utxos.any((u) => u.isFrozen);

  /// Whether the visible list is empty *because* a filter is narrowing it
  /// (distinct from "wallet has no coins").
  bool get isFilteredEmpty =>
      visible.isEmpty && utxos.isNotEmpty && filter.hasActiveFilter;

  bool get anySelectedFrozen => selectedUtxos.any((u) => u.isFrozen);

  bool get anySelectedUnfrozen => selectedUtxos.any((u) => !u.isFrozen);

  /// The private labels every selected coin carries, in the first coin's
  /// order: the ones a change to the selection adds or removes for all.
  List<String> get selectedLabels {
    final selected = selectedUtxos;
    if (selected.isEmpty) return const [];
    final shared = <String>{
      for (final label in selected.first.labels)
        if (!LabelSystem.isSystemLabel(label.label)) label.label,
    };
    for (final utxo in selected.skip(1)) {
      shared.retainAll({for (final label in utxo.labels) label.label});
    }
    return shared.toList();
  }
}
