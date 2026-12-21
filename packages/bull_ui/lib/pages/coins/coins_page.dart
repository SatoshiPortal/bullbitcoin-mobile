import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/src/feedback/bull_refresh_indicator.dart'
    show BullRefreshLineAnchor;

import 'coins_selection_bar.dart';
import 'coins_summary_bar.dart';
import 'utxo_tile.dart';

enum CoinsPageStatus { loading, ready, empty, filteredEmpty, error }

typedef CoinFilterChipData = ({String label, VoidCallback onRemove});

typedef CoinsPageCopy = ({
  String title,
  String sortFilter,
  String resultCount,
  String clearAll,
  String selectedCount,
  String selectAll,
  String selectCoin,
  String closeSelection,
  String emptyTitle,
  String emptyBody,
  String filteredEmptyTitle,
  String clearFilters,
  String error,
  String retry,
  String selectHint,
  String frozen,
});

/// The Coins list. The host resolves selection, filtering and row actions.
class CoinsPage extends StatelessWidget {
  final CoinsPageStatus status;
  final CoinsPageCopy copy;
  final CoinsSummaryData? summary;
  final CoinsSelectionActionsData? selection;
  final List<CoinRowData> coins;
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
  final ValueChanged<String> onSelect;
  final ValueChanged<String> onToggle;
  final VoidCallback onUnfreeze;
  final ValueChanged<BuildContext> onAddressCopied;
  final Future<void> Function() onRefresh;

  const CoinsPage({
    super.key,
    required this.status,
    required this.copy,
    required this.summary,
    required this.selection,
    required this.coins,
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
    required this.onSelect,
    required this.onToggle,
    required this.onUnfreeze,
    required this.onAddressCopied,
    required this.onRefresh,
  });

  bool get _ready =>
      status == CoinsPageStatus.ready ||
      status == CoinsPageStatus.filteredEmpty;

  static void showAddressCopied(
    BuildContext context, {
    required String message,
  }) => BullSnackBar.show(
    context,
    message: message,
    leadingIcon: BullIcons.contentCopy,
  );

  static void showFreezeResult(
    BuildContext context, {
    required String message,
    required bool frozen,
    String? actionLabel,
    VoidCallback? onAction,
  }) => BullSnackBar.show(
    context,
    message: message,
    leadingIcon: frozen ? BullIcons.acUnit : BullIcons.lockOpen,
    actionLabel: actionLabel,
    onAction: onAction,
  );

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
                      if (summary != null) CoinsSummaryBar(data: summary),
                      if (_ready) _SubHeader(view: this),
                      Expanded(child: _Body(view: this)),
                      if (_ready) _FooterHint(text: copy.selectHint),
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
    return BullTopBar(
      title: view.copy.title,
      onBack: view.onBack,
      onAction: view._ready ? view.onSortFilter : null,
      actionIcon: BullIcons.tune,
      actionTooltip: view.copy.sortFilter,
      actionBadge: view.activeFilterCount > 0,
    );
  }
}

class _SelectionTopBar extends StatelessWidget {
  const _SelectionTopBar({required this.view});

  final CoinsPage view;

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 8, 16, 8),
      child: Row(
        children: [
          _NamedTapTarget(
            label: view.copy.closeSelection,
            onTap: view.onExitSelect,
            child: BullIcon(BullIcons.close, size: 24, color: colors.text),
          ),
          const SizedBox(width: 8),
          Expanded(
            // Prototype `wa-coins` bar title: tracked uppercase.
            child: Semantics(
              header: true,
              label: view.copy.selectedCount,
              child: ExcludeSemantics(
                child: Text(
                  view.copy.selectedCount.toUpperCase(),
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
            label: view.copy.selectAll,
            onTap: view.onSelectAll,
            child: Text(
              view.copy.selectAll,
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

/// Sub-header: Sort & Filter button + result count + Sync + active chips.
class _SubHeader extends StatelessWidget {
  const _SubHeader({required this.view});

  final CoinsPage view;

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final filtered = view.activeFilterCount > 0;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _NamedTapTarget(
                label: view.copy.sortFilter,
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
                        view.copy.sortFilter.toUpperCase(),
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
                  view.copy.resultCount,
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
                  BullFilterChip(label: chip.label, onRemove: chip.onRemove),
                _NamedTapTarget(
                  label: view.copy.clearAll,
                  onTap: view.onClearFilters,
                  child: Text(
                    view.copy.clearAll,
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
        return _EmptyState(copy: view.copy);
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
            // Prototype `wa-coins`: every coin carries its checkbox, and
            // [CoinsPage.selecting] only says whether any is ticked.
            selecting: true,
            selectLabel: view.copy.selectCoin,
            frozenLabel: view.copy.frozen,
            onLongPress: () => view.onSelect(coin.id),
            onToggle: () => view.onToggle(coin.id),
            onCopied: () => view.onAddressCopied(context),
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
  const _EmptyState({required this.copy});

  final CoinsPageCopy copy;

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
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
                copy.emptyTitle,
                textAlign: TextAlign.center,
                style: context.bullType.body.copyWith(
                  fontWeight: FontWeight.w700,
                  color: colors.text,
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              copy.emptyBody,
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
                view.copy.filteredEmptyTitle,
                textAlign: TextAlign.center,
                style: context.bullType.label.copyWith(
                  fontWeight: FontWeight.w700,
                  color: colors.text,
                ),
              ),
            ),
            const SizedBox(height: 6),
            _NamedTapTarget(
              label: view.copy.clearFilters,
              onTap: view.onClearFilters,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 8),
                child: Text(
                  view.copy.clearFilters,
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
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              view.copy.error,
              textAlign: TextAlign.center,
              style: context.bullType.body.copyWith(color: colors.textMuted),
            ),
            const SizedBox(height: 16),
            BullButton.primary(
              size: BullButtonSize.small,
              label: view.copy.retry,
              onPressed: view.onRefresh,
            ),
          ],
        ),
      ),
    );
  }
}

class _FooterHint extends StatelessWidget {
  const _FooterHint({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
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
