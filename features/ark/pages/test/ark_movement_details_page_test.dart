import 'package:ark_pages/ark_pages.dart';
import 'package:flutter/widgets.dart' show VoidCallback;
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';

import 'ark_test_app.dart';

ArkMovementDetailsPage _page({
  int sats = 125000,
  bool hidden = false,
  bool unfundedBoard = false,
  ArkMovementDisplayStatus status = ArkMovementDisplayStatus.successful,
  bool? incoming = true,
  List<ArkMovementDetailRowData> rows = const [],
  VoidCallback? onClose,
  Future<void> Function()? onRefresh,
}) => ArkMovementDetailsPage(
  data: ArkMovementDetailsData(
    title: ArkMovementDetailsTitle.board,
    incoming: incoming,
    sats: BigInt.from(sats),
    hidden: hidden,
    unfundedBoard: unfundedBoard,
    status: status,
    rows: rows,
  ),
  onClose: onClose ?? () {},
  onRefresh: onRefresh ?? () async {},
);

void main() {
  testWidgets('movement details displays a resolved status and names Close', (
    tester,
  ) async {
    var actions = 0;
    await mountArk(tester, _page(onClose: () => actions++));
    expect(find.text('+125,000'), findsOneWidget);
    expect(find.text('SATS'), findsOneWidget);
    expect(find.text('Completed'), findsOneWidget);
    expect(find.byTooltip('Close'), findsOneWidget);
    await tester.tap(find.byTooltip('Close'));
    expect(actions, 1);
  });

  testWidgets('hidden amounts and unfunded boards carry no sign', (
    tester,
  ) async {
    await mountArk(tester, _page(hidden: true), hideAmounts: true);
    expect(find.text('**'), findsOneWidget);
    await mountArk(tester, _page(unfundedBoard: true));
    expect(find.text('125,000'), findsOneWidget);
  });

  testWidgets('rows are labelled and typed rows act on tap', (tester) async {
    final taps = <String>[];
    await mountArk(
      tester,
      _page(
        status: ArkMovementDisplayStatus.unknown,
        rows: [
          ArkMovementDateRow(DateTime(2026, 12, 20, 19, 8)),
          ArkMovementTransactionRow(
            transactionId: '9f52dc08b371f4336f78a772bcf470ace23ae13404617ddcc0ade751a4074ef1',
            onShare: () => taps.add('txid'),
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
        '${DateFormat.yMMMd('en').format(DateTime(2026, 12, 20))}, '
        '${DateFormat.jm('en').format(DateTime(2026, 12, 20, 19, 8))}',
      ),
      findsOneWidget,
    );
    expect(find.text('To wallet'), findsOneWidget);
    expect(find.text('Ark'), findsOneWidget);
    expect(find.text('−1,500 sats'), findsOneWidget);
    expect(find.text('Outcome unknown'), findsOneWidget);
    await tester.tap(find.text('−1,500 sats'));
    // The identifier opens the app's own sheet, which shares it.
    await tester.tap(find.text('9f52dc0…4074ef1'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('SHARE'));
    expect(taps, ['fees', 'txid']);
  });

  testWidgets('an expiry payout says what became of the expired funds', (
    tester,
  ) async {
    for (final (notice, text) in [
      (
        ArkMovementDetailsNotice.payoutPending,
        'Expired, being paid out to your Bitcoin wallet',
      ),
      (
        ArkMovementDetailsNotice.payoutPaid,
        'Expired, paid out to your Bitcoin wallet',
      ),
      (ArkMovementDetailsNotice.payoutNone, 'Expired, too small to pay out'),
    ]) {
      await mountArk(
        tester,
        ArkMovementDetailsPage(
          data: ArkMovementDetailsData(
            title: ArkMovementDetailsTitle.expiryPayout,
            incoming: false,
            sats: BigInt.from(29940),
            hidden: false,
            unfundedBoard: false,
            status: ArkMovementDisplayStatus.pending,
            notice: notice,
            rows: const [],
          ),
          onClose: () {},
          onRefresh: () async {},
        ),
      );
      expect(find.text('EXPIRY PAYOUT'), findsOneWidget);
      expect(find.text(text), findsOneWidget);
    }
  });

  testWidgets('each status shows under the amount', (tester) async {
    for (final (status, text) in [
      (ArkMovementDisplayStatus.pending, 'Pending'),
      (ArkMovementDisplayStatus.successful, 'Completed'),
      (ArkMovementDisplayStatus.failed, 'Failed'),
    ]) {
      await mountArk(tester, _page(status: status));
      expect(find.text(text), findsOneWidget);
    }
  });

  testWidgets('pulling down refreshes', (tester) async {
    var refreshes = 0;
    await mountArk(tester, _page(onRefresh: () async => refreshes++));
    await tester.fling(find.text('+125,000'), const Offset(0, 400), 1000);
    await tester.pumpAndSettle();
    expect(refreshes, 1);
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
      hideAmounts: true,
    );
    expect(find.text('**'), findsNWidgets(2));
  });
}
