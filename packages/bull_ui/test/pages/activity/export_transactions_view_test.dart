import 'package:bull_ui/pages.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('export exposes date actions and disables export while loading', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final taps = <String>[];
    Future<void> pump({required bool loading}) async {
      await tester.pumpWidget(
        wrapWithTheme(
          ExportTransactionsView(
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
    await tester.tap(find.text('Start date'));
    await tester.tap(find.text('End date'));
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
