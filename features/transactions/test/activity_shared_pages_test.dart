import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/pages.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:transactions/generated/l10n/transactions_localizations.dart';
import 'package:transactions/src/presentation/blocs/export/export_transactions_cubit.dart';
import 'package:transactions/src/presentation/blocs/export/export_transactions_state.dart';
import 'package:transactions/src/presentation/blocs/transactions_cubit.dart';
import 'package:transactions/src/views/export_transactions_view.dart';
import 'package:transactions/src/views/transactions_view.dart';

class _HistoryCubit extends Mock implements TransactionsCubit {}

class _ExportCubit extends Mock implements ExportTransactionsCubit {}

void main() {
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
    final cubit = _HistoryCubit();
    when(() => cubit.stream).thenAnswer((_) => const Stream.empty());
    when(() => cubit.state)
        .thenReturn(const TransactionsState(transactions: []));
    await tester.pumpWidget(
      app(
        BlocProvider<TransactionsCubit>.value(
          value: cubit,
          child: TransactionsView(refreshWallets: (_) async {}),
        ),
      ),
    );

    final page = tester.widget<TransactionHistoryPage>(
      find.byType(TransactionHistoryPage),
    );
    expect(page.filters.map((filter) => filter.title), [
      'All',
      'Send',
      'Receive',
      'Swap',
      'Payjoin',
      'Sell',
      'Buy',
      'Withdraw',
      'Pay',
      'Funding',
      'Reward',
      'Refund',
    ]);
    await tester.tap(find.text('Send'));
    verify(() => cubit.setFilter(TransactionsFilter.send)).called(1);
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

  testWidgets('history View top-bar export opens ExportTransactionsSheet', (
    tester,
  ) async {
    final historyCubit = _HistoryCubit();
    final exportCubit = _ExportCubit();
    when(() => historyCubit.stream).thenAnswer((_) => const Stream.empty());
    when(() => historyCubit.state)
        .thenReturn(const TransactionsState(transactions: []));
    when(() => exportCubit.stream).thenAnswer((_) => const Stream.empty());
    when(() => exportCubit.state)
        .thenReturn(const ExportTransactionsState.initial());
    when(() => exportCubit.close()).thenAnswer((_) async {});
    when(() => exportCubit.exportCsv(start: null, end: null))
        .thenAnswer((_) async {});
    await tester.pumpWidget(
      app(
        BlocProvider<TransactionsCubit>.value(
          value: historyCubit,
          child: TransactionsView(
            refreshWallets: (_) async {},
            createExportCubit: () => exportCubit,
          ),
        ),
      ),
    );

    await tester.tap(find.byTooltip('Export CSV'));
    await tester.pumpAndSettle();

    expect(find.byType(ExportTransactionsSheet), findsOneWidget);
    await tester.tap(find.widgetWithText(BullButton, 'Export CSV'));
    verify(() => exportCubit.exportCsv(start: null, end: null)).called(1);
  });
}
