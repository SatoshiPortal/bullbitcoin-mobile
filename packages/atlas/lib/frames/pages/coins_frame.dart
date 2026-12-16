import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/pages/atlas_refresh_delay.dart';
import 'package:bull_ui/pages.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:primitives/primitives.dart' show FormatAmount;

class CoinsFrame extends StatelessWidget {
  final AtlasEntry entry;

  const CoinsFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) =>
      AtlasNavigableFrame(entry: entry, builder: (_) => const _CoinsFixture());
}

class _CoinsFixture extends StatefulWidget {
  const _CoinsFixture();

  @override
  State<_CoinsFixture> createState() => _CoinsFixtureState();
}

class _CoinsFixtureState extends State<_CoinsFixture> {
  static const _coins = [
    (
      id: 'sample-savings',
      sats: 125000,
      address: 'bc1qdemonstrationsavings0001',
      label: 'Savings',
      depth: 12,
      isReceive: true,
    ),
    (
      id: 'sample-change',
      sats: 52000,
      address: 'bc1qdemonstrationchange0002',
      label: 'Change',
      depth: 0,
      isReceive: false,
    ),
    (
      id: 'sample-reserve',
      sats: 18000,
      address: 'bc1qdemonstrationreserve0003',
      label: 'Reserve',
      depth: 6,
      isReceive: true,
    ),
  ];
  final _frozen = {'sample-reserve'};
  final _selected = <String>{};
  bool _selecting = false;
  bool _onlyFrozen = false;

  void _toggle(Set<String> ids, String id) => setState(() {
    if (!ids.remove(id)) ids.add(id);
  });

  void _setFrozen(bool frozen) => setState(() {
    if (frozen) {
      _frozen.addAll(_selected);
    } else {
      _frozen.removeAll(_selected);
    }
    _selected.clear();
    _selecting = false;
  });

  void _filter() => setState(() => _onlyFrozen = !_onlyFrozen);

  @override
  Widget build(BuildContext context) {
    final visible = _coins
        .where((coin) => !_onlyFrozen || _frozen.contains(coin.id))
        .toList();
    final total = _coins.fold(0, (sum, coin) => sum + coin.sats);
    final frozen = _coins
        .where((coin) => _frozen.contains(coin.id))
        .fold(0, (sum, coin) => sum + coin.sats);
    final selected = _coins
        .where((coin) => _selected.contains(coin.id))
        .fold(0, (sum, coin) => sum + coin.sats);
    final selectedCount = '${_selected.length} selected';
    final canFreeze = _selected.any((id) => !_frozen.contains(id));
    final canUnfreeze = _selected.any(_frozen.contains);

    return CoinsPage(
      status: visible.isEmpty ? .filteredEmpty : .ready,
      copy: (
        title: 'Coins',
        sortFilter: 'Sort & Filter',
        resultCount: _onlyFrozen
            ? '${visible.length} shown of ${_coins.length}'
            : '${_coins.length} unspent outputs',
        clearAll: 'Clear all',
        selectedCount: selectedCount,
        selectAll: 'Select all',
        selectCoin: 'Select coins',
        closeSelection: 'Close',
        emptyTitle: 'No coins yet',
        emptyBody: 'Coins will appear here once you receive bitcoin.',
        filteredEmptyTitle: 'No coins match your filters',
        clearFilters: 'Clear filters',
        error: 'Could not load coins',
        retry: 'Retry',
        swipeHint: 'Swipe a coin to freeze · long-press to select',
        freeze: 'Freeze',
        unfreeze: 'Unfreeze',
        frozen: 'Frozen',
      ),
      summary: (
        totalLabel: '${_coins.length} coins',
        total: FormatAmount.sats(total),
        fiat: null,
        frozenLabel: 'Frozen',
        frozen: frozen == 0 ? '—' : FormatAmount.sats(frozen),
        frozenSubtitle: frozen == 0
            ? 'None frozen'
            : '${FormatAmount.sats(total - frozen)} spendable',
        hasFrozen: frozen > 0,
      ),
      selection: _selected.isEmpty
          ? null
          : (
              summary: '$selectedCount · ${FormatAmount.sats(selected)}',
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
            fiat: null,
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
      activeFilterCount: _onlyFrozen ? 1 : 0,
      activeFilters: [if (_onlyFrozen) (label: 'Frozen', onRemove: _filter)],
      selecting: _selecting,
      onBack: () {
        if (GoRouter.of(context).canPop()) {
          AtlasLink.back(context);
        } else {
          AtlasLink.open(context, 'home-wallet');
        }
      },
      // The frame demonstrates the applied-filter state without importing the
      // feature's domain-aware sheet.
      onSortFilter: _filter,
      onClearFilters: _filter,
      onExitSelect: () => setState(() {
        _selecting = false;
        _selected.clear();
      }),
      onSelectAll: () => setState(() {
        _selected.addAll(
          visible
              .where((coin) => !_frozen.contains(coin.id))
              .map((coin) => coin.id),
        );
      }),
      onSend: () => AtlasLink.open(context, 'send-payment'),
      onSweep: () => AtlasLink.open(context, 'send-payment'),
      onFreeze: () => BullDialog.show<void>(
        context: context,
        builder: (context) => FreezeConfirmDialog(
          title: 'Freeze selected coins?',
          body: 'Frozen coins are excluded from spending.',
          warning: selected >= total - frozen
              ? 'No spendable coins will be left.'
              : null,
          cancelLabel: 'Cancel',
          confirmLabel: 'Freeze',
          onCancel: context.pop,
          onConfirm: () {
            context.pop();
            _setFrozen(true);
          },
        ),
      ),
      onUnfreeze: () => _setFrozen(false),
      onSelect: (id) => setState(() {
        _selecting = true;
        _selected.add(id);
      }),
      onToggle: (id) => _toggle(_selected, id),
      onCoinFreezeToggle: (_, id) => _toggle(_frozen, id),
      // There is no coin-detail route in the app. The closest manifest entry
      // shows the originating transaction and is currently unframed.
      onOpenCoin: (id) => AtlasLink.open(
        context,
        'activity-transaction',
        pathParameters: {'txId': id},
      ),
      onAddressCopied: (context) =>
          BullSnackBar.show(context, message: 'Address copied'),
      onRefresh: simulateAtlasRefresh,
    );
  }
}
