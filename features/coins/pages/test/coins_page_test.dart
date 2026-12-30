import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:coins_pages/coins_pages.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show Builder, Navigator, PageRouteBuilder;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show MaterialApp, Size, ThemeData;
import 'package:primitives/primitives.dart' show BitcoinUnit;

void main() {
  testWidgets('freeze confirmation announces its title and button names', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: testBullExtensions),
        localizationsDelegates: [
          CoinsLocalizations.delegate,
          ...bullUiLocalizationsDelegates,
        ],
        supportedLocales: BullUiLocalizations.supportedLocales,
        home: BullScaffold(
          body: FreezeConfirmDialog(
            count: 1,
            leavesNothingSpendable: false,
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

  testWidgets('a failure is worded only while the Coins screen is in front', (
    tester,
  ) async {
    late BuildContext coinsContext;
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: testBullExtensions),
        localizationsDelegates: [
          CoinsLocalizations.delegate,
          ...bullUiLocalizationsDelegates,
        ],
        supportedLocales: BullUiLocalizations.supportedLocales,
        home: Builder(
          builder: (context) {
            coinsContext = context;
            return const BullScaffold(body: SizedBox());
          },
        ),
      ),
    );
    const message = "Couldn't load your coins. Pull to refresh to try again.";

    Navigator.of(coinsContext).push(
      PageRouteBuilder<void>(
        pageBuilder: (_, _, _) => const BullScaffold(body: SizedBox()),
      ),
    );
    await tester.pumpAndSettle();
    CoinsPage.showFailure(coinsContext, CoinsPageError.loadFailed);
    await tester.pump();
    expect(find.text(message), findsNothing);

    Navigator.of(coinsContext).pop();
    await tester.pumpAndSettle();
    CoinsPage.showFailure(coinsContext, CoinsPageError.loadFailed);
    await tester.pump();
    expect(find.text(message), findsOne);
    await tester.pumpAndSettle(const Duration(seconds: 10));
  });

  testWidgets('freeze confirmation words its count, body and warning', (
    tester,
  ) async {
    Future<void> mount({required int count, required bool leavesNothing}) =>
        tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(extensions: testBullExtensions),
            localizationsDelegates: [
              CoinsLocalizations.delegate,
              ...bullUiLocalizationsDelegates,
            ],
            supportedLocales: BullUiLocalizations.supportedLocales,
            home: BullScaffold(
              body: FreezeConfirmDialog(
                count: count,
                leavesNothingSpendable: leavesNothing,
                onCancel: () {},
                onConfirm: () {},
              ),
            ),
          ),
        );

    await mount(count: 2, leavesNothing: false);
    expect(find.text('Freeze 2 coins?'), findsOneWidget);
    expect(
      find.text("Frozen coins aren't used when you send. Unfreeze any time."),
      findsOneWidget,
    );
    expect(
      find.text(
        'Freezing these coins will leave you with no spendable balance.',
      ),
      findsNothing,
    );

    await mount(count: 1, leavesNothing: true);
    expect(find.text('Freeze 1 coin?'), findsOneWidget);
    expect(
      find.text(
        'Freezing these coins will leave you with no spendable balance.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('a long press on a coin address selects the coin, not copies', (
    tester,
  ) async {
    final copied = <Object?>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied.add(call.arguments);
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    final toggled = <String>[];
    await _mountCoins(
      tester,
      status: CoinsPageStatus.ready,
      onSelect: toggled.add,
      onToggle: toggled.add,
    );

    await tester.longPress(find.byType(BullCopyValue).first);
    await tester.pump();

    expect(toggled, ['first']);
    expect(copied, isEmpty);

    await tester.tap(find.byType(BullCopyValue).first);
    await tester.pump(const Duration(seconds: 5));

    expect(toggled, ['first']);
    expect(copied, [
      {'text': 'first address'},
    ]);
  });

  testWidgets('coin rows and their alternatives are independently named', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final copied = <Object?>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied.add((call.arguments as Map)['text']);
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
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
    expect(find.semantics.byLabel('first address'), findsOne);
    expect(find.semantics.byLabel('second address'), findsOne);
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));

    // The address copies itself: no icon, and the coin is not ticked.
    expect(find.byIcon(BullIcons.contentCopy), findsNothing);
    tester.semantics.tap(find.semantics.byLabel('first address'));
    await tester.pump();
    await tester.pump();
    expect(copied, ['first address']);
    expect(find.text('Address copied to clipboard'), findsOneWidget);
    expect(toggled, isEmpty);
    await tester.pump(const Duration(seconds: 5));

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
    (
      CoinsPageStatus.empty,
      ['No coins yet', 'Coins will appear here once you receive bitcoin.'],
      null,
    ),
    (
      CoinsPageStatus.filteredEmpty,
      ['No coins match', '0 of 2 shown', 'Clear filters'],
      'Clear filters',
    ),
    (
      CoinsPageStatus.error,
      ['Something went wrong. Please try again.', 'RETRY'],
      'Retry',
    ),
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
              ? [
                  (
                    facet: CoinsFilterFacet.label,
                    label: 'Confirmed only',
                    onRemove: () {},
                  ),
                ]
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
          coinCount: 2,
          totalSat: BigInt.from(2000),
          frozenSat: BigInt.from(1000),
          hasFrozen: true,
        ),
        fiat: (currency: 'CAD', rate: 125000),
        activeFilters: [
          (
            facet: CoinsFilterFacet.label,
            label: 'Confirmed only',
            onRemove: () => actions.add('remove'),
          ),
        ],
        onSortFilter: () => actions.add('sort'),
        onClearFilters: () => actions.add('clear'),
      );
      await tester.pumpAndSettle();
      for (final label in [
        '2 COINS',
        '2,000 sats',
        '2.50 CAD',
        'FROZEN',
        '1,000 sats spendable',
        '2 of 2 shown',
      ]) {
        expect(find.text(label), findsOneWidget);
      }
      // The frozen stat and the two rows each write 1,000 sats.
      expect(find.text('1,000 sats'), findsNWidgets(3));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));

      final sort = find.byTooltip('Sort & Filter');
      expect(sort, findsOneWidget);
      await tester.tap(sort);
      for (final label in ['Confirmed only', 'Clear all']) {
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

void _noop() {}
void _ignoreCoin(String _) {}
Future<void> _noopRefresh() async {}

Future<void> _mountCoins(
  WidgetTester tester, {
  required CoinsPageStatus status,
  bool selecting = false,
  CoinsSummaryData? summary,
  CoinsFiatRate? fiat,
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
    localizationsDelegates: [
      CoinsLocalizations.delegate,
      ...bullUiLocalizationsDelegates,
    ],
    supportedLocales: BullUiLocalizations.supportedLocales,
    home: CoinsPage(
      status: status,
      error: CoinsPageError.unexpected,
      amountDisplay: (unit: BitcoinUnit.sats, hideAmounts: false),
      fiat: fiat,
      summary: summary,
      selection: null,
      coins: [
        _coin('first', selected: selecting, frozen: false),
        _coin('second', selected: false, frozen: true),
      ],
      selectedCount: selecting ? 1 : 0,
      visibleCount: status == CoinsPageStatus.filteredEmpty ? 0 : 2,
      totalCount: 2,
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
      onLabel: _noop,
      onSelect: onSelect,
      onToggle: onToggle,
      onUnfreeze: _noop,
      onRefresh: onRefresh,
    ),
  ),
);

CoinRowData _coin(String id, {required bool selected, required bool frozen}) =>
    (
      id: id,
      amountSat: BigInt.from(1000),
      address: '$id address',
      labels: const [],
      keychain: null,
      isLiquid: false,
      confirmations: 2,
      isConfirmed: true,
      isFrozen: frozen,
      selected: selected,
    );
