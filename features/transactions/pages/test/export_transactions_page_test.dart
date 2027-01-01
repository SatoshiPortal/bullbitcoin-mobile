import 'package:transactions_pages/transactions_pages.dart'
    show ExportTransactionsPage, TransactionsLocalizations;
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'transactions_test_app.dart';

void main() {
  for (final theme in Brightness.values) {
    testWidgets('date controls keep their order at large text in $theme', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(
        MaterialApp(
          theme: testBullThemeData(theme),
          localizationsDelegates: const [
            TransactionsLocalizations.delegate,
            ...bullUiLocalizationsDelegates,
          ],
          home: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(2)),
            child: ExportTransactionsPage(
              title: 'Transaction History',
              description: 'Export all transactions',
              start: (
                label: 'Start date',
                value: null,
                onTap: () {},
                onClear: null,
              ),
              end: (
                label: 'End date',
                value: null,
                onTap: () {},
                onClear: null,
              ),
              anyDateLabel: 'Any',
              exportLabel: 'Export CSV',
              onBack: () {},
              onExport: () {},
              loading: false,
            ),
          ),
        ),
      );
      expect(find.bySemanticsLabel('Export CSV'), findsOneWidget);
      expect(
        tester.getTopLeft(find.bySemanticsLabel('Start date')).dy,
        lessThan(tester.getTopLeft(find.bySemanticsLabel('End date')).dy),
      );
      expect(tester.takeException(), isNull);
      semantics.dispose();
    });
  }

  testWidgets('export exposes date actions and disables export while loading', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final taps = <String>[];
    Future<void> pump({required bool loading}) async {
      await tester.pumpWidget(
        wrapTransactionTheme(
          ExportTransactionsPage(
            title: 'Transaction History',
            description: 'Export all transactions',
            start: (
              label: 'Start date',
              value: '12/1/2026',
              onTap: () => taps.add('pick start'),
              onClear: () => taps.add('clear start'),
            ),
            end: (
              label: 'End date',
              value: null,
              onTap: () => taps.add('pick end'),
              onClear: null,
            ),
            anyDateLabel: 'Any',
            exportLabel: 'Export CSV',
            onBack: () => taps.add('back'),
            onExport: () => taps.add('export'),
            loading: loading,
          ),
        ),
      );
    }

    await pump(loading: false);
    final export = find.bySemanticsLabel('Export CSV');
    expect(
      tester.getSemantics(export),
      isSemantics(label: 'Export CSV', isButton: true, isEnabled: true),
    );
    await tester.tap(find.bySemanticsLabel('Start date'));
    await tester.tap(find.bySemanticsLabel('End date'));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await tester.tap(find.byTooltip('Clear text'));
    await tester.tap(export);
    await tester.tap(find.byTooltip('Back'));
    expect(taps, ['pick start', 'pick end', 'clear start', 'export', 'back']);

    await pump(loading: true);
    expect(
      tester.getSemantics(export),
      isSemantics(label: 'Export CSV', isButton: true, isEnabled: false),
    );
    semantics.dispose();
  });
}
