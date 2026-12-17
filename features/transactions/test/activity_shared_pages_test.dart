import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/pages.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:primitives/primitives.dart';
import 'package:transactions/generated/l10n/transactions_localizations.dart';
import 'package:transactions/src/views/export_transactions_view.dart';
import 'package:transactions/src/views/transactions_view.dart';
import 'package:transactions/testing.dart';

class _HistoryCubit extends Mock implements TransactionsCubit {}

class _ExportCubit extends Mock implements ExportTransactionsCubit {}

void main() {
  setUpAll(() => registerFallbackValue(TransactionsFilter.all));
  Widget app(Widget home) => MaterialApp(
    theme: AppTheme.themeData(AppThemeType.light),
    localizationsDelegates: [
      bullUiLocalizationsDelegate,
      ...TransactionsLocalizations.localizationsDelegates,
    ],
    supportedLocales: TransactionsLocalizations.supportedLocales,
    home: home,
  );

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
    await tester.tap(find.text('Send'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Buy'));
    await tester.pumpAndSettle();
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
      isFalse,
    );
    verifyNever(() => cubit.setFilter(any()));
    await tester.ensureVisible(find.text('Reset'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reset'));
    await tester.pumpAndSettle();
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
    verifyNever(() => cubit.setFilter(any()));
    await tester.tap(find.text('Send'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Apply'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();
    verify(() => cubit.setFilter(TransactionsFilter.send)).called(1);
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

  testWidgets('export View mounts the shared page and dispatches CSV export', (
    tester,
  ) async {
    final cubit = _ExportCubit();
    when(() => cubit.stream).thenAnswer((_) => const Stream.empty());
    when(() => cubit.state).thenReturn(const ExportTransactionsState.initial());
    when(() => cubit.exportCsv(start: null, end: null))
        .thenAnswer((_) async {});
    await tester.pumpWidget(
      app(
        BlocProvider<ExportTransactionsCubit>.value(
          value: cubit,
          child: const ExportTransactionsView(),
        ),
      ),
    );

    expect(find.byType(ExportTransactionsPage), findsOneWidget);
    await tester.tap(find.widgetWithText(BullButton, 'Export CSV'));
    verify(() => cubit.exportCsv(start: null, end: null)).called(1);
  });
}
