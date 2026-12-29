import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_fixture_variants.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/atlas_wallet_session.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/pages/atlas_refresh_delay.dart';
import 'package:atlas/frames/wallet_demo.dart';
import 'package:coins_pages/coins_pages.dart';
import 'package:go_router/go_router.dart';
import 'package:label_editor_pages/label_editor_pages.dart'
    show LabelsManageSheet;
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart' show SendRouteArgs;

class CoinsFrame extends StatelessWidget {
  const CoinsFrame({required this.entry, super.key});

  final AtlasEntry entry;

  @override
  Widget build(BuildContext context) =>
      AtlasNavigableFrame(entry: entry, builder: _page);

  Widget _page(BuildContext context) {
    final session = AtlasWalletScope.of(context);
    final extra = GoRouterState.of(context).extra;
    final walletId = extra is String ? extra : demoBitcoinWalletId;
    final wallet = demoWallet(walletId);
    final variantId = AtlasFixtureVariants.of(
      context,
      entry.id,
      fallback: 'ready',
    );
    final variant = coinsVariantOf(variantId);
    if (variant == null) {
      throw StateError('The Coins variant "$variantId" is not registered.');
    }
    final status = variant.status;
    final choice = variant.choice;
    final coins = status == CoinsFixtureStatus.list
        ? demoCoins[walletId] ?? const <DemoCoin>[]
        : const <DemoCoin>[];
    bool isFrozen(String id) => session.isFrozen(walletId, id);
    void go(Set<String> picked, CoinsSortFilterChoice next) =>
        AtlasFixtureVariants.select(
          context,
          entry.id,
          coinsVariantId(picked, next),
        );
    final visible = coinsFixtureRows(coins, choice, isFrozen);
    final picked = {
      for (final coin in coins)
        if (variant.picked.contains(coin.id)) coin.id,
    };
    final selected = coins.where((coin) => picked.contains(coin.id)).toList();
    final selectedFrozen = selected.where((coin) => isFrozen(coin.id)).toList();
    final selectedUnfrozen = selected
        .where((coin) => !isFrozen(coin.id))
        .toList();
    final canSpend = selectedUnfrozen.isNotEmpty && selectedFrozen.isEmpty;
    final outpoints = {for (final coin in selected) coin.outpoint};
    final frozenIds = {
      for (final coin in coins)
        if (isFrozen(coin.id)) coin.id,
    };
    final unselected = coins.where(
      (coin) => !isFrozen(coin.id) && !picked.contains(coin.id),
    );
    CoinsSortFilterChoice without({
      bool keychain = false,
      bool frozen = false,
      String? label,
      bool labels = false,
    }) => (
      sort: choice.sort,
      keychain: keychain ? 0 : choice.keychain,
      frozen: frozen ? 0 : choice.frozen,
      labels: labels
          ? const <String>{}
          : {...choice.labels}.difference({?label}),
    );

    final filters = <CoinFilterChipData>[
      if (choice.keychain != 0)
        (
          facet: choice.keychain == 1
              ? CoinsFilterFacet.receive
              : CoinsFilterFacet.change,
          label: null,
          onRemove: () => go(picked, without(keychain: true)),
        ),
      if (choice.frozen != 0)
        (
          facet: choice.frozen == 1
              ? CoinsFilterFacet.unfrozen
              : CoinsFilterFacet.frozen,
          label: null,
          onRemove: () => go(picked, without(frozen: true)),
        ),
      for (final label in choice.labels)
        (
          facet: CoinsFilterFacet.label,
          label: label,
          onRemove: () => go(picked, without(label: label)),
        ),
    ];

    void toggle(String id) => go(
      picked.contains(id) ? picked.difference({id}) : {...picked, id},
      choice,
    );

    return CoinsPage(
      status: switch (status) {
        CoinsFixtureStatus.loading => CoinsPageStatus.loading,
        CoinsFixtureStatus.error => CoinsPageStatus.error,
        _
            when demoCoins[walletId]?.isNotEmpty != true ||
                status == CoinsFixtureStatus.empty =>
          CoinsPageStatus.empty,
        _ when visible.isEmpty => CoinsPageStatus.filteredEmpty,
        _ => CoinsPageStatus.ready,
      },
      error: CoinsPageError.unexpected,
      amountDisplay: (unit: session.unit, hideAmounts: session.hideAmounts),
      fiat: (
        currency: session.currency,
        rate: demoWalletPrice(session.currency),
      ),
      summary: status == CoinsFixtureStatus.loading
          ? null
          : (
              coinCount: coins.length,
              totalSat: coinsSubtotal([for (final coin in coins) coin.id]),
              frozenSat: coinsSubtotal(frozenIds),
              hasFrozen: frozenIds.isNotEmpty,
            ),
      selection: visible.isEmpty
          ? null
          : (
              canLabel: selected.isNotEmpty,
              canSpend: canSpend,
              canFreeze: selectedUnfrozen.isNotEmpty,
              canUnfreeze:
                  selectedFrozen.isNotEmpty && selectedUnfrozen.isEmpty,
            ),
      coins: [
        for (final coin in visible)
          (
            id: coin.id,
            amountSat: BigInt.from(coin.sats),
            address: coin.address,
            labels: [coin.label],
            keychain: coin.isReceive
                ? CoinKeychain.receive
                : CoinKeychain.change,
            isLiquid: walletId == demoLiquidWalletId,
            confirmations: coin.depth,
            isConfirmed: coin.depth != 0,
            isFrozen: isFrozen(coin.id),
            selected: picked.contains(coin.id),
          ),
      ],
      selectedCount: picked.length,
      visibleCount: visible.length,
      totalCount: coins.length,
      activeFilterCount: filters.length,
      activeFilters: filters,
      selecting: picked.isNotEmpty,
      onBack: () => AtlasLink.back(context, fallbackEntryId: 'home-wallet'),
      onSortFilter: () => CoinsSortFilterSheet.show(
        context,
        selection: choice,
        allLabels: {for (final coin in coins) coin.label},
        showKeychain: walletId != demoLiquidWalletId,
        onChanged: (next) => go(picked, next),
      ),
      onClearFilters: () =>
          go(picked, without(keychain: true, frozen: true, labels: true)),
      onExitSelect: () => go(const {}, choice),
      onSelectAll: () => go({
        for (final coin in visible)
          if (!isFrozen(coin.id)) coin.id,
      }, choice),
      onSend: () {
        if (wallet == null || !canSpend) return;
        AtlasLink.follow(
          context,
          AtlasNavigationAction.openSelectedSend,
          extra: SendRouteArgs.selected(wallet: wallet, outpoints: outpoints),
        );
      },
      onSweep: () {
        if (wallet == null || !canSpend) return;
        AtlasLink.follow(
          context,
          AtlasNavigationAction.openSweep,
          extra: SendRouteArgs.sweep(wallet: wallet, outpoints: outpoints),
        );
      },
      onFreeze: () {
        if (selectedUnfrozen.isEmpty) return;
        final ids = {for (final coin in selectedUnfrozen) coin.id};
        FreezeConfirmDialog.show(
          context,
          builder: (dialogContext) => FreezeConfirmDialog(
            count: ids.length,
            leavesNothingSpendable: unselected.isEmpty,
            onCancel: () => Navigator.of(dialogContext).pop(),
            onConfirm: () {
              Navigator.of(dialogContext).pop();
              if (!context.mounted) return;
              session.setFrozen(walletId, ids, frozen: true);
              go(const {}, choice);
              CoinsPage.showFrozen(context, count: ids.length);
            },
          ),
        );
      },
      onLabel: () => LabelsManageSheet.show(
        context,
        labels: {for (final coin in selected) coin.label}.length == 1
            ? [selected.first.label]
            : const [],
        onAdd: (_) async => true,
        onRemove: (_) async => true,
      ),
      onSelect: toggle,
      onToggle: toggle,
      onUnfreeze: () {
        final ids = {for (final coin in selectedFrozen) coin.id};
        if (ids.isEmpty) return;
        session.setFrozen(walletId, ids, frozen: false);
        go(const {}, choice);
        CoinsPage.showUnfrozen(
          context,
          count: ids.length,
          onUndo: () => session.setFrozen(walletId, ids, frozen: true),
        );
      },
      onAddressCopied: CoinsPage.showAddressCopied,
      onRefresh: simulateAtlasRefresh,
    );
  }
}

