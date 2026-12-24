import 'package:transactions_pages/transactions_pages.dart'
    show
        TransactionHistoryPage,
        TransactionHistoryRow,
        TransactionHistoryRowData,
        TransactionHistoryStatusData,
        TransactionsLocalizations;
import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart'
    show CustomPaint, LinearProgressIndicator, MaterialApp, Size, WidgetBuilder;

TransactionHistoryPage _page({
  Map<int, List<WidgetBuilder>>? itemsByDay,
  bool hasActivity = false,
  String? errorMessage,
}) => TransactionHistoryPage(
  title: 'Activity',
  filterLabel: 'Filters',
  loadingMessage: 'Loading transactions…',
  pendingLabel: 'Pending',
  todayLabel: 'Today',
  yesterdayLabel: 'Yesterday',
  emptyMessage: 'No matches',
  empty: (
    title: 'No activity yet',
    description: 'Activity appears here',
    receiveLabel: 'Receive',
    buyLabel: 'Buy Bitcoin',
    onReceive: () {},
    onBuy: () {},
  ),
  hasActivity: hasActivity,
  isFilterActive: hasActivity,
  itemsByDay: itemsByDay,
  errorMessage: errorMessage,
  onBack: () {},
  onFilter: () {},
  onRefresh: () async {},
);

void main() {
  for (final theme in [AppThemeType.light, AppThemeType.dark]) {
    testWidgets(
      'initial loading shows the decorative refresh mark in ${theme.name}',
      (tester) async {
        final semantics = tester.ensureSemantics();
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.themeData(theme),
            localizationsDelegates: const [
              TransactionsLocalizations.delegate,
              ...bullUiLocalizationsDelegates,
            ],
            home: _page(),
          ),
        );
        await tester.pump(const Duration(milliseconds: 300));
        final progress = find.byWidgetPredicate(
          (widget) => widget is BullFadingLinearProgress && widget.trigger,
        );
        final mark = find.byWidgetPredicate(
          (widget) =>
              widget is CustomPaint && widget.painter is BullRefreshMark,
        );
        expect(mark, findsOneWidget);
        expect(
          tester.getTopLeft(mark).dy,
          greaterThan(tester.getBottomLeft(progress).dy),
        );
        expect(find.bySemanticsLabel('Loading transactions…'), findsOneWidget);
        expect(find.text('No activity yet'), findsNothing);
        final indicator = tester.widget<LinearProgressIndicator>(
          find.descendant(
            of: progress,
            matching: find.byType(LinearProgressIndicator),
          ),
        );
        final bull = tester.element(progress).bull;
        expect(indicator.backgroundColor, bull.surfaceContainerHighest);
        expect(
          indicator.color,
          theme == AppThemeType.dark ? bull.primaryText : bull.primary,
        );
        semantics.dispose();
      },
    );
  }

  testWidgets('an error replaces loading and empty activity', (tester) async {
    await tester.pumpWidget(
      wrapWithTheme(_page(errorMessage: 'Could not load')),
    );
    expect(find.text('Could not load'), findsOneWidget);
    expect(find.text('No activity yet'), findsNothing);
    expect(
      tester
          .widgetList<BullFadingLinearProgress>(
            find.byType(BullFadingLinearProgress),
          )
          .map((progress) => progress.trigger),
      everyElement(isFalse),
    );
  });

  testWidgets(
    'an empty filter result retains the filter without empty activity actions',
    (tester) async {
      await tester.pumpWidget(
        wrapWithTheme(_page(itemsByDay: const {}, hasActivity: true)),
      );
      expect(find.text('No matches'), findsOneWidget);
      expect(find.byTooltip('Filters'), findsOneWidget);
      expect(find.text('No activity yet'), findsNothing);
      expect(find.text('Receive'), findsNothing);
    },
  );

  testWidgets('flat activity exposes row, filter and non-gesture refresh', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(402, 874);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final now = DateTime.now();
    var filters = 0;
    var opens = 0;
    var refreshes = 0;
    await tester.pumpWidget(
      wrapWithTheme(
        BullAmountScope(
          snapshot: const BullAmountSnapshot(
            unit: .sats,
            hideAmounts: false,
            isReady: true,
          ),
          writeUnit: (_) async => false,
          child: TransactionHistoryPage(
            title: 'Activity',
            filterLabel: 'Filters',
            loadingMessage: 'Loading transactions…',
            pendingLabel: 'Pending',
            todayLabel: 'Today',
            yesterdayLabel: 'Yesterday',
            emptyMessage: 'No matches',
            empty: (
              title: 'No activity yet',
              description: 'Activity appears here',
              receiveLabel: 'Receive',
              buyLabel: 'Buy Bitcoin',
              onReceive: () {},
              onBuy: () {},
            ),
            hasActivity: true,
            isFilterActive: true,
            itemsByDay: {
              DateTime(now.year, now.month, now.day).millisecondsSinceEpoch: [
                (context) => TransactionHistoryRow(
                  TransactionHistoryRowData(
                    key: const ValueKey('activity-row'),
                    direction: .outgoing,
                    networkLabel: 'Bitcoin',
                    signedSats: 75000,
                    status: const TransactionHistoryStatusData(
                      '7:08 PM',
                      stateLabel: 'Confirmed',
                    ),
                    onTap: () => opens++,
                  ),
                  title: 'Sent',
                  subtitle: 'Bitcoin · 7:08 PM',
                ),
              ],
            },
            onBack: () {},
            onFilter: () => filters++,
            onRefresh: () async => refreshes++,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('ACTIVITY'), findsOneWidget);
    expect(find.text('TODAY'), findsOneWidget);
    expect(find.text('-75,000 sats'), findsOneWidget);
    final filter = find.bySemanticsLabel('Filters');
    expect(
      tester.getSemantics(filter).flagsCollection.isSelected.toBoolOrNull(),
      isTrue,
    );
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    tester.semantics.tap(find.semantics.byLabel('Filters'));
    final row = find.semantics.byLabel(RegExp(r'Sent[\s\S]*Confirmed'));
    expect(row, findsOne);
    tester.semantics.tap(row);
    expect((filters, opens), (1, 1));

    final action = CustomSemanticsAction.getIdentifier(
      const CustomSemanticsAction(label: 'Refresh'),
    );
    final refresh = find.semantics.byPredicate(
      (node) =>
          node.getSemanticsData().customSemanticsActionIds?.contains(action) ??
          false,
    );
    tester.semantics.performAction(
      refresh,
      SemanticsAction.customAction,
      args: action,
    );
    await tester.pumpAndSettle();
    expect(refreshes, 1);
  });
}
