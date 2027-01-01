import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart' show ModalRoute;
import 'package:primitives/primitives.dart'
    show BitcoinUnit, ConvertAmount, FormatAmount;

import '../generated/l10n/coins_localizations.dart';
import 'coins_selection_bar.dart';
import 'coins_summary_bar.dart';
import 'utxo_tile.dart';

enum CoinsPageStatus { loading, ready, empty, filteredEmpty, error }

/// What the list failed to do, worded by the page.
enum CoinsPageError {
  loadFailed,
  freezeFailed,
  unfreezeFailed,
  somethingWentWrong,
  unexpected,
}

/// The facet of the filter a chip removes. [label] names a coin label chip.
enum CoinsFilterFacet { receive, change, frozen, unfrozen, label }

typedef CoinFilterChipData = ({
  CoinsFilterFacet facet,
  String? label,
  VoidCallback onRemove,
});

/// How amounts are written: the unit, and whether they are hidden.
typedef CoinsAmountDisplay = ({BitcoinUnit unit, bool hideAmounts});

/// The fiat price of one bitcoin, when the app has a valid quote.
typedef CoinsFiatRate = ({String currency, double rate});

/// The wallet's coin counts and amounts, summed by the host.
typedef CoinsSummaryData = ({
  int coinCount,
  BigInt totalSat,
  BigInt frozenSat,
  bool hasFrozen,
});

/// The words for what the list failed to do.
String coinsErrorText(CoinsLocalizations loc, CoinsPageError error) =>
    switch (error) {
      CoinsPageError.loadFailed => loc.coinsErrorLoadFailed,
      CoinsPageError.freezeFailed => loc.coinsErrorFreezeFailed,
      CoinsPageError.unfreezeFailed => loc.coinsErrorUnfreezeFailed,
      CoinsPageError.somethingWentWrong => loc.oopsSomethingWentWrong,
      CoinsPageError.unexpected => loc.coinsErrorUnexpected,
    };

/// The amount, unit and fiat conventions every row and the summary share.
String coinsAmountText(BigInt sats, CoinsAmountDisplay display) =>
    display.hideAmounts
    ? '••••'
    : display.unit == BitcoinUnit.btc
    ? FormatAmount.btc(ConvertAmount.satsToBtc(sats.toInt()))
    : FormatAmount.sats(sats.toInt());

Widget coinsAmountValue(
  BigInt sats,
  CoinsAmountDisplay display, {
  String mask = '••••',
  TextStyle? style,
  int? maxLines,
  TextOverflow? overflow,
}) {
  if (display.hideAmounts) {
    return Text(mask, style: style, maxLines: maxLines, overflow: overflow);
  }
  return BullAmountText(
    amount: display.unit == BitcoinUnit.btc
        ? FormatAmount.btcMagnitude(ConvertAmount.satsToBtc(sats.toInt()))
        : FormatAmount.satsMagnitude(sats.toInt()),
    unit: display.unit.code,
    style: style,
    maxLines: maxLines,
    overflow: overflow,
    semanticsLabel: coinsAmountText(sats, display),
  );
}

/// The Coins list. The host resolves selection, filtering and row actions.
class CoinsPage extends StatelessWidget {
  final CoinsPageStatus status;
  final CoinsPageError error;
  final CoinsAmountDisplay amountDisplay;
  final CoinsFiatRate? fiat;
  final CoinsSummaryData? summary;
  final CoinsSelectionActionsData? selection;
  final List<CoinRowData> coins;
  final int selectedCount;
  final int visibleCount;
  final int totalCount;
  final int activeFilterCount;
  final List<CoinFilterChipData> activeFilters;
  final bool selecting;
  final VoidCallback onBack;
  final VoidCallback onSortFilter;
  final VoidCallback onClearFilters;
  final VoidCallback onExitSelect;
  final VoidCallback onSelectAll;
  final VoidCallback onSend;
  final VoidCallback onSweep;
  final VoidCallback onFreeze;

  /// Opens the private labels of the selected coins.
  final VoidCallback onLabel;
  final ValueChanged<String> onSelect;
  final ValueChanged<String> onToggle;
  final VoidCallback onUnfreeze;
  final Future<void> Function() onRefresh;

