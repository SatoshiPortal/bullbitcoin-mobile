import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/pages/atlas_refresh_delay.dart';
import 'package:atlas/frames/wallet_demo.dart';
import 'package:bull_ui/pages.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart' show FormatAmount;

typedef _Coin = ({
  String id,
  int sats,
  String address,
  String label,
  int depth,
  bool isReceive,
});

class CoinsFrame extends StatefulWidget {
  const CoinsFrame({required this.entry, super.key});

  final AtlasEntry entry;

  @override
  State<CoinsFrame> createState() => _CoinsFrameState();
}

class _CoinsFrameState extends State<CoinsFrame> {
  static const _walletCoins = <_Coin>[
    (
      id: 'sample-savings',
      sats: 1178000,
      address: 'bc1qqyqszqgpqyqszqgpqyqszqgpqyqszqgpyfl4f3',
      label: 'Savings',
      depth: 12,
      isReceive: true,
    ),
    (
      id: 'sample-change',
      sats: 52000,
      address: 'bc1qqcrqvpsxqcrqvpsxqcrqvpsxqcrqvpsxyecswd',
      label: 'Change',
      depth: 0,
      isReceive: false,
    ),
    (
      id: 'sample-reserve',
      sats: 18000,
      address: 'bc1qqgpqyqszqgpqyqszqgpqyqszqgpqyqsz4desz8',
      label: 'Reserve',
      depth: 6,
      isReceive: true,
    ),
  ];
  static const _coldCoins = <_Coin>[
    (
      id: 'sample-cold',
      sats: 42000,
      address: 'bc1qqvpsxqcrqvpsxqcrqvpsxqcrqvpsxqcr5ac3gx',
      label: 'Cold storage',
      depth: 36,
      isReceive: true,
    ),
  ];

  static const _keychains = ['All', 'Receive', 'Change'];
  static const _frozenStates = ['All', 'Unfrozen', 'Frozen'];
  final _changes = ValueNotifier(0);
  final _frozen = {'sample-reserve'};
  final _selected = <String>{};
  bool _selecting = false;
  CoinsSortFilterChoice _filter = (sort: 0, keychain: 0, frozen: 0, labels: {});

  @override
  void dispose() {
    _changes.dispose();
    super.dispose();
  }

  void _update(VoidCallback change) {
    change();
    _changes.value++;
  }

  void _apply(CoinsSortFilterChoice choice) => _update(() => _filter = choice);

  void _clearFilters() =>
      _apply((sort: _filter.sort, keychain: 0, frozen: 0, labels: {}));

  Iterable<_Coin> _visible(List<_Coin> coins) => coins.where((coin) {
    final chain = _filter.keychain;
    final frozen = _filter.frozen;
    final isFrozen = _frozen.contains(coin.id);
    return (chain == 0 || (chain == 1) == coin.isReceive) &&
        (frozen == 0 || (frozen == 2) == isFrozen) &&
        (_filter.labels.isEmpty || _filter.labels.contains(coin.label));
  });

  int _compare(_Coin a, _Coin b) {
    final aFrozen = _frozen.contains(a.id);
    final bFrozen = _frozen.contains(b.id);
    if (aFrozen != bFrozen) return aFrozen ? 1 : -1;
    final primary = switch (_filter.sort) {
      1 => a.sats.compareTo(b.sats),
      2 => a.depth.compareTo(b.depth),
      3 => b.depth.compareTo(a.depth),
      _ => b.sats.compareTo(a.sats),
    };
    if (primary != 0) return primary;
    final amount = b.sats.compareTo(a.sats);
    return amount == 0 ? a.id.compareTo(b.id) : amount;
  }

  void _leaveSelection() => _update(() {
    _selecting = false;
    _selected.clear();
  });

