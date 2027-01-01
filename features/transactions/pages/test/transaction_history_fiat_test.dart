import 'package:transactions_pages/transactions_pages.dart'
    show
        TransactionHistoryDirection,
        TransactionHistoryRow,
        TransactionHistoryRowData,
        TransactionHistoryStatusData,
        TransactionsLocalizations;
import 'package:bull_ui/testing.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart' show BitcoinUnit;

void main() {
  for (final (locale, sign) in [('en', '-'), ('fi', '−')]) {
    testWidgets('fiat and wallet debits use the same $locale sign', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(extensions: testBullExtensions),
          locale: Locale(locale),
          supportedLocales: const [Locale('en'), Locale('fi')],
          localizationsDelegates: const [
            TransactionsLocalizations.delegate,
            ...bullUiLocalizationsDelegates,
          ],
          home: Scaffold(
            body: BullAmountScope(
              snapshot: const BullAmountSnapshot(
                unit: BitcoinUnit.sats,
                hideAmounts: false,
                isReady: true,
              ),
              writeUnit: (_) async => true,
              child: Column(
                children: [
                  BullAmount.signedSats(-250, interactive: false),
                  TransactionHistoryRow(
                    TransactionHistoryRowData(
                      key: const ValueKey('fiat'),
                      direction: .outgoing,
                      currencyAmount: const (magnitude: '250', code: 'CAD'),
                      networkLabel: 'Exchange',
                      status: const TransactionHistoryStatusData('Today'),
                      onTap: () {},
                    ),
                    title: 'Sold',
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      expect(find.text('${sign}250 SATS', findRichText: true), findsOneWidget);
      expect(find.text('${sign}250 CAD', findRichText: true), findsOneWidget);
    });
  }

  Widget buildRow({BullAmountScope? Function(Widget child)? wrap}) {
    final row = TransactionHistoryRow(
      TransactionHistoryRowData(
        key: const ValueKey('row'),
        direction: TransactionHistoryDirection.exchange,
        currencyAmount: const (magnitude: '250.00', code: 'CAD'),
        networkLabel: 'Funding',
        status: const TransactionHistoryStatusData('Today'),
        onTap: () {},
      ),
      title: 'Funding',
    );
    return MaterialApp(
      theme: ThemeData(extensions: testBullExtensions),
      localizationsDelegates: const [
        TransactionsLocalizations.delegate,
        bullUiLocalizationsDelegate,
      ],
      home: Scaffold(body: wrap == null ? row : wrap(row)),
    );
  }

  testWidgets(
    'hides fiat amount with currency when BullAmountScope is absent',
    (tester) async {
      await tester.pumpWidget(buildRow());
      expect(find.text('** CAD'), findsOneWidget);
      expect(find.text('250.00 CAD', findRichText: true), findsNothing);
    },
  );

  testWidgets('hides fiat amount with currency when hideAmounts is true', (
    tester,
  ) async {
    await tester.pumpWidget(
      buildRow(
        wrap: (child) => BullAmountScope(
          snapshot: const BullAmountSnapshot(
            unit: BitcoinUnit.sats,
            hideAmounts: true,
            isReady: true,
          ),
          writeUnit: (_) async => true,
          child: child,
        ),
      ),
    );
    expect(find.text('** CAD'), findsOneWidget);
    expect(find.text('250.00 CAD', findRichText: true), findsNothing);
  });

  testWidgets('shows fiat amount when hideAmounts is false', (tester) async {
    await tester.pumpWidget(
      buildRow(
        wrap: (child) => BullAmountScope(
          snapshot: const BullAmountSnapshot(
            unit: BitcoinUnit.sats,
            hideAmounts: false,
            isReady: true,
          ),
          writeUnit: (_) async => true,
          child: child,
        ),
      ),
    );
    expect(find.text('250.00 CAD', findRichText: true), findsOneWidget);
  });
}