/// What a variant of the Coins list shows: the list, or one of its states.
enum CoinsFixtureStatus { list, empty, loading, error }

/// A variant of the Coins list: the coins ticked and the Sort & Filter choice.
///
/// Every combination is a registered variant of its own, so the list keeps what
/// the reviewer did: ticking a coin keeps the sort and the filters, and a
/// filter keeps the ticked coins. Frozen coins are not part of a variant: they
/// live in the wallet session, as the app keeps them in the wallet.
typedef CoinsVariant = ({
  CoinsFixtureStatus status,
  Set<String> picked,
  CoinsSortFilterChoice choice,
});

/// The prefix of a variant that is a combination; `ready`, `empty`, `loading`
/// and `error` are named.
const coinsVariantPrefix = 'coins:';

const _states = {
  'empty': CoinsFixtureStatus.empty,
  'loading': CoinsFixtureStatus.loading,
  'error': CoinsFixtureStatus.error,
};

const _sorts = {'1': 1, '2': 2, '3': 3};
const _keychains = {'1': 1, '2': 2};

/// The Sort & Filter choice that changes nothing.
const coinsPlainChoice = (sort: 0, keychain: 0, frozen: 0, labels: <String>{});

/// The variant of [picked] coins listed under [choice], in the one spelling
/// that stands for that combination.
String coinsVariantId(Set<String> picked, CoinsSortFilterChoice choice) {
  final parts = [
    if (picked.isNotEmpty) 'pick=${(picked.toList()..sort()).join('+')}',
    if (choice.sort != 0) 'sort=${choice.sort}',
    if (choice.keychain != 0) 'keychain=${choice.keychain}',
    if (choice.frozen != 0) 'frozen=${choice.frozen}',
    if (choice.labels.isNotEmpty)
      'labels=${(choice.labels.toList()..sort()).join('+')}',
  ];
  return parts.isEmpty ? 'ready' : '$coinsVariantPrefix${parts.join(';')}';
}

