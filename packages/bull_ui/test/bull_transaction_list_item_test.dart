import 'package:bull_ui/bull_ui.dart';
import 'package:primitives/primitives.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'test_app.dart';

void main() {
  testWidgets('long status and amount fit side by side on a narrow phone', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    const status = '2 hours ago (Verifying)';
    await tester.pumpWidget(
      wrapWithTheme(
        BullTransactionListItem(
          BullTransactionListItemData(
            icon: Icons.arrow_downward,
            iconBackgroundColor: testBullTheme.surface,
            iconBorderColor: testBullTheme.border,
            amount: const Text('42,000 sats'),
            labels: const [],
            networkLabel: 'SP',
            networkColor: testBullTheme.surface,
            status: const BullTransactionStatusRow(label: status),
            onTap: () {},
          ),
        ),
      ),
    );

    expect(tester.takeException(), isNull);
    final row = tester.getRect(find.byType(BullTransactionListItem));
    final amount = tester.getRect(find.text('42,000 sats'));
    final caption = tester.getRect(find.text(status));
    expect(row.contains(caption.topLeft), isTrue);
    expect(caption.right, lessThan(row.right));
    expect(amount.right, lessThan(caption.left));
  });

  testWidgets('keeps the row, amount and status actions independent', (
    tester,
  ) async {
    final actions = <String>[];
    await tester.pumpWidget(
      wrapWithTheme(
        BullTransactionListItem(
          BullTransactionListItemData(
            icon: Icons.arrow_downward,
            iconBackgroundColor: testBullTheme.surface,
            iconBorderColor: testBullTheme.border,
            amount: TextButton(
              onPressed: () => actions.add('amount'),
              child: const Text('10,000 sats'),
            ),
            labels: const [],
            networkLabel: 'Bitcoin',
            networkColor: testBullTheme.surface,
            status: TextButton(
              onPressed: () => actions.add('status'),
              child: const Text('Verifying'),
            ),
            onTap: () => actions.add('details'),
          ),
        ),
      ),
    );

    final semantics = tester.ensureSemantics();
    try {
      expect(find.bySemanticsLabel('10,000 sats'), findsOneWidget);
      expect(find.bySemanticsLabel('Verifying'), findsOneWidget);
    } finally {
      semantics.dispose();
    }
    expect(
      tester.getSize(find.byType(BullTransactionListItem)).height,
      greaterThanOrEqualTo(48),
    );
    await tester.tap(find.text('10,000 sats'));
    await tester.tap(find.text('Verifying'));
    await tester.tap(find.text('Bitcoin'));
    expect(actions, ['amount', 'status', 'details']);
  });

  group('labels below the amount', () {
    Widget row(Widget amount) => wrapWithTheme(
      BullAmountScope(
        snapshot: const BullAmountSnapshot(
          unit: BitcoinUnit.sats,
          hideAmounts: false,
          isReady: true,
        ),
        writeUnit: (_) async => true,
        child: BullTransactionListItem(
          BullTransactionListItemData(
            icon: Icons.arrow_downward,
            iconBackgroundColor: testBullTheme.surface,
            iconBorderColor: testBullTheme.border,
            amount: amount,
            labels: const [Text('Rent')],
            networkLabel: 'Bitcoin',
            networkColor: testBullTheme.surface,
            status: const Text('Confirmed'),
            onTap: () {},
          ),
        ),
      ),
    );

    testWidgets('move up into a tappable amount\'s 48 dp target', (
      tester,
    ) async {
      await tester.pumpWidget(row(BullAmount(magnitude: Sats.fromInt(10000))));

      final target = tester.getRect(find.byType(BullAmount));
      final text = tester.getRect(find.text('10,000 sats'));
      final label = tester.getRect(find.text('Rent'));
      expect(target.height, greaterThanOrEqualTo(48));
      expect(label.top, lessThan(target.bottom));
      expect(label.top, greaterThanOrEqualTo(text.bottom));
      await tester.tap(find.text('10,000 sats'));
      await tester.pump();
      expect(find.text('10,000 sats'), findsNothing);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });

    testWidgets('stay below a plain text amount', (tester) async {
      await tester.pumpWidget(row(const Text('10.00 CAD')));

      expect(
        tester.getRect(find.text('Rent')).top,
        greaterThanOrEqualTo(tester.getRect(find.text('10.00 CAD')).bottom),
      );
    });

    testWidgets('stay clear of the amount at twice the text size', (
      tester,
    ) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(row(BullAmount(magnitude: Sats.fromInt(10000))));

      expect(
        tester.getRect(find.text('Rent')).top,
        greaterThanOrEqualTo(tester.getRect(find.text('10,000 sats')).bottom),
      );
    });

    testWidgets('sit level with the status', (tester) async {
      await tester.pumpWidget(row(BullAmount(magnitude: Sats.fromInt(10000))));

      expect(
        tester.getCenter(find.text('Rent')).dy,
        tester.getCenter(find.text('Confirmed')).dy,
      );
    });
  });

  group('direction icon', () {
    Widget row(List<Widget> labels) => wrapWithTheme(
      BullAmountScope(
        snapshot: const BullAmountSnapshot(
          unit: BitcoinUnit.sats,
          hideAmounts: false,
          isReady: true,
        ),
        writeUnit: (_) async => true,
        child: BullTransactionListItem(
          BullTransactionListItemData(
            icon: Icons.arrow_upward,
            iconBackgroundColor: testBullTheme.surface,
            iconBorderColor: testBullTheme.border,
            amount: BullAmount(magnitude: Sats.fromInt(10000)),
            labels: labels,
            networkLabel: 'Bitcoin',
            networkColor: testBullTheme.surface,
            status: const Text('Confirmed'),
            onTap: () {},
          ),
        ),
      ),
    );

    double centre(WidgetTester tester, Finder finder) =>
        tester.getCenter(finder).dy;

    testWidgets('centres on the amount without a note', (tester) async {
      await tester.pumpWidget(row(const []));

      expect(
        centre(tester, find.byIcon(Icons.arrow_upward)),
        moreOrLessEquals(centre(tester, find.text('10,000 sats'))),
      );
    });

    testWidgets('without a note the network and status stack on the amount', (
      tester,
    ) async {
      await tester.pumpWidget(row(const []));

      final network = tester.getRect(find.text('Bitcoin'));
      final status = tester.getRect(find.text('Confirmed'));
      expect(status.top, greaterThanOrEqualTo(network.bottom));
      expect(status.right, moreOrLessEquals(network.right, epsilon: 8));
      // The pair straddles the amount's centre line.
      final amount = centre(tester, find.text('10,000 sats'));
      expect(network.top, lessThan(amount));
      expect(status.bottom, greaterThan(amount));
    });

    testWidgets('the row reports the height it lays out to', (tester) async {
      await tester.pumpWidget(row(const [BullLabelChip(label: 'Rent')]));

      final box = tester.renderObject<RenderBox>(
        find.byType(BullTransactionListItem),
      );
      expect(
        box.getDryLayout(BoxConstraints.tightFor(width: box.size.width)),
        box.size,
      );
      expect(box.getMinIntrinsicHeight(box.size.width), box.size.height);
    });

    testWidgets('centres between the amount and the note', (tester) async {
      await tester.pumpWidget(row(const [BullLabelChip(label: 'Rent')]));

      final amount = centre(tester, find.text('10,000 sats'));
      final note = centre(tester, find.byType(BullLabelChip));
      expect(
        centre(tester, find.byIcon(Icons.arrow_upward)),
        moreOrLessEquals((amount + note) / 2),
      );
    });
  });

  testWidgets('the network chip is as tall as a note chip', (tester) async {
    await tester.pumpWidget(
      wrapWithTheme(
        BullTransactionListItem(
          BullTransactionListItemData(
            icon: Icons.arrow_downward,
            iconBackgroundColor: testBullTheme.surface,
            iconBorderColor: testBullTheme.border,
            amount: const Text('10,000 sats'),
            labels: const [BullLabelChip(label: 'Rent')],
            networkLabel: 'Liquid',
            networkColor: testBullTheme.surface,
            status: const Text('Confirmed'),
            onTap: () {},
          ),
        ),
      ),
    );

    final network = find.ancestor(
      of: find.text('Liquid'),
      matching: find.byType(Container),
    );
    expect(
      tester.getSize(network.first).height,
      tester.getSize(find.byType(BullLabelChip)).height,
    );
  });
}
