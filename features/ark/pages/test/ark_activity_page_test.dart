import 'package:ark_pages/ark_pages.dart'
    show
        ArkActivityCopy,
        ArkActivityData,
        ArkActivityGroupData,
        ArkActivityPage,
        ArkActivityRowData;
import 'package:flutter_test/flutter_test.dart';
import 'package:bull_ui/bull_ui.dart' show BullScaffold;

import 'ark_test_app.dart';

void main() {
  testWidgets(
    'observed movements have named row actions and report the chosen index',
    (tester) async {
      final opened = <int>[];
      await mountArk(
        tester,
        BullScaffold(
          body: ArkActivityPage(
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
                      failed: false,
                    ),
                  ],
                ),
              ],
            ),
            copy: const ArkActivityCopy(
              empty: 'No observations',
              hint: 'Show details',
            ),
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
}