/// The variant [id] stands for, or null when it is not a registered one: an
/// unknown coin or label, a value out of range, or a spelling that is not the
/// canonical one.
CoinsVariant? coinsVariantOf(String id) {
  final state = _states[id];
  if (state != null) {
    return (status: state, picked: const {}, choice: coinsPlainChoice);
  }
  if (id == 'ready') {
    return (
      status: CoinsFixtureStatus.list,
      picked: const {},
      choice: coinsPlainChoice,
    );
  }
  if (!id.startsWith(coinsVariantPrefix)) return null;
  var picked = <String>{};
  var sort = 0;
  var keychain = 0;
  var frozen = 0;
  var labels = <String>{};
  for (final part in id.substring(coinsVariantPrefix.length).split(';')) {
    final pair = part.split('=');
    if (pair.length != 2) return null;
    final values = pair[1].split('+');
    switch (pair[0]) {
      case 'pick':
        picked = values.toSet();
      case 'sort':
        sort = _sorts[pair[1]] ?? 0;
      case 'keychain':
        keychain = _keychains[pair[1]] ?? 0;
      case 'frozen':
        frozen = _keychains[pair[1]] ?? 0;
      case 'labels':
        labels = values.toSet();
      default:
        return null;
    }
  }
  final known = {
    for (final coins in demoCoins.values)
      for (final coin in coins) coin.id: coin.label,
  };
  final choice = (
    sort: sort,
    keychain: keychain,
    frozen: frozen,
    labels: labels,
  );
  if (!picked.every(known.containsKey) ||
      !labels.every(known.values.contains) ||
      coinsVariantId(picked, choice) != id) {
    return null;
  }
  return (status: CoinsFixtureStatus.list, picked: picked, choice: choice);
}

/// What the viewer calls a combination that has no name of its own.
String coinsVariantLabel(String id) =>
    'Coins ${id.substring(coinsVariantPrefix.length).replaceAll(';', ' · ')}';

/// The [coins] the [choice] lists: frozen last, then in the order it names.
List<DemoCoin> coinsFixtureRows(
  List<DemoCoin> coins,
  CoinsSortFilterChoice choice,
  bool Function(String) isFrozen,
) {
  final rows = [
    for (final coin in coins)
      if ((choice.keychain == 0 || (choice.keychain == 1) == coin.isReceive) &&
          (choice.frozen == 0 || (choice.frozen == 2) == isFrozen(coin.id)) &&
          (choice.labels.isEmpty || choice.labels.contains(coin.label)))
        coin,
  ];
  int compare(DemoCoin a, DemoCoin b) {
    final aFrozen = isFrozen(a.id);
    final bFrozen = isFrozen(b.id);
    if (aFrozen != bFrozen) return aFrozen ? 1 : -1;
    final primary = switch (choice.sort) {
      1 => a.sats.compareTo(b.sats),
      2 => a.depth.compareTo(b.depth),
      3 => b.depth.compareTo(a.depth),
      _ => b.sats.compareTo(a.sats),
    };
    if (primary != 0) return primary;
    final amount = b.sats.compareTo(a.sats);
    return amount == 0 ? a.id.compareTo(b.id) : amount;
  }

  return rows..sort(compare);
}

// Every set of coins of a wallet summed by hand, keyed by its ids in order, so
// the frame stays free of arithmetic; a test sums the coins and compares.
const _subtotals = <String, int>{
  'sample-change': 52000,
  'sample-reserve': 18000,
  'sample-savings': 1178000,
  'sample-change+sample-reserve': 70000,
  'sample-change+sample-savings': 1230000,
  'sample-reserve+sample-savings': 1196000,
  'sample-change+sample-reserve+sample-savings': 1248000,
  'sample-cold': 42000,
  'sample-liquid': 375000,
  'sample-imported': 125000,
  'sample-imported-change': 21000,
  'sample-imported+sample-imported-change': 146000,
};

/// The sats of the coins [ids] name; zero when none.
BigInt coinsSubtotal(Iterable<String> ids) =>
    BigInt.from(_subtotals[(ids.toList()..sort()).join('+')] ?? 0);
