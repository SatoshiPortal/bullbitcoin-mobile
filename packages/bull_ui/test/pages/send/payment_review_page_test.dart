import 'package:bull_ui/pages.dart';

import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets(
    'review preserves recipient order with only note edit and confirmation',
    (tester) async {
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
            stepLabels: const ['Amount', 'Recipients', 'Confirm'],
            stepSemanticLabel: (i, text) => text,
            youSendLabel: 'You send',
            amount: const Text('50,000 sats'),
            equivalent: '≈ 50 CAD',
            recipients: const [
              (label: 'To', value: Text('External destination')),
              (label: 'To', value: Text('My wallet')),
            ],
            fromLabel: 'From',
            source: const Text('bitcoin'),
            editLabel: 'Edit note',
            noteLabel: 'Note',
            note: 'Add note',
            feeLabel: 'Network fee',
            fee: const Text('200 sats'),
            feeDetail: 'Fast · 2 sat/vB',
            totalLabel: 'Total',
            total: const Text('50,200 sats'),
            confirmLabel: 'Confirm payment',
            onBack: () {},
            onNote: () => notes++,
            onConfirm: () => confirms++,
          ),
        ),
      );
      expect(
        tester.widget<Text>(find.text('You send')).textAlign,
        TextAlign.center,
      );
      expect(
        tester.getTopLeft(find.text('From')).dx,
        tester.getTopLeft(find.text('Note')).dx,
      );
      expect(
        tester.getBottomRight(find.text('bitcoin')).dx,
        closeTo(tester.getBottomRight(find.text('200 sats')).dx, 1),
      );
      expect(tester.getTopLeft(find.text('From')).dx, 16);
      expect(
        tester.getTopLeft(find.text('To').first).dx,
        tester.getTopLeft(find.text('From')).dx,
      );
      expect(
        tester.getBottomRight(find.text('External destination')).dx,
        closeTo(tester.getBottomRight(find.text('200 sats')).dx, 1),
      );
      expect(
        tester.getTopLeft(find.text('You send')).dy -
            tester.getBottomLeft(find.byType(BullStepBar)).dy,
        greaterThanOrEqualTo(24),
      );
      expect(find.byType(TextField), findsNothing);
      expect(find.byType(BullSegmented), findsNothing);
      expect(find.byType(BullSettingsEntryTile), findsNothing);
      expect(
        tester.getTopLeft(find.text('External destination')).dy,
        lessThan(tester.getTopLeft(find.text('My wallet')).dy),
      );
      await tester.ensureVisible(find.text('Add note'));
      await tester.tap(find.text('Add note'));
      expect(notes, 1);
      await tester.tap(find.text('Confirm payment'));
      expect(confirms, 1);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('a high fee warning sits right under the total', (tester) async {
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
          youSendLabel: 'You send',
          amount: const Text('50,000 sats'),
          equivalent: '≈ 50 CAD',
          recipients: const [(label: 'To', value: Text('bc1qdest'))],
          fromLabel: 'From',
          source: const Text('bitcoin'),
          editLabel: 'Edit note',
          noteLabel: 'Note',
          note: '',
          feeLabel: 'Network fee',
          fee: const Text('9,000 sats'),
          feeDetail: 'Fast',
          totalLabel: 'Total',
          total: const Text('59,000 sats'),
          feeWarning: const Text('High fee'),
          confirmLabel: 'Confirm payment',
          onBack: () {},
          onNote: () {},
          onConfirm: () {},
        ),
      ),
    );
    final warning = tester.getRect(find.text('High fee'));
    final total = tester.getRect(find.text('59,000 sats'));
    expect(warning.top, greaterThan(total.bottom));
    expect(warning.top - total.bottom, lessThan(48));
  });

  // AGENTS.md "Accessibility — every screen is drivable through its semantics
  // tree": a page is only done when an agent or a screen reader can find every
  // control by name and its state, and when every target is big enough.
  testWidgets('every control is reachable by name in the semantics tree', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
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
          youSendLabel: 'You send',
          amount: const Text('50,000 sats'),
          equivalent: '≈ 50 CAD',
          recipients: const [(label: 'To', value: Text('bc1qdest'))],
          fromLabel: 'From',
          source: const Text('bitcoin'),
          editLabel: 'Edit note',
          noteLabel: 'Note',
          note: 'Coffee',
          feeLabel: 'Network fee',
          fee: const Text('200 sats'),
          feeDetail: 'Fast · 2 sat/vB',
          totalLabel: 'Total',
          total: const Text('50,200 sats'),
          confirmLabel: 'Confirm payment',
          onBack: () {},
          onNote: () => notes++,
          onConfirm: () => confirms++,
        ),
      ),
    );

    // The screen title is a header, so a reader can jump straight to it.
    expect(
      tester.getSemantics(find.bySemanticsLabel('Send')),
      isSemantics(label: 'Send', isHeader: true),
    );

    // Each control announces the name it is found by.
    expect(find.byTooltip('Back'), findsOneWidget);
    final confirm = tester.getSemantics(
      find.bySemanticsLabel('Confirm payment'),
    );
    expect(
      confirm,
      isSemantics(
        label: 'Confirm payment',
        isButton: true,
        hasTapAction: true,
        isEnabled: true,
      ),
    );
    // Exactly the visible label: a tooltip repeating it made a reader say
    // "Confirm payment Confirm payment".
    expect(confirm.getSemanticsData().tooltip, isEmpty);
    expect(
      tester.getSemantics(find.bySemanticsLabel('Note')),
      isSemantics(
        label: 'Note',
        value: 'Coffee',
        isButton: true,
        isFocusable: true,
        hasTapAction: true,
      ),
    );

    await tester.tap(find.bySemanticsLabel('Note'));
    await tester.tap(find.byTooltip('Back'));
    await tester.tap(find.bySemanticsLabel('Confirm payment'));
    expect((notes, confirms), (1, 1));

    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));

    handle.dispose();
  });

  testWidgets('omits note row when onNote is null', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(
          extensions: testBullExtensions,
          textTheme: testBullTypography.toTextTheme(),
        ),
        home: PaymentReviewPage(
          title: 'Review',
          stepLabels: const ['To', 'Amount', 'Send'],
          stepSemanticLabel: (i, l) => '${i + 1}: $l',
          youSendLabel: 'You send',
          amount: const Text('50,000 sats'),
          equivalent: '',
          recipients: const [(label: 'To', value: Text('bc1qdest'))],
          fromLabel: 'From',
          source: const Text('Post-Apocalypse'),
          feeLabel: 'Network fee',
          fee: const Text('200 sats'),
          feeDetail: 'Fast · 2 sat/vB',
          totalLabel: 'Total',
          total: const Text('50,200 sats'),
          confirmLabel: 'Send',
          onBack: () {},
          onConfirm: () {},
        ),
      ),
    );
    expect(find.byIcon(BullIcons.edit), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'renders optional facts right after From and omits them by default',
    (tester) async {
      Widget buildPage({
        List<({String label, Widget value})> facts = const [],
      }) => MaterialApp(
        theme: ThemeData(
          extensions: testBullExtensions,
          textTheme: testBullTypography.toTextTheme(),
        ),
        home: PaymentReviewPage(
          title: 'Send',
          stepLabels: const ['To', 'Amount', 'Confirm'],
          stepSemanticLabel: (i, l) => '${i + 1}: $l',
          youSendLabel: 'You send',
          amount: const Text('50,000 sats'),
          equivalent: '',
          recipients: const [(label: 'To', value: Text('bc1qdest'))],
          fromLabel: 'From',
          source: const Text('Post-Apocalypse'),
          changeLabel: 'Change',
          change: const Text('Change wallet'),
          facts: facts,
          noteLabel: 'Note',
          note: 'Coffee',
          editLabel: 'Edit',
          feeLabel: 'Network fee',
          fee: const Text('200 sats'),
          feeDetail: 'Fast · 2 sat/vB',
          totalLabel: 'Total',
          total: const Text('50,200 sats'),
          confirmLabel: 'Send',
          onBack: () {},
          onNote: () {},
          onConfirm: () {},
        ),
      );

      await tester.pumpWidget(buildPage());
      expect(find.text('Signature'), findsNothing);

      await tester.pumpWidget(
        buildPage(
          facts: const [(label: 'Signature', value: Text('Stateful SHRINCS'))],
        ),
      );
      expect(find.text('Signature'), findsOneWidget);
      expect(find.text('Stateful SHRINCS'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('Signature')).dy,
        greaterThan(tester.getBottomLeft(find.text('Change')).dy),
      );
      expect(
        tester.getBottomLeft(find.text('Signature')).dy,
        lessThan(tester.getTopLeft(find.text('Note')).dy),
      );
      expect(
        tester.getTopLeft(find.text('Signature')).dx,
        tester.getTopLeft(find.text('From')).dx,
      );
      expect(
        tester.getBottomRight(find.text('Stateful SHRINCS')).dx,
        closeTo(tester.getBottomRight(find.text('200 sats')).dx, 1),
      );
      expect(tester.takeException(), isNull);
    },
  );
}
