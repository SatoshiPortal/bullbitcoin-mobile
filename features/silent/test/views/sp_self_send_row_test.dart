import 'package:silent_pages/silent_pages.dart'
    show
        SilentLocalizations,
        SpTransactionDirectionDisplay,
        SpTransactionStatusDisplay,
        SpWalletDetailPage;
import 'package:transactions_pages/transactions_pages.dart'
    show TransactionHistoryRow, TransactionsLocalizations;
import 'package:bull_ui/bull_ui.dart'
    show BullAmountScope, BullAmountSnapshot, bullUiLocalizationsDelegate;
import 'package:bull_ui/testing.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:primitives/primitives.dart';
import 'package:silent/src/domain/entities/sp_payment.dart';
import 'package:silent/src/views/sp_wallet_detail_view.dart';

import '../sp_cubit_harness.dart';
import '../sp_test_streams.dart';

void main() {
  testWidgets('the self-send presenter normalizes signed input and masks it', (
    tester,
  ) async {
    Future<void> pump({required bool hidden}) => tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: testBullExtensions),
        localizationsDelegates: const [
          SilentLocalizations.delegate,
          TransactionsLocalizations.delegate,
          bullUiLocalizationsDelegate,
        ],
        home: Scaffold(
          body: BullAmountScope(
            snapshot: BullAmountSnapshot(
              unit: BitcoinUnit.sats,
              hideAmounts: hidden,
              isReady: true,
            ),
            writeUnit: (_) async => true,
            child: SpWalletDetailPage(
              balance: const SizedBox.shrink(),
              isLoading: false,
              historyByDay: {
                DateUtils.dateOnly(DateTime.now()).millisecondsSinceEpoch: [
                  (
                    id: 'self-send',
                    direction: SpTransactionDirectionDisplay.selfSend,
                    status: SpTransactionStatusDisplay.unconfirmed,
                    hasSpOutput: false,
                    amountSat: -2000,
                    timestamp: null,
                    onTap: () {},
                  ),
                ],
              },
              onRefresh: () async {},
              onBack: () {},
              onSettings: () {},
              onCoins: () {},
              onScan: () {},
              onHeaderValidation: () {},
              onReceive: () {},
              onSend: () {},
            ),
          ),
        ),
      ),
    );

    await pump(hidden: false);
    expect(find.text('2,000 SATS', findRichText: true), findsOneWidget);
    expect(find.text('-2,000 sats'), findsNothing);
    expect(
      find.textContaining(RegExp('[-−]2,000 SATS'), findRichText: true),
      findsNothing,
    );

    await pump(hidden: true);
    expect(find.text('** sats'), findsOneWidget);
    expect(find.textContaining('2,000', findRichText: true), findsNothing);
    expect(find.bySemanticsLabel(RegExp('2,000')), findsNothing);
  });

  testWidgets('a self-send is shown as a neutral wallet movement', (
    tester,
  ) async {
    final harness = SpCubitHarness();
    when(() => harness.watchUsecase.execute())
        .thenAnswer((_) => openSpNotificationStream());
    when(() => harness.loadUsecase.execute()).thenAnswer(
      (_) async => Ok(
        spWalletData(
          history: [
            SpPayment(
              txid: 'ab' * 32,
              direction: SpPaymentDirection.selfSend,
              status: SpPaymentStatus.unconfirmed,
              amountSat: Sats.fromInt(2000),
            ),
          ],
        ),
      ),
    );
    final cubit = harness.build();
    addTearDown(cubit.close);
    await cubit.load();

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: testBullExtensions),
        localizationsDelegates: const [
          SilentLocalizations.delegate,
          TransactionsLocalizations.delegate,
          bullUiLocalizationsDelegate,
          ...SilentLocalizations.localizationsDelegates,
        ],
        supportedLocales: SilentLocalizations.supportedLocales,
        home: BullAmountScope(
          snapshot: const BullAmountSnapshot(
            unit: BitcoinUnit.sats,
            hideAmounts: false,
            isReady: true,
          ),
          writeUnit: (_) async => true,
          child: BlocProvider.value(
            value: cubit,
            child: SpWalletDetailView(
              exitRedirectPath: '/',
              balanceBuilder: (_, _) => const SizedBox.shrink(),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    final row = find.byType(TransactionHistoryRow);
    expect(row, findsOneWidget);
    expect(
      find.descendant(
        of: row,
        matching: find.text('2,000 SATS', findRichText: true),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(of: row, matching: find.text('Self-send')),
      findsOneWidget,
    );
    expect(find.descendant(of: row, matching: find.text('Sent')), findsNothing);
  });
}
