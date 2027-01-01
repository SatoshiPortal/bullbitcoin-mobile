import 'package:transactions_pages/transactions_pages.dart';
import 'package:bitcoin_price/testing.dart';
import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:primitives/primitives.dart';
import 'package:swaps/swaps.dart';
import 'package:transactions/src/views/export_transactions_view.dart';
import 'package:transactions/src/views/transactions_view.dart';
import 'package:transactions/testing.dart';

class _HistoryCubit extends Mock implements TransactionsCubit {}

class _ExportCubit extends Mock implements ExportTransactionsCubit {}

void main() {
  setUpAll(() => registerFallbackValue(const <TransactionsFilter>{}));
  Widget app(Widget home) => MultiBlocProvider(
    providers: [BitcoinPriceFixture.prices()],
    child: MaterialApp(
      theme: AppTheme.themeData(AppThemeType.light),
      localizationsDelegates: [
        TransactionsLocalizations.delegate,
        bullUiLocalizationsDelegate,
        ...TransactionsLocalizations.localizationsDelegates,
      ],
      supportedLocales: TransactionsLocalizations.supportedLocales,
      home: home,
    ),
  );

  testWidgets('rows from elsewhere sit among the wallets and obey filters', (
    tester,
  ) async {
    Transaction sent(String txId, DateTime? at) => Transaction(
      walletTransaction: WalletTransaction(
        walletId: 'wallet',
        network: BitcoinNetwork.mainnet,
        direction: WalletTransactionDirection.outgoing,
        status: at == null
            ? WalletTransactionStatus.pending
            : WalletTransactionStatus.confirmed,
        confirmationTime: at,
        txId: txId,
        amountSat: 1000,
        feeSat: 1,
        vsize: 1,
        inputs: const [],
        outputs: const [],
        isRbf: false,
      ),
    );
    OtherActivity other(
      String id,
      DateTime? at,
      OtherActivityFlow flow, {
      String? txId,
    }) => OtherActivity(
      id: id,
      at: at,
      flow: flow,
      transactionId: txId,
      row: (_, {required flow, required labels, required showDivider}) =>
          Text('$id ${flow.name}'),
    );
    final cubit = _HistoryCubit();
    when(() => cubit.stream).thenAnswer((_) => const Stream.empty());
    Future<void> pump(Set<TransactionsFilter> filters) async {
      when(() => cubit.state).thenReturn(
        TransactionsState(
          transactions: [
            sent('board', DateTime(2026, 5, 2, 9)),
            sent('plain', DateTime(2026, 5, 2, 8)),
          ],
          filters: filters,
        ),
      );
      await tester.pumpWidget(
        app(
          BlocProvider<TransactionsCubit>.value(
            value: cubit,
            child: TransactionsView(
              key: ValueKey(filters),
              refreshWallets: (_) async {},
              openReceive: (_) {},
              openBuy: (_) {},
              otherActivity: (builder) => Builder(
                builder: (context) => builder(context, [
                  other('pending', null, OtherActivityFlow.incoming),
                  other(
                    'boarded',
                    DateTime(2026, 5, 2, 10),
                    OtherActivityFlow.outgoing,
                    txId: 'board',
                  ),
                  other(
                    'old',
                    DateTime(2026, 5, 2, 7),
                    OtherActivityFlow.outgoing,
                  ),
                ]),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    await pump(const {TransactionsFilter.all});
    double top(Finder finder) => tester.getTopLeft(finder).dy;
    final plain = find.byType(TransactionHistoryEntryRow);
    // The wallet's side of the Board gives way to the one transfer.
    expect(plain, findsOneWidget);
    final boarded = find.text('boarded own');
    expect(top(find.text('pending incoming')), lessThan(top(boarded)));
    expect(top(boarded), lessThan(top(plain)));
    expect(top(plain), lessThan(top(find.text('old outgoing'))));

    await pump(const {TransactionsFilter.receive});
    expect(find.text('pending incoming'), findsOneWidget);
    expect(boarded, findsNothing);
    expect(find.text('old outgoing'), findsNothing);
  });

  testWidgets('history View mounts the shared page with its live filters', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(402, 874);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final cubit = _HistoryCubit();
    when(() => cubit.stream).thenAnswer((_) => const Stream.empty());
    when(() => cubit.state).thenReturn(
      const TransactionsState(
        transactions: [
          Transaction(
            walletTransaction: WalletTransaction(
              walletId: 'wallet',
              network: BitcoinNetwork.mainnet,
              direction: WalletTransactionDirection.outgoing,
              status: WalletTransactionStatus.pending,
              txId: 'send',
              amountSat: 1000,
              feeSat: 1,
              vsize: 1,
              inputs: [],
              outputs: [],
              isRbf: false,
            ),
          ),
        ],
      ),
    );
    await tester.pumpWidget(
      app(
        BlocProvider<TransactionsCubit>.value(
          value: cubit,
          child: TransactionsView(
            refreshWallets: (_) async {},
            openReceive: (_) {},
            openBuy: (_) {},
          ),
        ),
      ),
    );

    await tester.pumpAndSettle();
    expect(find.byType(TransactionHistoryPage), findsOneWidget);
    expect(
      tester
          .widget<TransactionHistoryPage>(find.byType(TransactionHistoryPage))
          .hasActivity,
      isTrue,
    );
    expect(find.byTooltip('Export CSV'), findsNothing);
    expect(find.text('ACTIVITY'), findsOneWidget);
    await tester.tap(find.byTooltip('Filters'));
    await tester.pumpAndSettle();
    expect(find.byType(BullBottomSheet), findsOneWidget);
    expect(find.text('Apply'), findsNothing);
    await tester.tap(find.text('Send'));
    await tester.pumpAndSettle();
    verify(() => cubit.setFilters(const {TransactionsFilter.send})).called(1);
    await tester.tap(find.text('Buy'));
    await tester.pumpAndSettle();
    verify(
      () => cubit.setFilters(const {
        TransactionsFilter.send,
        TransactionsFilter.buy,
      }),
    ).called(1);
    expect(
      tester
          .getSemantics(find.text('Buy'))
          .flagsCollection
          .isSelected
          .toBoolOrNull(),
      isTrue,
    );
    expect(
      tester
          .getSemantics(find.text('Send'))
          .flagsCollection
          .isSelected
          .toBoolOrNull(),
      isTrue,
    );
    await tester.ensureVisible(find.text('RESET'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('RESET'));
    await tester.pumpAndSettle();
    verify(() => cubit.setFilters(const {})).called(1);
    expect(find.byType(BullBottomSheet), findsOneWidget);
    await tester.ensureVisible(find.text('All'));
    await tester.pumpAndSettle();
    expect(
      tester
          .getSemantics(find.text('All'))
          .flagsCollection
          .isSelected
          .toBoolOrNull(),
      isTrue,
    );
    expect(
      tester
          .getSemantics(find.text('Send'))
          .flagsCollection
          .isSelected
          .toBoolOrNull(),
      isFalse,
    );
    expect(
      tester
          .getSemantics(find.text('Buy'))
          .flagsCollection
          .isSelected
          .toBoolOrNull(),
      isFalse,
    );
  });

  testWidgets('empty activity disables filters and opens both destinations', (
    tester,
  ) async {
    final cubit = _HistoryCubit();
    when(() => cubit.stream).thenAnswer((_) => const Stream.empty());
    when(() => cubit.state)
        .thenReturn(const TransactionsState(transactions: []));
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => BlocProvider<TransactionsCubit>.value(
            value: cubit,
            child: TransactionsView(
              refreshWallets: (_) async {},
              openReceive: (context) => context.push('/receive'),
              openBuy: (context) => context.push('/buy'),
            ),
          ),
        ),
        GoRoute(
          path: '/receive',
          builder: (_, _) => const Text('Receive destination'),
        ),
        GoRoute(path: '/buy', builder: (_, _) => const Text('Buy destination')),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      MaterialApp.router(
        routerConfig: router,
        theme: AppTheme.themeData(AppThemeType.dark),
        localizationsDelegates: const [
          TransactionsLocalizations.delegate,
          bullUiLocalizationsDelegate,
          ...TransactionsLocalizations.localizationsDelegates,
        ],
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('No activity yet'), findsOneWidget);
    final filter = find.bySemanticsLabel('Filters');
    expect(
      tester.getSemantics(filter).flagsCollection.isEnabled.toBoolOrNull(),
      isFalse,
    );
    await tester.tap(filter);
    await tester.pumpAndSettle();
    expect(find.byType(BullBottomSheet), findsNothing);
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await tester.tap(find.bySemanticsLabel('Receive'));
    await tester.pumpAndSettle();
    expect(find.text('Receive destination'), findsOneWidget);
    router.pop();
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('Buy Bitcoin'));
    await tester.pumpAndSettle();
    expect(find.text('Buy destination'), findsOneWidget);
  });

  testWidgets('ongoing swaps share the 16 dp activity row rail', (
    tester,
  ) async {
    final cubit = _HistoryCubit();
    when(() => cubit.stream).thenAnswer((_) => const Stream.empty());
    when(() => cubit.state).thenReturn(
      TransactionsState(
        transactions: [
          Transaction(
            swap: Swap.lnSend(
              id: 'ongoing-swap',
              keyIndex: 0,
              type: SwapType.liquidToLightning,
              status: SwapStatus.pending,
              network: LiquidNetwork.mainnet,
              creationTime: DateTime(2026),
              sendWalletId: 'liquid-wallet',
              invoice: 'fixture',
              paymentAddress: 'fixture',
              paymentAmount: 10000,
              sendTxid: 'broadcast-lockup',
            ),
          ),
          const Transaction(
            walletTransaction: WalletTransaction(
              walletId: 'bitcoin-wallet',
              network: BitcoinNetwork.mainnet,
              direction: WalletTransactionDirection.outgoing,
              status: WalletTransactionStatus.pending,
              txId: 'send',
              amountSat: 1000,
              feeSat: 1,
              vsize: 1,
              inputs: [],
              outputs: [],
              isRbf: false,
            ),
          ),
        ],
      ),
    );
    await tester.pumpWidget(
      app(
        BlocProvider<TransactionsCubit>.value(
          value: cubit,
          child: TransactionsView(
            refreshWallets: (_) async {},
            openReceive: (_) {},
            openBuy: (_) {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final rail = tester.getTopLeft(find.text('Sent')).dx;
    expect(rail, 16);
    expect(tester.getTopLeft(find.byIcon(Icons.swap_horiz)).dx, rail);
    expect(
      tester.getTopLeft(find.textContaining('These swaps are currently')).dx,
      rail,
    );
    expect(tester.getTopLeft(find.text('Lightning payment')).dx, rail);
  });

  testWidgets('export sheet mounts and dispatches CSV export', (tester) async {
    final semantics = tester.ensureSemantics();
    final cubit = _ExportCubit();
    when(() => cubit.stream).thenAnswer((_) => const Stream.empty());
    when(() => cubit.state).thenReturn(const ExportTransactionsState.initial());
    when(() => cubit.close()).thenAnswer((_) async {});
    when(() => cubit.exportCsv(start: null, end: null))
        .thenAnswer((_) async {});
    await tester.pumpWidget(
      app(
        Builder(
          builder: (context) => TextButton(
            onPressed: () =>
                showExportTransactionsSheet(context, createCubit: () => cubit),
            child: const Text('Open export'),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open export'));
    await tester.pumpAndSettle();

    expect(find.byType(ExportTransactionsSheet), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Export CSV'));
    verify(() => cubit.exportCsv(start: null, end: null)).called(1);
    semantics.dispose();
  });

  testWidgets(
    'export date picker stays open when selecting a year and applies date on confirm',
    (tester) async {
      final semantics = tester.ensureSemantics();
      final historyCubit = _HistoryCubit();
      final exportCubit = _ExportCubit();
      when(() => historyCubit.stream).thenAnswer((_) => const Stream.empty());
      when(() => historyCubit.state)
          .thenReturn(const TransactionsState(transactions: []));
      when(() => exportCubit.stream).thenAnswer((_) => const Stream.empty());
      when(() => exportCubit.state)
          .thenReturn(const ExportTransactionsState.initial());
      when(() => exportCubit.close()).thenAnswer((_) async {});
      when(
        () => exportCubit.exportCsv(
          start: any(named: 'start'),
          end: any(named: 'end'),
        ),
      ).thenAnswer((_) async {});
      await tester.pumpWidget(
        app(
          BlocProvider<TransactionsCubit>.value(
            value: historyCubit,
            child: TransactionsView(
              refreshWallets: (_) async {},
              openReceive: (_) {},
              openBuy: (_) {},
              createExportCubit: () => exportCubit,
              openExportOnMount: true,
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();

      await tester.tap(find.text('Start date'));
      await tester.pumpAndSettle();
      expect(find.byType(CalendarDatePicker), findsOneWidget);

      // Open the year selector via the header button and pick an earlier year.
      final now = DateTime.now();
      final targetYear = now.year - 2;
      await tester.tap(find.textContaining('${now.year}'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('$targetYear'));
      await tester.pumpAndSettle();

      // Sheet must remain open after choosing a year so the user can pick month/day.
      expect(find.byType(CalendarDatePicker), findsOneWidget);
      await tester.tap(find.text('15'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();

      expect(find.byType(CalendarDatePicker), findsNothing);
      await tester.tap(find.bySemanticsLabel('Export CSV'));
      final captured =
          verify(
                () => exportCubit.exportCsv(
                  start: captureAny(named: 'start'),
                  end: null,
                ),
              ).captured.single
              as DateTime?;
      expect(captured?.year, targetYear);
      expect(captured?.day, 15);
      semantics.dispose();
    },
  );

  testWidgets('loadOnReady triggers loadTxs after route transition settles', (
    tester,
  ) async {
    final cubit = _HistoryCubit();
    when(() => cubit.stream).thenAnswer((_) => const Stream.empty());
    when(() => cubit.state)
        .thenReturn(const TransactionsState(transactions: []));
    when(() => cubit.loadTxs()).thenAnswer((_) async {});
    await tester.pumpWidget(
      app(
        Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.of(context).push(
              PageRouteBuilder<void>(
                transitionDuration: const Duration(milliseconds: 300),
                pageBuilder: (_, _, _) => BlocProvider<TransactionsCubit>.value(
                  value: cubit,
                  child: TransactionsView(
                    refreshWallets: (_) async {},
                    openReceive: (_) {},
                    openBuy: (_) {},
                    loadOnReady: true,
                  ),
                ),
              ),
            ),
            child: const Text('Open history'),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open history'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    verifyNever(() => cubit.loadTxs());

    await tester.pumpAndSettle();
    verify(() => cubit.loadTxs()).called(1);
  });

  testWidgets(
    'openExportOnMount opens ExportTransactionsSheet and loads history',
    (tester) async {
      final historyCubit = _HistoryCubit();
      final exportCubit = _ExportCubit();
      when(() => historyCubit.stream).thenAnswer((_) => const Stream.empty());
      when(() => historyCubit.state)
          .thenReturn(const TransactionsState(transactions: []));
      when(() => historyCubit.loadTxs()).thenAnswer((_) async {});
      when(() => exportCubit.stream).thenAnswer((_) => const Stream.empty());
      when(() => exportCubit.state)
          .thenReturn(const ExportTransactionsState.initial());
      when(() => exportCubit.close()).thenAnswer((_) async {});
      await tester.pumpWidget(
        app(
          Builder(
            builder: (context) => TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => BlocProvider<TransactionsCubit>.value(
                    value: historyCubit,
                    child: TransactionsView(
                      refreshWallets: (_) async {},
                      openReceive: (_) {},
                      openBuy: (_) {},
                      createExportCubit: () => exportCubit,
                      loadOnReady: true,
                      openExportOnMount: true,
                    ),
                  ),
                ),
              ),
              child: const Text('Open export history'),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open export history'));
      await tester.pumpAndSettle();

      expect(find.byType(ExportTransactionsSheet), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 450));
      verify(() => historyCubit.loadTxs()).called(1);
    },
  );
}
