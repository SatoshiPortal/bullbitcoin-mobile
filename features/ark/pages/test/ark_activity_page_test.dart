import 'package:ark_pages/ark_pages.dart';
import 'package:bull_ui/bull_ui.dart' show BullScaffold;
import 'package:flutter/widgets.dart' show ValueChanged;
import 'package:flutter_test/flutter_test.dart';

import 'ark_test_app.dart';

ArkActivityPage _page({
  required List<ArkActivityRowData> rows,
  bool hidden = false,
  ValueChanged<int>? onOpen,
}) => ArkActivityPage(
  data: ArkActivityData(rows: rows, hidden: hidden),
  onOpen: onOpen ?? (_) {},
);

ArkActivityRowData _row({
  int index = 0,
  int sats = 125000,
  ArkMovementFlow direction = ArkMovementFlow.incoming,
  ArkMovementDisplayStatus status = ArkMovementDisplayStatus.successful,
  DateTime? createdAt,
}) => ArkActivityRowData(
  index: index,
  sats: BigInt.from(sats),
  direction: direction,
  kind: ArkMovementDisplayKind.board,
  status: status,
  createdAt: createdAt,
);

void main() {
  testWidgets(
    'observed movements have named row actions and report the chosen index',
    (tester) async {
      final opened = <int>[];
      await mountArk(
        tester,
        BullScaffold(
          body: _page(
            rows: [
              _row(
                index: 3,
                status: ArkMovementDisplayStatus.pending,
                createdAt: DateTime.now(),
              ),
            ],
            onOpen: opened.add,
          ),
        ),
      );
      expect(find.bySemanticsLabel('Today'), findsOneWidget);
      expect(find.text('Pending'), findsOneWidget);
      final row = find.bySemanticsLabel('125,000 sats, Board, Pending');
      expect(row, findsOneWidget);
      await tester.tap(row);
      expect(opened, [3]);
    },
  );

  testWidgets('an expiry payout is named and says while it is pending', (
    tester,
  ) async {
    await mountArk(
      tester,
      BullScaffold(
        body: _page(
          rows: [
            ArkActivityRowData(
              index: 0,
              sats: BigInt.from(29940),
              direction: ArkMovementFlow.outgoing,
              kind: ArkMovementDisplayKind.expiryPayout,
              status: ArkMovementDisplayStatus.pending,
              createdAt: DateTime.now(),
            ),
          ],
        ),
      ),
    );
    expect(
      find.bySemanticsLabel('29,940 sats, Expiry payout, Pending'),
      findsOneWidget,
    );
  });

  testWidgets('a settled movement is signed by its direction', (tester) async {
    await mountArk(
      tester,
      BullScaffold(
        body: _page(
          rows: [
            _row(createdAt: DateTime.now()),
            _row(
              index: 1,
              sats: 5000,
              direction: ArkMovementFlow.outgoing,
              createdAt: DateTime.now(),
            ),
          ],
        ),
      ),
    );
    expect(find.text('+125,000 sats'), findsOneWidget);
    expect(find.text('-5,000 sats'), findsOneWidget);
  });

  testWidgets('hidden amounts show the placeholder without a sign', (
    tester,
  ) async {
    await mountArk(
      tester,
      BullScaffold(
        body: _page(hidden: true, rows: [_row(createdAt: DateTime.now())]),
      ),
    );
    expect(find.text('••••'), findsOneWidget);
    expect(find.textContaining('125'), findsNothing);
  });

  testWidgets('movements are grouped by their day in first-seen order', (
    tester,
  ) async {
    final now = DateTime.now();
    final yesterday = now.subtract(const Duration(days: 1));
    await mountArk(
      tester,
      BullScaffold(
        body: _page(
          rows: [
            _row(createdAt: now),
            _row(index: 1, createdAt: yesterday),
            _row(index: 2, createdAt: now),
            _row(index: 3),
          ],
        ),
      ),
    );
    expect(find.bySemanticsLabel('Today'), findsOneWidget);
    expect(find.bySemanticsLabel('Yesterday'), findsOneWidget);
    expect(find.bySemanticsLabel('Date unavailable'), findsOneWidget);
    expect(find.byType(ArkActivityTile), findsNWidgets(4));
  });

  testWidgets('an empty list says nothing was observed', (tester) async {
    await mountArk(tester, BullScaffold(body: _page(rows: const [])));
    expect(find.byType(ArkActivityTile), findsNothing);
    expect(find.text('No transactions yet.'), findsOneWidget);
  });

  for (final locale in arkAmountLocales) {
    testWidgets('amounts keep ASCII digits and the separator in $locale', (
      tester,
    ) async {
      await mountArk(
        tester,
        BullScaffold(
          body: _page(rows: [_row(sats: 1234567, createdAt: DateTime.now())]),
        ),
        locale: locale,
      );
      final grouped = arkExpectedGrouping(locale, 1234567);
      expect(grouped, matches(RegExp(r'^1.234.567$')));
      expect(find.textContaining(grouped), findsOneWidget);
    });
  }
}
