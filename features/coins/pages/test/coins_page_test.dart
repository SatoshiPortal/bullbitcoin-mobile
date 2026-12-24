import 'package:coins_pages/coins_pages.dart'
    show
        CoinFilterChipData,
        CoinRowData,
        CoinsPage,
        CoinsPageCopy,
        CoinsPageStatus,
        CoinsSummaryData,
        FreezeConfirmDialog;
import 'package:bull_ui/testing.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart'
    show Brightness, MaterialApp, Size, Text, ThemeData;

void main() {
  testWidgets('freeze confirmation announces its title and button names', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      MaterialApp(
        theme: testBullThemeData(Brightness.light),
        localizationsDelegates: bullUiLocalizationsDelegates,
        supportedLocales: BullUiLocalizations.supportedLocales,
        home: BullScaffold(
          body: FreezeConfirmDialog(
            title: 'Freeze 1 coin?',
            body: 'Frozen coins are excluded from spending.',
            warning: null,
            cancelLabel: 'Cancel',
            confirmLabel: 'Freeze',
            onCancel: () {},
            onConfirm: () {},
          ),
        ),
      ),
    );

    expect(
      tester.getSemantics(find.bySemanticsLabel('Freeze 1 coin?')),
      matchesSemantics(
        label: 'Freeze 1 coin?',
        namesRoute: true,
        isHeader: true,
      ),
    );
    expect(find.semantics.byLabel('Cancel'), findsOne);
    expect(find.semantics.byLabel('Freeze'), findsOne);
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    handle.dispose();
  });

  testWidgets('coin rows and their alternatives are independently named', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final toggled = <String>[];
    var exits = 0;
    var selectAlls = 0;
    var refreshes = 0;

    Future<void> mount({required bool selecting}) => _mountCoins(
      tester,
      status: .ready,
      selecting: selecting,
      onExitSelect: () => exits++,
      onSelectAll: () => selectAlls++,
      onToggle: toggled.add,
      onRefresh: () async {
        refreshes++;
      },
    );

    await mount(selecting: false);
    await tester.pumpAndSettle();
    expect(
      tester.getSemantics(find.bySemanticsLabel('Coins')),
      matchesSemantics(label: 'Coins', isHeader: true),
    );
    expect(find.byTooltip('Back'), findsOneWidget);
    expect(find.byTooltip('Sort & Filter'), findsOneWidget);

    const firstLabel = '1,000 sats, first address, 2 confs';
    const secondLabel = '1,000 sats, second address, 2 confs, Frozen';
    final first = find.semantics.byLabel(firstLabel);
    final second = find.semantics.byLabel(secondLabel);
    expect(first, findsOne);
    expect(second, findsOne);
    expect(find.semantics.byLabel('Copy first address'), findsOne);
    expect(find.semantics.byLabel('Copy second address'), findsOne);
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));

    void performAction(FinderBase<SemanticsNode> node, String label) {
      tester.semantics.performAction(
        node,
        SemanticsAction.customAction,
        args: CustomSemanticsAction.getIdentifier(
          CustomSemanticsAction(label: label),
        ),
      );
    }

    // Every row, a frozen one included, is ticked by a tap: there is no
    // swipe, the bar below offers Freeze or Unfreeze.
    tester.semantics.tap(first);
    tester.semantics.tap(second);
    final refresh = CustomSemanticsAction.getIdentifier(
      const CustomSemanticsAction(label: 'Refresh'),
    );
    performAction(
      find.semantics.byPredicate(
        (node) =>
            node.getSemanticsData().customSemanticsActionIds?.contains(
              refresh,
            ) ??
            false,
      ),
      'Refresh',
    );
    await tester.pumpAndSettle();
    expect(toggled, ['first', 'second']);
    expect(refreshes, 1);
    toggled.clear();

    await mount(selecting: true);
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Close'), findsOneWidget);
    expect(find.bySemanticsLabel('Select all'), findsOneWidget);
    expect(
      tester.getSemantics(find.bySemanticsLabel(firstLabel)),
      matchesSemantics(
        label: firstLabel,
        hasCheckedState: true,
        isChecked: true,
        hasEnabledState: true,
        isEnabled: true,
        hasTapAction: true,
      ),
    );
    expect(
      tester.getSemantics(find.bySemanticsLabel(secondLabel)),
      matchesSemantics(
        label: secondLabel,
        hasCheckedState: true,
        isChecked: false,
        hasEnabledState: true,
        isEnabled: true,
        hasTapAction: true,
      ),
    );
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    tester.semantics.tap(second);
    tester.semantics.tap(find.semantics.byLabel('Select all'));
    tester.semantics.tap(find.semantics.byLabel('Close'));
    expect(toggled, ['second']);
    expect((selectAlls, exits), (1, 1));
    handle.dispose();
  });

  for (final (status, labels, action) in [
    (CoinsPageStatus.empty, [_copy.emptyTitle, _copy.emptyBody], null),
    (
      CoinsPageStatus.filteredEmpty,
      [_copy.filteredEmptyTitle, _copy.resultCount, _copy.clearFilters],
      _copy.clearFilters,
    ),
    (CoinsPageStatus.error, [_copy.error, _copy.retry], _copy.retry),
    (CoinsPageStatus.loading, <String>[], null),
  ]) {
    testWidgets('coins shows ${status.name} instead of coin rows', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      try {
        var clears = 0;
        var retries = 0;
        await _mountCoins(
          tester,
          status: status,
          activeFilters: status == .filteredEmpty
              ? [(label: 'Confirmed only', onRemove: () {})]
              : const [],
          onClearFilters: () => clears++,
          onRefresh: () async {
            retries++;
          },
        );

        // Loading animates continuously; don't wait for it to settle.
        await tester.pump();
        expect(find.byTooltip('Back'), findsOneWidget);
        expect(find.byType(BullRefreshIndicator), findsNothing);
        expect(find.text('first address'), findsNothing);
        expect(find.text('second address'), findsNothing);
        expect(
          find.byType(BullShimmerLine),
          status == .loading ? findsWidgets : findsNothing,
        );
        for (final label in labels) {
          expect(find.text(label), findsOneWidget);
        }
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        if (action != null) {
          final control = find.semantics.byLabel(action);
          expect(control, findsOne);
          tester.semantics.tap(control);
          await tester.pump();
        }
        expect(clears, status == .filteredEmpty ? 1 : 0);
        expect(retries, status == .error ? 1 : 0);
      } finally {
        handle.dispose();
      }
    });
  }

  testWidgets('coins shows summary totals and exposes filter actions', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    try {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final actions = <String>[];

      await _mountCoins(
        tester,
        status: .ready,
        summary: (
          totalLabel: '2 coins total',
          total: '2,000 sats',
          fiat: const Text('CA\$2.50'),
          frozenLabel: 'Frozen balance',
          frozen: '1,000 sats frozen',
          frozenSubtitle: '1,000 sats spendable',
          hasFrozen: true,
        ),
        activeFilters: [
          (label: 'Confirmed only', onRemove: () => actions.add('remove')),
        ],
        onSortFilter: () => actions.add('sort'),
        onClearFilters: () => actions.add('clear'),
      );
      await tester.pumpAndSettle();
      for (final label in [
        '2 COINS TOTAL',
        '2,000 sats',
        'CA\$2.50',
        'FROZEN BALANCE',
        '1,000 sats frozen',
        '1,000 sats spendable',
        _copy.resultCount,
      ]) {
        expect(find.text(label), findsOneWidget);
      }
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));

      final sort = find.byTooltip(_copy.sortFilter);
      expect(sort, findsOneWidget);
      await tester.tap(sort);
      for (final label in ['Confirmed only', _copy.clearAll]) {
        final control = find.semantics.byLabel(label);
        expect(control, findsOne);
        tester.semantics.tap(control);
      }
      expect(actions, ['sort', 'remove', 'clear']);
    } finally {
      handle.dispose();
    }
  });
}

