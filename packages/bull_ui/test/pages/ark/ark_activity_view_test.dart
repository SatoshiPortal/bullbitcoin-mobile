import 'package:bull_ui/pages.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:bull_ui/bull_ui.dart' show BullScaffold, BullIcons;

import 'ark_test_app.dart';

void main() {
  testWidgets(
    'observed movements have named row actions and report the chosen index',
    (tester) async {
      final opened = <int>[];
      await mountArk(
        tester,
        BullScaffold(
          body: ArkActivityView(
            data: const ArkActivityData(
              groups: [
                ArkActivityGroupData(
                  label: 'Today',
                  rows: [
                    ArkActivityRowData(
                      index: 3,
                      amount: '125,000 sats',
                      kind: 'Board',
                      status: 'Pending',
                      semantics: '125,000 sats, Board, Pending',
                      icon: BullIcons.arrowDownward,
                      tone: ArkActivityTone.neutral,
                    ),
                  ],
                ),
              ],
            ),
            copy: const ArkActivityCopy(
              empty: 'No observations',
              hint: 'Show details',
              badge: 'Ark',
            ),
            onOpen: opened.add,
          ),
        ),
      );
      expect(find.text('Today'), findsOneWidget);
      expect(find.text('Pending'), findsOneWidget);
      final row = find.bySemanticsLabel('125,000 sats, Board, Pending');
      expect(row, findsOneWidget);
      await tester.tap(row);
      expect(opened, [3]);
    },
  );
}