  void _setFrozen(
    BuildContext context,
    Set<String> ids, {
    required bool freeze,
    required bool exitSelection,
  }) {
    if (ids.isEmpty) return;
    _update(() {
      if (freeze) {
        _frozen.addAll(ids);
      } else {
        _frozen.removeAll(ids);
      }
      if (exitSelection) {
        _selected.clear();
        _selecting = false;
      }
    });
    final count = ids.length;
    final subject = count == 1 ? '1 coin' : '$count coins';
    CoinsPage.showFreezeResult(
      context,
      message: freeze
          ? '$subject frozen · excluded from spending'
          : '$subject unfrozen',
      frozen: freeze,
      actionLabel: !freeze || !exitSelection ? 'Undo' : null,
      onAction: !freeze || !exitSelection
          ? () => _update(() {
              if (freeze) {
                _frozen.removeAll(ids);
              } else {
                _frozen.addAll(ids);
              }
            })
          : null,
    );
  }

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: widget.entry,
    builder: (context) => ValueListenableBuilder(
      valueListenable: _changes,
      builder: (context, _, _) => _page(context),
    ),
  );

  Widget _page(BuildContext context) {
    final coins = GoRouterState.of(context).extra == 'atlas-cold'
        ? _coldCoins
        : _walletCoins;
    final visible = _visible(coins).toList()..sort(_compare);
    final total = coins.fold(0, (sum, coin) => sum + coin.sats);
    final frozen = coins
        .where((coin) => _frozen.contains(coin.id))
        .fold(0, (sum, coin) => sum + coin.sats);
    final selected = coins.where((coin) => _selected.contains(coin.id));
    final selectedUnfrozen = selected.where(
      (coin) => !_frozen.contains(coin.id),
    );
    final selectedFrozen = selected.where((coin) => _frozen.contains(coin.id));
    final selectedSat = selected.fold(0, (sum, coin) => sum + coin.sats);
    final selectedCount = '${_selected.length} selected';
    final canFreeze = selectedUnfrozen.isNotEmpty;
    final canUnfreeze = selectedFrozen.isNotEmpty;
    final filter = _filter;
    final chips = <CoinFilterChipData>[
      if (filter.keychain != 0)
        (
          label: _keychains[filter.keychain],
          onRemove: () => _apply((
            sort: filter.sort,
            keychain: 0,
            frozen: filter.frozen,
            labels: filter.labels,
          )),
        ),
      if (filter.frozen != 0)
        (
          label: _frozenStates[filter.frozen],
          onRemove: () => _apply((
            sort: filter.sort,
            keychain: filter.keychain,
            frozen: 0,
            labels: filter.labels,
          )),
        ),
      for (final label in filter.labels)
        (
          label: label,
          onRemove: () => _apply((
            sort: filter.sort,
            keychain: filter.keychain,
            frozen: filter.frozen,
            labels: {...filter.labels}..remove(label),
          )),
        ),
    ];

    return CoinsPage(
      status: visible.isEmpty ? .filteredEmpty : .ready,
      copy: (
        title: 'Coins',
        sortFilter: 'Sort & Filter',
        resultCount: chips.isNotEmpty
            ? '${visible.length} of ${coins.length} shown'
            : coins.length == 1
            ? '1 unspent output'
            : '${coins.length} unspent outputs',
        clearAll: 'Clear all',
        selectedCount: selectedCount,
        selectAll: 'Select all',
        selectCoin: 'Select coins',
        closeSelection: 'Close',
        emptyTitle: 'No coins yet',
        emptyBody: 'Coins will appear here once you receive bitcoin.',
        filteredEmptyTitle: 'No coins match',
        clearFilters: 'Clear filters',
        error: 'Something went wrong. Please try again.',
        retry: 'Retry',
        swipeHint: 'Swipe a coin to freeze · long-press to select',
        freeze: 'Freeze',
        unfreeze: 'Unfreeze',
        frozen: 'Frozen',
      ),
      summary: (
        totalLabel: coins.length == 1 ? '1 coin' : '${coins.length} coins',
        total: FormatAmount.sats(total),
        fiat: CoinsFiatLine(
          fiat: demoWalletQuote(total, 'USD'),
          summary: true,
          hidden: false,
        ),
        frozenLabel: 'Frozen',
        frozen: frozen == 0 ? '—' : FormatAmount.sats(frozen),
        frozenSubtitle: frozen == 0
            ? 'None frozen'
            : '${FormatAmount.sats(total - frozen)} spendable',
        hasFrozen: frozen > 0,
      ),
      selection: !_selecting || _selected.isEmpty
          ? null
          : (
              summary: '$selectedCount · ${FormatAmount.sats(selectedSat)}',
              send: 'Send',
              sweep: 'Sweep',
              freeze: 'Freeze',
              unfreeze: 'Unfreeze',
              canSpend: canFreeze && !canUnfreeze,
              canFreeze: canFreeze,
              canUnfreeze: canUnfreeze,
            ),
      coins: [
        for (final coin in visible)
          (
            id: coin.id,
            amountSat: BigInt.from(coin.sats),
            amountText: FormatAmount.sats(coin.sats),
            fiat: CoinsFiatLine(
              fiat: demoWalletQuote(coin.sats, 'USD'),
              summary: false,
              hidden: false,
            ),
            address: coin.address,
            labels: [coin.label],
            keychainLabel: coin.isReceive ? 'Receive' : 'Change',
            isReceive: coin.isReceive,
            confirmations: coin.depth,
            isPending: coin.depth == 0,
            status: coin.depth == 0 ? 'Pending' : '${coin.depth} confs',
            isFrozen: _frozen.contains(coin.id),
            selected: _selected.contains(coin.id),
          ),
      ],
      activeFilterCount:
          (filter.keychain != 0 ? 1 : 0) +
          (filter.frozen != 0 ? 1 : 0) +
          (filter.labels.isEmpty ? 0 : 1),
      activeFilters: chips,
      selecting: _selecting,
      onBack: () => AtlasLink.back(context, fallbackEntryId: 'home-wallet'),
      onSortFilter: () => _showSortFilter(context, coins),
      onClearFilters: _clearFilters,
      onExitSelect: _leaveSelection,
      onSelectAll: () => _update(() {
        _selected.addAll(
          visible
              .where((coin) => !_frozen.contains(coin.id))
              .map((coin) => coin.id),
        );
      }),
      onSend: () => AtlasLink.open(context, 'send-payment'),
      onSweep: () => AtlasLink.open(context, 'send-payment'),
      onFreeze: () =>
          _confirmFreeze(context, selectedUnfrozen.toList(), total - frozen),
      onUnfreeze: () => _setFrozen(
        context,
        selectedFrozen.map((coin) => coin.id).toSet(),
        freeze: false,
        exitSelection: true,
      ),
      onSelect: (id) => _update(() {
        _selecting = true;
        _selected.add(id);
      }),
      onToggle: (id) => _update(() {
        if (!_selected.remove(id)) _selected.add(id);
      }),
      onCoinFreezeToggle: (context, id) => _setFrozen(
        context,
        {id},
        freeze: !_frozen.contains(id),
        exitSelection: false,
      ),
      onAddressCopied: (context) => CoinsPage.showAddressCopied(
        context,
        message: 'Address copied to clipboard',
      ),
      onRefresh: simulateAtlasRefresh,
    );
  }

  Future<void> _confirmFreeze(
    BuildContext context,
    List<_Coin> selected,
    int spendable,
  ) async {
    if (selected.isEmpty) return;
    final count = selected.length;
    final selectedSat = selected.fold(0, (sum, coin) => sum + coin.sats);
    await FreezeConfirmDialog.show(
      context,
      builder: (dialogContext) => FreezeConfirmDialog(
        title: count == 1 ? 'Freeze 1 coin?' : 'Freeze $count coins?',
        body: 'Frozen coins stay in your wallet but are excluded from spending until you unfreeze them.',
        warning: selectedSat >= spendable
            ? 'Freezing these coins will leave you with no spendable balance.'
            : null,
        cancelLabel: 'Cancel',
        confirmLabel: 'Freeze',
        onCancel: () => Navigator.of(dialogContext).pop(),
        onConfirm: () {
          Navigator.of(dialogContext).pop();
          if (context.mounted) {
            _setFrozen(
              context,
              selected.map((coin) => coin.id).toSet(),
              freeze: true,
              exitSelection: true,
            );
          }
        },
      ),
    );
  }

  Future<void> _showSortFilter(BuildContext context, List<_Coin> coins) =>
      CoinsSortFilterPanel.show(
        context,
        child: CoinsSortFilterPanel(
          copy: const (
            title: 'Sort & Filter',
            sorts: [
              'Amount: High to Low',
              'Amount: Low to High',
              'Date: Newest',
              'Date: Oldest',
            ],
            keychain: 'Keychain',
            keychains: _keychains,
            frozen: 'Frozen status',
            frozenStates: _frozenStates,
            labels: 'Labels',
            reset: 'Reset',
            apply: 'Apply',
          ),
          selection: _filter,
          allLabels: {for (final coin in coins) coin.label},
          showKeychain: true,
          onApply: (choice) {
            _apply(choice);
            context.pop();
          },
          onReset: () {
            _clearFilters();
            context.pop();
          },
        ),
      );
}
