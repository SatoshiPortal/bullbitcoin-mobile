import 'package:bitcoin_price/bitcoin_price.dart';
import 'package:coins_pages/coins_pages.dart'
    show
        CoinsFiatLine,
        CoinsPage,
        CoinsPageStatus,
        CoinsSortFilterPanel,
        FreezeConfirmDialog;
import 'package:bull_ui/bull_ui.dart';
import 'package:coins/src/coins_l10n.dart';
import 'package:coins/src/domain/utxo_sort_filter.dart';
import 'package:coins/src/domain/wallet_utxo.dart';
import 'package:coins/src/presentation/coins_cubit.dart';
import 'package:coins/src/presentation/coins_failure_l10n.dart';
import 'package:coins/src/presentation/coins_state.dart';
import 'package:coins/src/widgets/coins_sort_filter_sheet.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:primitives/primitives.dart'
    show BitcoinUnit, ConvertAmount, FormatAmount, Outpoint;
import 'package:sync/sync.dart' show Keychain;

class CoinsView extends StatelessWidget {
  const CoinsView({super.key, required this.onSend, required this.onSweep});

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
          BullSnackBar.show(context, message: failure.toTranslated(context));
          context.read<CoinsCubit>().clearFailure();
        }
      },
      builder: (context, state) {
        final loc = context.loc;
        final cubit = context.read<CoinsCubit>();
        final visible = state.visible;
        final filter = state.filter;
        final selectedCount = loc.coinsSelectedCount(
          state.selectedOutpoints.length,
        );
        final hideAmounts = state.amountDisplay?.hideAmounts ?? true;
        final unit = state.amountDisplay?.bitcoinUnit ?? BitcoinUnit.btc;
        String format(BigInt sats) => hideAmounts
            ? '••••'
            : unit == BitcoinUnit.btc
            ? FormatAmount.btc(ConvertAmount.satsToBtc(sats.toInt()))
            : FormatAmount.sats(sats.toInt());
        final total = state.totalSat;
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
          copy: (
            title: loc.coinsTitle,
            sortFilter: loc.coinsSortFilter,
            resultCount: filter.hasActiveFilter
                ? loc.coinsShownOf(visible.length, state.utxos.length)
                : loc.coinsUnspentOutputsCount(state.utxos.length),
            clearAll: loc.coinsClearAll,
            selectedCount: selectedCount,
            selectAll: loc.coinsSelectAll,
            selectCoin: loc.coinsSelectCoins,
            closeSelection: loc.closeDialogButton,
            emptyTitle: loc.coinsEmptyTitle,
            emptyBody: loc.coinsEmptyBody,
            filteredEmptyTitle: loc.coinsFilteredEmptyTitle,
            clearFilters: loc.coinsClearFilters,
            error:
                state.failure?.toTranslated(context) ??
                loc.coinsErrorUnexpected,
            retry: loc.coinsErrorRetry,
            selectHint: loc.coinsSelectHint,
            frozen: loc.coinsFrozen,
          ),
          summary: state.status == CoinsStatus.loading
              ? null
              : (
                  totalLabel: loc.coinsSummaryCoinsCount(state.utxos.length),
                  total: format(total),
                  fiat: hideAmounts
                      ? null
                      : _FiatLine(sats: total, summary: true),
                  frozenLabel: loc.coinsFrozen,
                  frozen: hasFrozen ? format(state.frozenSat) : '—',
                  frozenSubtitle: hasFrozen
                      ? '${format(state.spendableSat)} ${loc.coinsSpendable.toLowerCase()}'
                      : loc.coinsNoneFrozen,
                  hasFrozen: hasFrozen,
                ),
          // The actions stay under the list; they wait for a ticked coin.
          selection: visible.isNotEmpty
              ? (
                  send: loc.sendTitle,
                  sweep: loc.coinsSweep,
                  freeze: loc.coinsFreeze,
                  unfreeze: loc.coinsUnfreeze,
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
                amountText: hideAmounts ? '••••••' : format(coin.amountSat),
                fiat: _FiatLine(sats: coin.amountSat, hidden: hideAmounts),
                address: coin.address,
                labels: [
                  ...coin.labels.map((label) => label.label),
                  ...coin.addressLabels.map((label) => label.label),
                  ...coin.txLabels.map((label) => label.label),
                ].where((label) => label.isNotEmpty).toList(),
                keychainLabel: coin is! BitcoinWalletUtxo
                    ? null
                    : coin.addressKeyChain == Keychain.external
                    ? loc.coinsKeychainReceive
                    : loc.coinsKeychainChange,
                isReceive: coin.addressKeyChain == Keychain.external,
                confirmations: coin.confirmations,
                isPending: !coin.isConfirmed,
                status: !coin.isConfirmed
                    ? loc.coinsPending
                    : coin is LiquidWalletUtxo
                    ? loc.coreWalletTransactionStatusConfirmed
                    : loc.coinsConfsCount(coin.confirmations),
                isFrozen: coin.isFrozen,
                selected: state.selectedOutpoints.contains(
                  utxoOutpointKey(coin),
                ),
              ),
          ],
          activeFilterCount: filter.activeFilterCount,
          activeFilters: [
            if (filter.keychain != KeychainFilter.all)
              (
                label: filter.keychain == KeychainFilter.receive
                    ? loc.coinsKeychainReceive
                    : loc.coinsKeychainChange,
                onRemove: () => cubit.applyFilter(
                  filter.copyWith(keychain: KeychainFilter.all),
                ),
              ),
            if (filter.frozen != FrozenFilter.all)
              (
                label: filter.frozen == FrozenFilter.frozen
                    ? loc.coinsFrozenStatusFrozen
                    : loc.coinsFrozenStatusUnfrozen,
                onRemove: () => cubit.applyFilter(
                  filter.copyWith(frozen: FrozenFilter.all),
                ),
              ),
            for (final label in filter.labels)
              (
                label: label,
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
          onSelect: cubit.toggle,
          onToggle: cubit.toggle,
          onUnfreeze: () => _unfreeze(context, state),
          onAddressCopied: (context) => CoinsPage.showAddressCopied(
            context,
            message: loc.addressCardCopiedMessage,
          ),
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
      builder: (dialogContext) {
        final loc = dialogContext.loc;
        return FreezeConfirmDialog(
          title: loc.coinsFreezeConfirmTitle(outpoints.length),
          body: loc.coinsFreezeConfirmBody,
          warning: makesSpendableZero ? loc.coinsFreezeZeroWarning : null,
          cancelLabel: loc.cancel,
          confirmLabel: loc.coinsFreeze,
          onCancel: dialogContext.pop,
          onConfirm: () {
            dialogContext.pop();
            _freeze(context, outpoints);
          },
        );
      },
    );
  }

  Future<void> _freeze(BuildContext context, List<String> outpoints) async {
    final cubit = context.read<CoinsCubit>();
    final ok = await cubit.freeze(outpoints);
    if (!context.mounted || !ok) return;
    CoinsPage.showFreezeResult(
      context,
      message: context.loc.coinsFrozenToast(outpoints.length),
      frozen: true,
    );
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
    CoinsPage.showFreezeResult(
      context,
      message: context.loc.coinsUnfrozenToast(keys.length),
      frozen: false,
      actionLabel: context.loc.coinsUndo,
      onAction: () => cubit.freeze(keys),
    );
  }

  void _openSortFilterSheet(BuildContext context, CoinsState state) {
    final cubit = context.read<CoinsCubit>();
    CoinsSortFilterPanel.show(
      context,
      child: CoinsSortFilterSheet(
        showKeychain: !state.utxos.any((utxo) => utxo is LiquidWalletUtxo),
        filter: state.filter,
        allLabels: state.allLabels,
        onApply: (filter) {
          cubit.applyFilter(filter);
          context.pop();
        },
        onReset: () {
          cubit.clearFilters();
          context.pop();
        },
      ),
    );
  }
}

class _FiatLine extends StatelessWidget {
  final BigInt sats;
  final bool summary;
  final bool hidden;

  const _FiatLine({
    required this.sats,
    this.summary = false,
    this.hidden = false,
  });

  @override
  Widget build(BuildContext context) => CoinsFiatLine(
    fiat: BitcoinPriceFeature.watchFiatAmount(context, sats.toInt()),
    summary: summary,
    hidden: hidden,
  );
}
