import 'package:transactions_pages/transactions_pages.dart'
    show
        TransactionHistoryDirection,
        TransactionHistoryFiatBuilder,
        TransactionHistoryRow,
        TransactionHistoryRowData,
        TransactionHistoryStatusData,
        TransactionsLocalizations;
import 'package:bull_ui/testing.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart' show BitcoinUnit;

Widget _host({
  required int sats,
  TransactionHistoryFiatBuilder? fiat,
  BitcoinUnit unit = BitcoinUnit.sats,
  bool hideAmounts = false,
  TransactionHistoryDirection direction = TransactionHistoryDirection.outgoing,
}) => MaterialApp(
  theme: ThemeData(extensions: testBullExtensions),
  localizationsDelegates: const [
    TransactionsLocalizations.delegate,
    bullUiLocalizationsDelegate,
  ],
  home: Scaffold(
    body: BullAmountScope(
      snapshot: BullAmountSnapshot(
        unit: unit,
        hideAmounts: hideAmounts,
        isReady: true,
      ),
      writeUnit: (_) async => true,
      child: TransactionHistoryRow(
        TransactionHistoryRowData(
          key: const ValueKey('row'),
          direction: direction,
          signedSats: sats,
          fiat: fiat,
          networkLabel: '',
          status: const TransactionHistoryStatusData('Today'),
          onTap: () {},
        ),
        title: 'Sent',
      ),
    ),
  ),
);

Widget _quote(BuildContext context, TextStyle style) =>
    Text('12.34', style: style);

void main() {
  testWidgets('a fiat quote drops the unit and sits under the amount', (
    tester,
  ) async {
    await tester.pumpWidget(_host(sats: 250000, fiat: _quote));

    final amount = find.text('-250,000');
    expect(amount, findsOneWidget);
    expect(find.textContaining('sats'), findsNothing);
    expect(
      tester.getTopLeft(find.text('12.34')).dy,
      greaterThan(tester.getBottomLeft(amount).dy),
    );
    expect(tester.widget<Text>(amount).semanticsLabel, '-250,000 sats');
  });

  testWidgets('the unitless amount follows the BTC unit', (tester) async {
    await tester.pumpWidget(
      _host(
        sats: 250000,
        fiat: _quote,
        unit: BitcoinUnit.btc,
        direction: TransactionHistoryDirection.incoming,
      ),
    );

    expect(find.text('+0.0025'), findsOneWidget);
    expect(find.textContaining('BTC'), findsNothing);
  });

  testWidgets('a zero amount carries no sign', (tester) async {
    await tester.pumpWidget(_host(sats: 0, fiat: _quote));

    expect(find.text('0'), findsOneWidget);
  });

  testWidgets('hidden amounts are masked without a unit', (tester) async {
    await tester.pumpWidget(
      _host(sats: 250000, fiat: _quote, hideAmounts: true),
    );

    expect(find.textContaining('250'), findsNothing);
    expect(
      tester.widget<Text>(find.text('**')).semanticsLabel,
      'Amount hidden',
    );
  });

  testWidgets('without a fiat quote the row keeps its unit', (tester) async {
    await tester.pumpWidget(_host(sats: 250000));

    expect(find.text('-250,000 SATS', findRichText: true), findsOneWidget);
    expect(find.text('12.34'), findsNothing);
  });
}