  const CoinsPage({
    super.key,
    required this.status,
    required this.error,
    required this.amountDisplay,
    required this.fiat,
    required this.summary,
    required this.selection,
    required this.coins,
    required this.selectedCount,
    required this.visibleCount,
    required this.totalCount,
    required this.activeFilterCount,
    required this.activeFilters,
    required this.selecting,
    required this.onBack,
    required this.onSortFilter,
    required this.onClearFilters,
    required this.onExitSelect,
    required this.onSelectAll,
    required this.onSend,
    required this.onSweep,
    required this.onFreeze,
    required this.onLabel,
    required this.onSelect,
    required this.onToggle,
    required this.onUnfreeze,
    required this.onRefresh,
  });

  bool get _ready =>
      status == CoinsPageStatus.ready ||
      status == CoinsPageStatus.filteredEmpty;

  /// Words a failure the host reports outside the list, as a snack bar,
  /// only while the Coins screen is the one in front.
  static void showFailure(BuildContext context, CoinsPageError error) {
    if (ModalRoute.isCurrentOf(context) == false) return;
    BullSnackBar.show(
      context,
      message: coinsErrorText(CoinsLocalizations.of(context), error),
    );
  }

  /// Reports coins frozen.
  static void showFrozen(BuildContext context, {required int count}) =>
      BullSnackBar.show(
        context,
        message: CoinsLocalizations.of(context).coinsFrozenToast(count),
        leadingIcon: BullIcons.acUnit,
      );

  /// Reports coins unfrozen, with an undo that freezes them again.
  static void showUnfrozen(
    BuildContext context, {
    required int count,
    required VoidCallback onUndo,
  }) {
    final loc = CoinsLocalizations.of(context);
    BullSnackBar.show(
      context,
      message: loc.coinsUnfrozenToast(count),
      leadingIcon: BullIcons.lockOpen,
      actionLabel: loc.coinsUndo,
      onAction: onUndo,
    );
  }

  @override
  Widget build(BuildContext context) =>
      BullRefreshLineAnchor(builder: _buildPage);

  Widget _buildPage(Widget line) {
    final summary = this.summary;
    final selection = this.selection;
    return BullScaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            _TopChrome(view: this),
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Column(
                    children: [
                      if (summary != null)
                        CoinsSummaryBar(
                          data: summary,
                          display: amountDisplay,
                          fiat: fiat,
                        ),
                      if (_ready) _SubHeader(view: this),
                      Expanded(child: _Body(view: this)),
                      if (_ready) const _FooterHint(),
                    ],
                  ),
                  // Paint on top of the opaque summary, not behind it.
                  Positioned(top: 0, left: 0, right: 0, child: line),
                ],
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: selection == null
          ? null
          : CoinsSelectionBar(
              data: selection,
              onLabel: onLabel,
              onSend: onSend,
              onSweep: onSweep,
              onFreeze: onFreeze,
              onUnfreeze: onUnfreeze,
            ),
    );
  }
}

/// Top bar — swaps to a selection bar while selecting.
class _TopChrome extends StatelessWidget {
  const _TopChrome({required this.view});

  final CoinsPage view;

  @override
  Widget build(BuildContext context) {
    if (view.selecting) {
      return _SelectionTopBar(view: view);
    }
    final loc = CoinsLocalizations.of(context);
    return BullTopBar(
      title: loc.coinsTitle,
      onBack: view.onBack,
      trailing: view._ready
          ? BullFilterButton(
              tooltip: loc.coinsSortFilter,
              active: view.activeFilterCount > 0,
              onPressed: view.onSortFilter,
            )
          : null,
    );
  }
}

class _SelectionTopBar extends StatelessWidget {
  const _SelectionTopBar({required this.view});

