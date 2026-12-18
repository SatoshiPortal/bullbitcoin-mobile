import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/pages.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  for (final width in [360.0, 402.0]) {
    testWidgets('wallet filters are accessible segments at $width dp', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final semantics = tester.ensureSemantics();
      String? result;
      await tester.pumpWidget(
        wrapWithTheme(
          Builder(
            builder: (context) => BullButton.primary(
              label: 'Open',
              onPressed: () async {
                result = await TransactionHistoryFilterSheet.show<String>(
                  context: context,
                  selection: 'sell',
                  all: 'all',
                  walletTypes: const {
                    'all': 'All',
                    'send': 'Send',
                    'receive': 'Receive',
                    'swap': 'Transfer',
                    'payjoin': 'Payjoin',
                  },
                  orderTypes: const {'sell': 'Sell', 'buy': 'Buy'},
                  copy: (
                    title: 'Filters',
                    walletActivity: 'Wallet activity',
                    exchangeOrders: 'Exchange orders',
                    reset: 'Reset',
                    apply: 'Apply',
                  ),
                );
              },
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(find.byType(BullSegmented), findsWidgets);
      expect(
        tester
            .getSemantics(find.bySemanticsLabel('Receive'))
            .flagsCollection
            .isSelected
            .toBoolOrNull(),
        isFalse,
      );
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await tester.tap(find.text('Receive'));
      await tester.pumpAndSettle();
      expect(
        tester
            .getSemantics(find.bySemanticsLabel('Receive'))
            .flagsCollection
            .isSelected
            .toBoolOrNull(),
        isTrue,
      );
      await tester.tap(find.text('Apply'));
      await tester.pumpAndSettle();
      expect(result, 'receive');
      semantics.dispose();
    });
  }
}
