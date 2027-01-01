import 'package:ark_pages/ark_pages.dart';
import 'package:bull_ui/bull_ui.dart' show BullValueAction, BullValueLink;
import 'package:flutter/widgets.dart' show VoidCallback;
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';

import 'ark_test_app.dart';

ArkMovementDetailsPage _page({
  int sats = 125000,
  bool hidden = false,
  bool unfundedBoard = false,
  bool outcomeUnknown = false,
  bool? incoming = true,
  List<ArkMovementDetailRowData> rows = const [],
  VoidCallback? onClose,
}) => ArkMovementDetailsPage(
  data: ArkMovementDetailsData(
    title: ArkMovementDetailsTitle.board,
    incoming: incoming,
    sats: BigInt.from(sats),
    hidden: hidden,
    unfundedBoard: unfundedBoard,
    outcomeUnknown: outcomeUnknown,
    rows: rows,
  ),
  onClose: onClose ?? () {},
);

void main() {
  testWidgets('movement details displays a resolved status and names Back', (
    tester,
  ) async {
    var actions = 0;
    await mountArk(
      tester,
      _page(
        rows: const [ArkMovementStatusRow(ArkMovementDisplayStatus.successful)],
        onClose: () => actions++,
      ),
    );
    expect(find.text('+125,000'), findsOneWidget);
    expect(find.text('SATS'), findsOneWidget);
    expect(find.text('Completed'), findsOneWidget);
    expect(find.byTooltip('Back'), findsOneWidget);
    await tester.tap(find.byTooltip('Back'));
    expect(actions, 1);
  });

  testWidgets('hidden amounts and unfunded boards carry no sign', (
    tester,
  ) async {
    await mountArk(tester, _page(hidden: true));
    expect(find.text('••••'), findsOneWidget);
    await mountArk(tester, _page(unfundedBoard: true));
    expect(find.text('125,000'), findsOneWidget);
  });

  testWidgets('rows are labelled and typed rows act on tap', (tester) async {
    final taps = <String>[];
    await mountArk(
      tester,
      _page(
        outcomeUnknown: true,
        rows: [
          ArkMovementDateRow(DateTime(2026, 12, 20, 19, 8)),
          ArkMovementTransactionRow(
            valueLink: BullValueLink(
              value: '9f52dc08b371f4336f78a772bcf470ace23ae13404617ddcc0ade751a4074ef1',
              semanticsLabel: 'Transaction ID',
              copyLabel: 'Copy',
              copiedMessage: 'Copied',
              actions: [
                BullValueAction(
                  label: 'Share',
                  onPressed: () => taps.add('txid'),
                ),
              ],
            ),
          ),
          const ArkMovementWalletRow(incoming: true),
          ArkMovementFeeRow(
            sats: BigInt.from(1500),
            debit: true,
            onTap: () => taps.add('fees'),
          ),
        ],
      ),
    );
    expect(
      find.text(
        DateFormat.yMMMd('en').add_jm().format(DateTime(2026, 12, 20, 19, 8)),
      ),
      findsOneWidget,
    );
    expect(find.text('To wallet'), findsOneWidget);
    expect(find.text('Ark'), findsOneWidget);
    expect(find.text('−1,500 SATS', findRichText: true), findsOneWidget);
    expect(find.text('Outcome unknown'), findsOneWidget);
    final transaction = find.byWidgetPredicate(
      (widget) => widget is BullValueLink && widget.value == '9f52dc08b371f4336f78a772bcf470ace23ae13404617ddcc0ade751a4074ef1',
    );
    expect(transaction, findsOneWidget);
    await tester.tap(transaction);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Share'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('−1,500 SATS', findRichText: true));
    expect(taps, ['txid', 'fees']);
  });

  testWidgets('a hidden fee reads as the placeholder', (tester) async {
    await mountArk(
      tester,
      _page(
        hidden: true,
        rows: [
          ArkMovementFeeRow(sats: BigInt.from(1500), debit: true, onTap: () {}),
        ],
      ),
    );
    expect(find.text('••••'), findsNWidgets(2));
  });
}
