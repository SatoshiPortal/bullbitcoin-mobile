import 'package:bull_ui/pages.dart';
import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('activity exposes its controls and their state by name', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var backs = 0;
    var opens = 0;
    var exports = 0;
    var refreshes = 0;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.themeData(AppThemeType.light),
        localizationsDelegates: bullUiLocalizationsDelegates,
        supportedLocales: BullUiLocalizations.supportedLocales,
        home: BullAmountScope(
          snapshot: const BullAmountSnapshot(
            unit: .sats,
            hideAmounts: false,
            isReady: true,
          ),
          writeUnit: (_) async => true,
          child: TransactionHistoryPage(
            title: 'Transactions',
            exportLabel: 'Export CSV',
            loadingMessage: 'Loading transactions…',
            pendingLabel: 'Pending',
            todayLabel: 'Today',
            yesterdayLabel: 'Yesterday',
            emptyMessage: 'No transactions yet.',
            filters: [
              TransactionHistoryFilterData(
                title: 'All',
                isSelected: true,
                onTap: () {},
              ),
              TransactionHistoryFilterData(
                title: 'Send',
                isSelected: false,
                onTap: () {},
              ),
            ],
            itemsByDay: {
              today.millisecondsSinceEpoch: [
                (context) => TransactionHistoryRowData(
                  key: const ValueKey('activity-row'),
                  direction: TransactionHistoryDirection.incoming,
                  networkColor: context.bull.onTertiary,
                  networkLabel: 'Bitcoin',
                  amount: BullAmount.signedSats(75000),
                  status: const TransactionHistoryStatusData(
                    '2 hours ago',
                    icon: Icons.check_circle,
                    stateLabel: 'Confirmed',
                  ),
                  onTap: () => opens++,
                ),
              ],
            },
            onBack: () => backs++,
            onExport: () => exports++,
            onRefresh: () async {
              refreshes++;
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      tester.getSemantics(find.bySemanticsLabel('Transactions')),
      isSemantics(label: 'Transactions', isHeader: true),
    );
    expect(
      tester.getSemantics(find.text('Today')),
      isSemantics(label: 'Today', isHeader: true),
    );
    expect(
      tester.getSemantics(find.bySemanticsLabel('All')),
      matchesSemantics(
        label: 'All',
        isButton: true,
        hasSelectedState: true,
        isSelected: true,
        hasTapAction: true,
      ),
    );
    expect(
      tester.getSemantics(find.bySemanticsLabel('Send')),
      matchesSemantics(
        label: 'Send',
        isButton: true,
        hasSelectedState: true,
        hasTapAction: true,
      ),
    );
    final back = find.byTooltip('Back');
    expect(back, findsOneWidget);
    expect(
      tester.getSemantics(back),
      isSemantics(tooltip: 'Back', isButton: true, hasTapAction: true),
    );
    final export = find.byTooltip('Export CSV');
    expect(export, findsOneWidget);
    expect(
      tester.getSemantics(export),
      isSemantics(label: '', tooltip: 'Export CSV', isButton: true),
    );
    const rowLabel = 'Bitcoin\nConfirmed\n2 hours ago';
    final row = find.bySemanticsLabel(rowLabel);
    expect(row, findsOneWidget);
    expect(
      tester.getSemantics(row),
      isSemantics(label: rowLabel, isButton: true, hasTapAction: true),
    );
    expect(
      tester.getSemantics(find.bySemanticsLabel('Show this amount in BTC')),
      isSemantics(
        label: 'Show this amount in BTC',
        value: '75,000 sats',
        isButton: true,
        isEnabled: true,
        hasTapAction: true,
      ),
    );

    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await tester.tap(back);
    await tester.tap(export);
    tester.semantics.tap(find.semantics.byLabel(rowLabel));
    expect((backs, exports, opens), (1, 1, 1));

    final refreshAction = CustomSemanticsAction.getIdentifier(
      const CustomSemanticsAction(label: 'Refresh'),
    );
    final refresh = find.semantics.byPredicate(
      (node) =>
          node.getSemanticsData().customSemanticsActionIds?.contains(
            refreshAction,
          ) ??
          false,
    );
    expect(refresh, findsOne, reason: 'Refresh must not require a drag');
    tester.semantics.performAction(
      refresh,
      SemanticsAction.customAction,
      args: refreshAction,
    );
    await tester.pumpAndSettle();
    expect(refreshes, 1);
    handle.dispose();
  });
}