const CoinsPageCopy _copy = (
  title: 'Coins',
  sortFilter: 'Sort & Filter',
  resultCount: '2 unspent outputs',
  clearAll: 'Clear all',
  selectedCount: '1 selected',
  selectAll: 'Select all',
  selectCoin: 'Select',
  closeSelection: 'Close',
  emptyTitle: 'No coins yet',
  emptyBody: 'Receive bitcoin to see coins.',
  filteredEmptyTitle: 'No coins match your filters',
  clearFilters: 'Clear filters',
  error: 'Could not load coins',
  retry: 'Retry',
  selectHint: 'Tap coins to select them, then choose an action',
  frozen: 'Frozen',
);

void _noop() {}
void _ignoreCoin(String _) {}
Future<void> _noopRefresh() async {}

Future<void> _mountCoins(
  WidgetTester tester, {
  required CoinsPageStatus status,
  bool selecting = false,
  CoinsSummaryData? summary,
  List<CoinFilterChipData> activeFilters = const [],
  VoidCallback onSortFilter = _noop,
  VoidCallback onClearFilters = _noop,
  VoidCallback onExitSelect = _noop,
  VoidCallback onSelectAll = _noop,
  ValueChanged<String> onSelect = _ignoreCoin,
  ValueChanged<String> onToggle = _ignoreCoin,
  Future<void> Function() onRefresh = _noopRefresh,
}) => tester.pumpWidget(
  MaterialApp(
    theme: ThemeData(extensions: testBullExtensions),
    localizationsDelegates: bullUiLocalizationsDelegates,
    supportedLocales: BullUiLocalizations.supportedLocales,
    home: CoinsPage(
      status: status,
      copy: _copy,
      summary: summary,
      selection: null,
      coins: [
        _coin('first', selected: selecting, frozen: false),
        _coin('second', selected: false, frozen: true),
      ],
      activeFilterCount: activeFilters.length,
      activeFilters: activeFilters,
      selecting: selecting,
      onBack: _noop,
      onSortFilter: onSortFilter,
      onClearFilters: onClearFilters,
      onExitSelect: onExitSelect,
      onSelectAll: onSelectAll,
      onSend: _noop,
      onSweep: _noop,
      onFreeze: _noop,
      onSelect: onSelect,
      onToggle: onToggle,
      onUnfreeze: _noop,
      onAddressCopied: (_) {},
      onRefresh: onRefresh,
    ),
  ),
);

CoinRowData _coin(String id, {required bool selected, required bool frozen}) =>
    (
      id: id,
      amountSat: BigInt.from(1000),
      amountText: '1,000 sats',
      fiat: null,
      address: '$id address',
      labels: const [],
      keychainLabel: null,
      isReceive: false,
      confirmations: 2,
      isPending: false,
      status: '2 confs',
      isFrozen: frozen,
      selected: selected,
    );
