import 'package:bull_ui/bull_ui.dart';
import 'package:transactions_pages/transactions_pages.dart'
    show TransactionHistoryFilterSheet;
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _walletTypes = {
  'all': 'All',
  'send': 'Send',
  'receive': 'Receive',
  'swap': 'Transfer',
  'payjoin': 'Payjoin',
};

const _orderTypes = {
  'sell': 'Sell',
  'buy': 'Buy',
  'withdraw': 'Withdraw',
  'pay': 'Pay',
  'funding': 'Funding',
  'reward': 'Reward',
  'refund': 'Refund',
};

const _copy = (
  title: 'Filters',
  walletActivity: 'Wallet activity',
  exchangeOrders: 'Exchange orders',
  reset: 'Reset',
);

void main() {
  for (final width in [360.0, 402.0]) {
    testWidgets(
      'wallet and exchange filters are multi-select segments that apply instantly at $width dp',
      (tester) async {
        tester.view.physicalSize = Size(width, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final semantics = tester.ensureSemantics();
        try {
          final emissions = <Set<String>>[];
          await tester.pumpWidget(
            wrapWithTheme(
              Builder(
                builder: (context) => BullButton.primary(
                  label: 'Open',
                  onPressed: () {
                    TransactionHistoryFilterSheet.show<String>(
                      context: context,
                      selected: const {'sell'},
                      all: 'all',
                      walletTypes: _walletTypes,
                      orderTypes: _orderTypes,
                      copy: _copy,
                      onChanged: emissions.add,
                    );
                  },
                ),
              ),
            ),
          );

          bool? isSelected(String label) => tester
              .getSemantics(find.bySemanticsLabel(label))
              .flagsCollection
              .isSelected
              .toBoolOrNull();

          await tester.tap(find.text('Open'));
          await tester.pumpAndSettle();

          expect(find.byType(BullMultiSegmented), findsWidgets);
          expect(find.byType(BullPickerRow), findsNothing);
          expect(find.text('Apply'), findsNothing);
          expect(find.text('Reset'), findsOneWidget);

          expect(isSelected('All'), isFalse);
          expect(isSelected('Sell'), isTrue);
          expect(isSelected('Receive'), isFalse);

          await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));

          // Select a wallet option while an exchange option is already active.
          await tester.tap(find.text('Receive'));
          await tester.pumpAndSettle();
          expect(emissions.last, const {'sell', 'receive'});
          expect(isSelected('Sell'), isTrue);
          expect(isSelected('Receive'), isTrue);
          expect(isSelected('All'), isFalse);

          // Deselect Sell while keeping Receive.
          await tester.tap(find.text('Sell'));
          await tester.pumpAndSettle();
          expect(emissions.last, const {'receive'});
          expect(isSelected('Sell'), isFalse);
          expect(isSelected('Receive'), isTrue);

          // Deselecting the last active option returns to All.
          await tester.tap(find.text('Receive'));
          await tester.pumpAndSettle();
          expect(emissions.last, isEmpty);
          expect(isSelected('All'), isTrue);
          expect(isSelected('Receive'), isFalse);
          expect(
            tester
                .getSemantics(find.bySemanticsLabel('Reset'))
                .flagsCollection
                .isEnabled
                .toBoolOrNull(),
            isFalse,
          );

          // Select across sections, then Reset clears back to All without closing.
          await tester.tap(find.text('Send'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Buy'));
          await tester.pumpAndSettle();
          expect(emissions.last, const {'send', 'buy'});

          await tester.ensureVisible(find.text('Reset'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Reset'));
          await tester.pumpAndSettle();
          expect(emissions.last, isEmpty);
          expect(find.byType(BullBottomSheet), findsOneWidget);
          expect(isSelected('All'), isTrue);
          expect(isSelected('Send'), isFalse);
          expect(isSelected('Buy'), isFalse);

          // Selecting an option then tapping All also clears to empty.
          await tester.tap(find.text('Funding'));
          await tester.pumpAndSettle();
          expect(emissions.last, const {'funding'});
          await tester.tap(find.text('All'));
          await tester.pumpAndSettle();
          expect(emissions.last, isEmpty);
          expect(isSelected('All'), isTrue);
          expect(isSelected('Funding'), isFalse);
        } finally {
          semantics.dispose();
        }
      },
    );
  }

  testWidgets('exchange-only sheet shows segmented exchange rows and resets', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(402, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final semantics = tester.ensureSemantics();
    try {
      final emissions = <Set<String>>[];
      await tester.pumpWidget(
        wrapWithTheme(
          Builder(
            builder: (context) => BullButton.primary(
              label: 'Open',
              onPressed: () {
                TransactionHistoryFilterSheet.show<String>(
                  context: context,
                  selected: const {},
                  all: 'all',
                  walletTypes: const {},
                  orderTypes: {'all': 'All', ..._orderTypes},
                  copy: _copy,
                  onChanged: emissions.add,
                );
              },
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      expect(find.text('WALLET ACTIVITY'), findsNothing);
      expect(find.text('EXCHANGE ORDERS'), findsOneWidget);
      expect(find.byType(BullMultiSegmented), findsNWidgets(2));

      await tester.tap(find.text('Buy'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sell'));
      await tester.pumpAndSettle();
      expect(emissions, const [
        {'buy'},
        {'buy', 'sell'},
      ]);

      await tester.tap(find.text('Reset'));
      await tester.pumpAndSettle();
      expect(emissions.last, isEmpty);
      expect(find.byType(BullBottomSheet), findsOneWidget);
    } finally {
      semantics.dispose();
    }
  });
}
