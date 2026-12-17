import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/atlas_wallet_session.dart';
import 'package:atlas/frames/send_demo.dart'
    show openDemoSend, demoSendOutpoint;
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/pages/atlas_refresh_delay.dart';
import 'package:atlas/frames/wallet_demo.dart';
import 'package:bull_ui/pages.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart'
    show ConvertAmount, FormatAmount, SendRouteArgs;

class CoinsFrame extends StatefulWidget {
  const CoinsFrame({required this.entry, super.key});

  final AtlasEntry entry;

  @override
  State<CoinsFrame> createState() => _CoinsFrameState();
}

class _CoinsFrameState extends State<CoinsFrame> {
  static const _keychains = ['All', 'Receive', 'Change'];
  static const _frozenStates = ['All', 'Unfrozen', 'Frozen'];
  final _changes = ValueNotifier(0);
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

  Iterable<DemoCoin> _visible(
    List<DemoCoin> coins,
    bool Function(String) isFrozen,
  ) => coins.where((coin) {
    final chain = _filter.keychain;
    final frozen = _filter.frozen;
    return (chain == 0 || (chain == 1) == coin.isReceive) &&
        (frozen == 0 || (frozen == 2) == isFrozen(coin.id)) &&
        (_filter.labels.isEmpty || _filter.labels.contains(coin.label));
  });

  int _compare(DemoCoin a, DemoCoin b, bool Function(String) isFrozen) {
    final aFrozen = isFrozen(a.id);
    final bFrozen = isFrozen(b.id);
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
    final session = AtlasWalletScope.of(context);
    final walletId = _walletId(context);
    session.setFrozen(walletId, ids, frozen: freeze);
    if (exitSelection) _leaveSelection();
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
          ? () => session.setFrozen(walletId, ids, frozen: !freeze)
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

  String _walletId(BuildContext context) {
    final wallet = GoRouterState.of(context).extra;
    return wallet is String ? wallet : demoBitcoinWalletId;
  }

  Widget _page(BuildContext context) {
    final session = AtlasWalletScope.of(context);
    final walletId = _walletId(context);
    final coins = demoCoins[walletId] ?? const <DemoCoin>[];
    bool isFrozen(String id) => session.isFrozen(walletId, id);
    String format(int sats) => session.hideAmounts
        ? '••••'
        : session.unit == .btc
        ? FormatAmount.btc(ConvertAmount.satsToBtc(sats))
        : FormatAmount.sats(sats);
    final visible = _visible(coins, isFrozen).toList()
      ..sort((a, b) => _compare(a, b, isFrozen));
    final total = coins.fold(0, (sum, coin) => sum + coin.sats);
    final frozen = coins
        .where((coin) => isFrozen(coin.id))
        .fold(0, (sum, coin) => sum + coin.sats);
    final selected = coins.where((coin) => _selected.contains(coin.id));
    final selectedUnfrozen = selected.where((coin) => !isFrozen(coin.id));
    final outpoints = selectedUnfrozen.map(demoSendOutpoint).toSet();
    final wallet = demoWallet(walletId);
    final selectedFrozen = selected.where((coin) => isFrozen(coin.id));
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
        total: format(total),
        fiat: session.hideAmounts
            ? null
            : CoinsFiatLine(
                fiat: demoWalletQuote(total, session.currency),
                summary: true,
                hidden: session.hideAmounts,
              ),
        frozenLabel: 'Frozen',
        frozen: frozen == 0 ? '—' : format(frozen),
        frozenSubtitle: frozen == 0
            ? 'None frozen'
            : '${format(total - frozen)} spendable',
        hasFrozen: frozen > 0,
      ),
      selection: !_selecting || _selected.isEmpty
          ? null
          : (
              summary: '$selectedCount · ${format(selectedSat)}',
              send: 'Send',
              sweep: 'Sweep',
              freeze: 'Freeze',
              unfreeze: 'Unfreeze',
              canSpend:
                  wallet != null &&
                  !wallet.watchOnly &&
                  canFreeze &&
                  !canUnfreeze,
              canFreeze: canFreeze,
              canUnfreeze: canUnfreeze,
            ),
      coins: [
        for (final coin in visible)
          (
            id: coin.id,
            amountSat: BigInt.from(coin.sats),
            amountText: session.hideAmounts ? '••••••' : format(coin.sats),
            fiat: CoinsFiatLine(
              fiat: demoWalletQuote(coin.sats, session.currency),
              summary: false,
              hidden: session.hideAmounts,
            ),
            address: coin.address,
            labels: [coin.label],
            keychainLabel: coin.isReceive ? 'Receive' : 'Change',
            isReceive: coin.isReceive,
            confirmations: coin.depth,
            isPending: coin.depth == 0,
            status: coin.depth == 0 ? 'Pending' : '${coin.depth} confs',
            isFrozen: isFrozen(coin.id),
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
        _selected
          ..clear()
          ..addAll(
            visible.where((coin) => !isFrozen(coin.id)).map((coin) => coin.id),
          );
      }),
      onSend: () {
        if (wallet == null || wallet.watchOnly || outpoints.isEmpty) return;
        openDemoSend(
          context,
          SendRouteArgs.selected(wallet: wallet, outpoints: outpoints),
        );
      },
      onSweep: () {
        if (wallet == null || wallet.watchOnly || outpoints.isEmpty) return;
        openDemoSend(
          context,
          SendRouteArgs.sweep(wallet: wallet, outpoints: outpoints),
        );
      },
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
        freeze: !isFrozen(id),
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
    List<DemoCoin> selected,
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

  Future<void> _showSortFilter(BuildContext context, List<DemoCoin> coins) =>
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