  final CoinsPage view;

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final loc = CoinsLocalizations.of(context);
    final selectedCount = loc.coinsSelectedCount(view.selectedCount);
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 8, 16, 8),
      child: Row(
        children: [
          _NamedTapTarget(
            label: loc.coinsClose,
            onTap: view.onExitSelect,
            child: BullIcon(BullIcons.close, size: 24, color: colors.text),
          ),
          const SizedBox(width: 8),
          Expanded(
            // Prototype `wa-coins` bar title: tracked uppercase.
            child: Semantics(
              header: true,
              label: selectedCount,
              child: ExcludeSemantics(
                child: Text(
                  selectedCount.toUpperCase(),
                  textAlign: TextAlign.center,
                  style: context.bullType.caption.copyWith(
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.4,
                    color: colors.text,
                  ),
                ),
              ),
            ),
          ),
          _NamedTapTarget(
            label: loc.coinsSelectAll,
            onTap: view.onSelectAll,
            child: Text(
              loc.coinsSelectAll,
              style: context.bullType.label.copyWith(
                fontWeight: FontWeight.w700,
                color: colors.primaryText,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

String _chipLabel(CoinsLocalizations loc, CoinFilterChipData chip) =>
    switch (chip.facet) {
      CoinsFilterFacet.receive => loc.coinsKeychainReceive,
      CoinsFilterFacet.change => loc.coinsKeychainChange,
      CoinsFilterFacet.frozen => loc.coinsFrozenStatusFrozen,
      CoinsFilterFacet.unfrozen => loc.coinsFrozenStatusUnfrozen,
      CoinsFilterFacet.label => chip.label ?? '',
    };

/// Sub-header: Sort & Filter button + result count + Sync + active chips.
class _SubHeader extends StatelessWidget {
  const _SubHeader({required this.view});

  final CoinsPage view;

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final loc = CoinsLocalizations.of(context);
    final filtered = view.activeFilterCount > 0;
    final resultCount = filtered
        ? loc.coinsShownOf(view.visibleCount, view.totalCount)
        : loc.coinsUnspentOutputsCount(view.totalCount);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _NamedTapTarget(
                label: loc.coinsSortFilter,
                selected: filtered,
                onTap: view.onSortFilter,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: filtered
                        ? colors.primary.withValues(alpha: 0.08)
                        : colors.background,
                    borderRadius: BorderRadius.circular(
                      context.bullShapes.button,
                    ),
                    border: Border.all(
                      color: filtered ? colors.primary : colors.outlineVariant,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      BullIcon(
                        BullIcons.tune,
                        size: 16,
                        color: filtered ? colors.primaryText : colors.text,
                      ),
                      const SizedBox(width: 6),
                      // Prototype `.chip`: tracked uppercase.
                      Text(
                        loc.coinsSortFilter.toUpperCase(),
                        style: context.bullType.caption.copyWith(
                          letterSpacing: 1,
                          color: filtered ? colors.primaryText : colors.text,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (filtered) ...[
                        const SizedBox(width: 6),
                        BullBadge(
                          label: '${view.activeFilterCount}',
                          background: colors.primary,
                          foreground: colors.onPrimary,
                          radius: context.bullShapes.dot,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 12),
              // The count takes all the room the button leaves.
              Expanded(
                child: Text(
                  resultCount,
                  textAlign: TextAlign.end,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.bullType.caption.copyWith(
                    color: colors.textMuted,
                  ),
                ),
              ),
            ],
          ),
          if (filtered) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                for (final chip in view.activeFilters)
                  BullFilterChip(
                    label: _chipLabel(loc, chip),
                    onRemove: chip.onRemove,
                  ),
                _NamedTapTarget(
                  label: loc.coinsClearAll,
                  onTap: view.onClearFilters,
                  child: Text(
                    loc.coinsClearAll,
                    style: context.bullType.caption.copyWith(
                      color: colors.textMuted,
                      decoration: TextDecoration.underline,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// The list / state region.
class _Body extends StatelessWidget {
  const _Body({required this.view});

  final CoinsPage view;

  @override
  Widget build(BuildContext context) {
    switch (view.status) {
      case CoinsPageStatus.loading:
        return const _LoadingSkeleton();
      case CoinsPageStatus.error:
        return _ErrorState(view: view);
      case CoinsPageStatus.empty:
        return const _EmptyState();
      case CoinsPageStatus.filteredEmpty:
        return _FilteredEmptyState(view: view);
      case CoinsPageStatus.ready:
        return _UtxoList(view: view);
    }
  }
}

class _UtxoList extends StatelessWidget {
  const _UtxoList({required this.view});

  final CoinsPage view;

  @override
  Widget build(BuildContext context) {
    return BullRefreshIndicator(
      onRefresh: view.onRefresh,
      child: ListView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        itemCount: view.coins.length,
        itemBuilder: (context, index) {
          final coin = view.coins[index];
          return UtxoTile(
            key: ValueKey(coin.id),
            data: coin,
            display: view.amountDisplay,
            fiat: view.fiat,
            // Prototype `wa-coins`: every coin carries its checkbox, and
            // [CoinsPage.selecting] only says whether any is ticked.
            selecting: true,
            onLongPress: () => view.onSelect(coin.id),
            onToggle: () => view.onToggle(coin.id),
          );
        },
      ),
    );
  }
}

class _LoadingSkeleton extends StatelessWidget {
  const _LoadingSkeleton();

  @override
  Widget build(BuildContext context) {
    return ListView(
      physics: const NeverScrollableScrollPhysics(),
      children: [
        for (var i = 0; i < 5; i++)
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                BullShimmerLine(
                  width: 140,
                  height: 15,
                  padding: EdgeInsets.zero,
                ),
                SizedBox(height: 8),
                BullShimmerLine(
                  width: 90,
                  height: 11,
                  padding: EdgeInsets.zero,
                ),
                SizedBox(height: 8),
                BullShimmerLine(
                  width: 200,
                  height: 11,
                  padding: EdgeInsets.zero,
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState();

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final loc = CoinsLocalizations.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                color: colors.surfaceContainerHighest,
                shape: BoxShape.circle,
              ),
              child: BullIcon(
                BullIcons.accountBalanceWallet,
                size: 36,
                color: colors.textMuted,
              ),
            ),
            const SizedBox(height: 18),
            Semantics(
              header: true,
              child: Text(
                loc.coinsEmptyTitle,
                textAlign: TextAlign.center,
                style: context.bullType.body.copyWith(
                  fontWeight: FontWeight.w700,
                  color: colors.text,
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              loc.coinsEmptyBody,
              textAlign: TextAlign.center,
              style: context.bullType.label.copyWith(
                fontWeight: FontWeight.w400,
                height: 1.5,
                color: colors.textMuted,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FilteredEmptyState extends StatelessWidget {
  const _FilteredEmptyState({required this.view});

  final CoinsPage view;

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final loc = CoinsLocalizations.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            BullIcon(BullIcons.filterAltOff, size: 40, color: colors.textMuted),
            const SizedBox(height: 12),
            Semantics(
              header: true,
              child: Text(
                loc.coinsFilteredEmptyTitle,
                textAlign: TextAlign.center,
                style: context.bullType.label.copyWith(
                  fontWeight: FontWeight.w700,
                  color: colors.text,
                ),
              ),
            ),
            const SizedBox(height: 6),
            _NamedTapTarget(
              label: loc.coinsClearFilters,
              onTap: view.onClearFilters,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 8),
                child: Text(
                  loc.coinsClearFilters,
                  style: context.bullType.label.copyWith(
                    fontWeight: FontWeight.w700,
                    color: colors.primaryText,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ErrorState extends StatelessWidget {
  const _ErrorState({required this.view});

  final CoinsPage view;

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final loc = CoinsLocalizations.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              coinsErrorText(loc, view.error),
              textAlign: TextAlign.center,
              style: context.bullType.body.copyWith(color: colors.textMuted),
            ),
            const SizedBox(height: 16),
            BullButton.primary(
              size: BullButtonSize.small,
              label: loc.coinsErrorRetry,
              onPressed: view.onRefresh,
            ),
          ],
        ),
      ),
    );
  }
}

class _FooterHint extends StatelessWidget {
  const _FooterHint();

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final text = CoinsLocalizations.of(context).coinsSelectHint;
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Flexible(
              child: Text(
                text,
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                // Prototype `.cap`.
                style: context.bullType.caption.copyWith(
                  color: colors.textMuted,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _NamedTapTarget extends StatelessWidget {
  final String label;
  final bool? selected;
  final VoidCallback onTap;
  final Widget child;

  const _NamedTapTarget({
    required this.label,
    required this.onTap,
    required this.child,
    this.selected,
  });

  @override
  Widget build(BuildContext context) => Semantics(
    label: label,
    button: true,
    selected: selected,
    excludeSemantics: true,
    onTap: onTap,
    child: GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      excludeFromSemantics: true,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
        child: Center(widthFactor: 1, heightFactor: 1, child: child),
      ),
    ),
  );
}
