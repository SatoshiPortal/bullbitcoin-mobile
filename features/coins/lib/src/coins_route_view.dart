import 'package:label_editor/label_editor.dart' show LabelEditor;
import 'package:bitcoin_price/bitcoin_price.dart';
import 'package:bull_ui/bull_ui.dart'
    show BuildContext, StatelessWidget, Widget;
import 'package:coins/src/domain/utxo_sort_filter.dart';
import 'package:coins/src/domain/wallet_utxo.dart';
import 'package:coins/src/presentation/coins_cubit.dart';
import 'package:coins/src/presentation/coins_failure_page_error.dart';
import 'package:coins/src/presentation/coins_state.dart';
import 'package:coins_pages/coins_pages.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:primitives/primitives.dart' show BitcoinUnit, Outpoint;
import 'package:sync/sync.dart' show Keychain;

typedef CoinLabelName = String Function(BuildContext context, String label);

class CoinsView extends StatelessWidget {
  const CoinsView({
    super.key,
    required this.labelName,
    required this.onSend,
    required this.onSweep,
  });

  /// How a stored label is named: the app's own labels are stored as codes.
  final CoinLabelName labelName;

  final Future<void> Function(Set<Outpoint> outpoints) onSend;
  final Future<void> Function(Set<Outpoint> outpoints) onSweep;

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<CoinsCubit, CoinsState>(
      listenWhen: (prev, curr) =>
          prev.failure != curr.failure && curr.failure != null,
      listener: (context, state) {
        final failure = state.failure;
        if (failure != null) {
          CoinsPage.showFailure(context, failure.toPageError());
          context.read<CoinsCubit>().clearFailure();
        }
      },
      builder: (context, state) {
        final cubit = context.read<CoinsCubit>();
        final visible = state.visible;
        final filter = state.filter;
        final hideAmounts = state.amountDisplay?.hideAmounts ?? true;
        final unit = state.amountDisplay?.bitcoinUnit ?? BitcoinUnit.btc;
        final hasFrozen = state.hasFrozen;
        return CoinsPage(
          status: switch (state.status) {
            CoinsStatus.loading => CoinsPageStatus.loading,
            CoinsStatus.error => CoinsPageStatus.error,
            CoinsStatus.empty => CoinsPageStatus.empty,
            CoinsStatus.ready =>
              state.isFilteredEmpty
                  ? CoinsPageStatus.filteredEmpty
                  : CoinsPageStatus.ready,
          },
          error: state.failure?.toPageError() ?? CoinsPageError.unexpected,
          amountDisplay: (unit: unit, hideAmounts: hideAmounts),
          fiat: BitcoinPriceFeature.watchFiatRate(context),
          summary: state.status == CoinsStatus.loading
              ? null
              : (
                  coinCount: state.utxos.length,
                  totalSat: state.totalSat,
                  frozenSat: state.frozenSat,
                  hasFrozen: hasFrozen,
                ),
          // The actions stay under the list; they wait for a ticked coin.
          selection: visible.isNotEmpty
              ? (
                  canLabel: state.selectedUtxos.isNotEmpty,
                  canSpend:
                      state.anySelectedUnfrozen && !state.anySelectedFrozen,
                  canFreeze: state.anySelectedUnfrozen,
                  canUnfreeze:
                      state.anySelectedFrozen && !state.anySelectedUnfrozen,
                )
              : null,
          coins: [
            for (final coin in visible)
              (
                id: utxoOutpointKey(coin),
                amountSat: coin.amountSat,
                address: coin.address,
                labels:
                    [
                          ...coin.labels.map((label) => label.label),
                          ...coin.addressLabels.map((label) => label.label),
                          ...coin.txLabels.map((label) => label.label),
                        ]
                        .where((label) => label.isNotEmpty)
                        .map((label) => labelName(context, label))
                        .toList(),
                keychain: coin is! BitcoinWalletUtxo
                    ? null
                    : coin.addressKeyChain == Keychain.external
                    ? CoinKeychain.receive
                    : CoinKeychain.change,
                isLiquid: coin is LiquidWalletUtxo,
                confirmations: coin.confirmations,
                isConfirmed: coin.isConfirmed,
                isFrozen: coin.isFrozen,
                selected: state.selectedOutpoints.contains(
                  utxoOutpointKey(coin),
                ),
              ),
          ],
          selectedCount: state.selectedOutpoints.length,
          visibleCount: visible.length,
          totalCount: state.utxos.length,
          activeFilterCount: filter.activeFilterCount,
          activeFilters: [
            if (filter.keychain != KeychainFilter.all)
              (
                facet: filter.keychain == KeychainFilter.receive
                    ? CoinsFilterFacet.receive
                    : CoinsFilterFacet.change,
                label: null,
                onRemove: () => cubit.applyFilter(
                  filter.copyWith(keychain: KeychainFilter.all),
                ),
              ),
            if (filter.frozen != FrozenFilter.all)
              (
                facet: filter.frozen == FrozenFilter.frozen
                    ? CoinsFilterFacet.frozen
                    : CoinsFilterFacet.unfrozen,
                label: null,
                onRemove: () => cubit.applyFilter(
                  filter.copyWith(frozen: FrozenFilter.all),
                ),
              ),
            for (final label in filter.labels)
              (
                facet: CoinsFilterFacet.label,
                label: labelName(context, label),
                onRemove: () => cubit.applyFilter(
                  filter.copyWith(labels: {...filter.labels}..remove(label)),
                ),
              ),
          ],
          selecting: state.selectedOutpoints.isNotEmpty,
          onBack: context.pop,
          onSortFilter: () => _openSortFilterSheet(context, state),
          onClearFilters: cubit.clearFilters,
          onExitSelect: cubit.exitSelect,
          onSelectAll: cubit.selectAllUnfrozen,
          onSend: () => _openTransaction(context, state, open: onSend),
          onSweep: () => _openTransaction(context, state, open: onSweep),
          onFreeze: () => _confirmFreeze(context, state),
          onLabel: () => _manageLabels(context),
          onSelect: cubit.toggle,
          onToggle: cubit.toggle,
          onUnfreeze: () => _unfreeze(context, state),
          onAddressCopied: CoinsPage.showAddressCopied,
          onRefresh: cubit.refresh,
        );
      },
    );
  }

  Future<void> _openTransaction(
    BuildContext context,
    CoinsState state, {
    required Future<void> Function(Set<Outpoint> outpoints) open,
  }) async {
    final outpoints = {
      for (final utxo in state.selectedUtxos)
        (txId: utxo.txId, vout: utxo.vout),
    };
    await open(outpoints);
    if (context.mounted) await context.read<CoinsCubit>().load();
  }

  Future<void> _manageLabels(BuildContext context) async {
    final cubit = context.read<CoinsCubit>();
    await LabelEditor.manage(
      context,
      labels: cubit.state.selectedLabels,
      suggestionsFuture: Future.value(cubit.state.allLabels),
      onAdd: cubit.addSelectedLabel,
      onRemove: cubit.removeSelectedLabel,
    );
    if (!cubit.isClosed) cubit.keepVisibleSelection();
  }

  Future<void> _confirmFreeze(BuildContext context, CoinsState state) async {
    final selected = state.selectedUtxos.where((u) => !u.isFrozen).toList();
    final outpoints = selected.map(utxoOutpointKey).toList();
    if (outpoints.isEmpty) return;
    final selectedFrozenSum = selected.fold(
      BigInt.zero,
      (sum, u) => sum + u.amountSat,
    );
    final makesSpendableZero =
        state.spendableSat - selectedFrozenSum <= BigInt.zero;

    await FreezeConfirmDialog.show(
      context,
      builder: (dialogContext) => FreezeConfirmDialog(
        count: outpoints.length,
        leavesNothingSpendable: makesSpendableZero,
        onCancel: dialogContext.pop,
        onConfirm: () {
          dialogContext.pop();
          _freeze(context, outpoints);
        },
      ),
    );
  }

  Future<void> _freeze(BuildContext context, List<String> outpoints) async {
    final cubit = context.read<CoinsCubit>();
    final ok = await cubit.freeze(outpoints);
    if (!context.mounted || !ok) return;
    CoinsPage.showFrozen(context, count: outpoints.length);
  }

  Future<void> _unfreeze(BuildContext context, CoinsState state) async {
    final keys = state.selectedUtxos
        .where((u) => u.isFrozen)
        .map(utxoOutpointKey)
        .toList();
    if (keys.isEmpty) return;
    final cubit = context.read<CoinsCubit>();
    final ok = await cubit.unfreeze(keys);
    if (!context.mounted || !ok) return;
    CoinsPage.showUnfrozen(
      context,
      count: keys.length,
      onUndo: () => cubit.freeze(keys),
    );
  }

  void _openSortFilterSheet(BuildContext context, CoinsState state) {
    final cubit = context.read<CoinsCubit>();
    const frozenOrder = [
      FrozenFilter.all,
      FrozenFilter.unfrozen,
      FrozenFilter.frozen,
    ];
    final filter = state.filter;
    CoinsSortFilterSheet.show(
      context,
      showKeychain: !state.utxos.any((utxo) => utxo is LiquidWalletUtxo),
      selection: (
        sort: filter.sort.index,
        keychain: filter.keychain.index,
        frozen: frozenOrder.indexOf(filter.frozen),
        labels: filter.labels,
      ),
      allLabels: state.allLabels,
      labelName: (label) => labelName(context, label),
      onChanged: (choice) => cubit.applyFilter(
        CoinsFilter(
          sort: CoinsSort.values[choice.sort],
          keychain: KeychainFilter.values[choice.keychain],
          frozen: frozenOrder[choice.frozen],
          labels: choice.labels,
        ),
      ),
    );
  }
}
