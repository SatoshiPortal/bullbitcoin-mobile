import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/pages.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('review keeps the facts ordered and names all actions', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    try {
      var notes = 0;
      var confirms = 0;
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(
            extensions: testBullExtensions,
            textTheme: testBullTypography.toTextTheme(),
          ),
          home: PaymentReviewPage(
            title: 'Send',
            stepLabels: const ['Recipient', 'Amount', 'Confirm'],
            stepSemanticLabel: (i, text) => text,
            hero: const BullAmountHero(
              amount: '50,000',
              unit: 'SATS',
              sign: BullAmountSign.debit,
            ),
            facts: [
              const BullDetailsTableItem(
                label: 'Recipient 1',
                displayValue: 'External destination',
              ),
              const BullDetailsTableItem(
                label: 'Recipient 2',
                displayValue: 'My wallet',
              ),
              BullDetailsTableItem(
                label: 'Note',
                displayWidget: BullTextLink(
                  text: 'Coffee',
                  semanticsLabel: 'Edit note: Coffee',
                  onTap: () => notes++,
                  textAlign: .end,
                ),
              ),
              const BullDetailsTableItem(
                label: 'Total debit',
                displayValue: '−50,200 sats',
              ),
            ],
            warning: const BullNotice(
              body: 'High fee',
              tone: BullNoticeTone.warning,
              tinted: true,
            ),
            onBack: () {},
            footer: BullActionStack(
              primary: BullStackAction(
                label: 'Confirm payment',
                onPressed: () => confirms++,
              ),
            ),
          ),
        ),
      );
      expect(find.text('−50,000'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('External destination')).dy,
        lessThan(tester.getTopLeft(find.text('My wallet')).dy),
      );
      expect(
        tester.getTopLeft(find.text('High fee')).dy,
        greaterThan(tester.getBottomLeft(find.text('−50,200 sats')).dy),
      );
      expect(
        tester.getSemantics(find.bySemanticsLabel('Send')),
        isSemantics(label: 'Send', isHeader: true),
      );
      expect(find.byTooltip('Back'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('Edit note: Coffee'));
      await tester.tap(find.bySemanticsLabel('Confirm payment'));
      expect((notes, confirms), (1, 1));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    } finally {
      handle.dispose();
    }
  });
}
