import 'package:bull_ui/bull_ui.dart';
import 'package:transactions_pages/transactions_pages.dart';
import 'package:flutter_test/flutter_test.dart';

import 'transactions_test_app.dart';

TransactionHistoryEntryRow _row({
  required TransactionHistoryTitle title,
  required TransactionHistoryNetwork network,
  required TransactionHistoryEntryStatus status,
  DateTime? time,
  bool walletScoped = false,
}) => TransactionHistoryEntryRow(
  rowKey: const ValueKey('row'),
  direction: .outgoing,
  title: title,
  network: network,
  signedSats: 75000,
  currencyAmount: null,
  labels: const [],
  status: status,
  time: time,
  walletScoped: walletScoped,
  amountDirection: null,
  highlightPendingIncoming: false,
  showFailedAmountSign: false,
  showDivider: false,
  onTap: () {},
);

Widget _host(Widget child, {required bool hideAmounts}) => wrapTransactionTheme(
  BullAmountScope(
    snapshot: BullAmountSnapshot(
      unit: .sats,
      hideAmounts: hideAmounts,
      isReady: true,
    ),
    writeUnit: (_) async => false,
    child: child,
  ),
);

void main() {
  testWidgets('a pending wallet row words its title, rail and state itself', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        _row(
          title: const .kind(.sent),
          network: .bitcoin,
          status: const .state(.pending),
        ),
        hideAmounts: false,
      ),
    );
    expect(find.text('Sent'), findsOneWidget);
    expect(find.text('Bitcoin · Pending'), findsOneWidget);
  });

  testWidgets('a settled row shows the time of day and announces its state', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final at = DateTime(2026, 12, 16, 9, 41);
    await tester.pumpWidget(
      _host(
        _row(
          title: const .kind(.boughtBitcoin),
          network: .exchange,
          status: .settled(.completed, at),
          time: at,
        ),
        hideAmounts: false,
      ),
    );
    expect(find.text('Bought bitcoin'), findsOneWidget);
    expect(find.textContaining('Exchange · '), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('Completed')), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('an order keeps the name the exchange gave its type', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        _row(
          title: const .text('Funding'),
          network: .exchange,
          status: const .order('Awaiting payment', failed: false),
        ),
        hideAmounts: false,
      ),
    );
    expect(find.text('Funding'), findsOneWidget);
    expect(find.text('Exchange · Awaiting payment'), findsOneWidget);
  });

  testWidgets('hidden amounts mask the row amount and keep its wording', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        _row(
          title: const .kind(.sent),
          network: .liquid,
          status: const .state(.failed),
        ),
        hideAmounts: true,
      ),
    );
    expect(find.text('75,000'), findsNothing);
    expect(find.textContaining('75'), findsNothing);
    expect(find.text('Liquid · Failed'), findsOneWidget);
  });
}
