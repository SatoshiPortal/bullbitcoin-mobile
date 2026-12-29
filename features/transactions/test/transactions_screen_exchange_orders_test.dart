import 'package:transactions_pages/transactions_pages.dart';
import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart'
    show BullText, BullThemeX, bullUiLocalizationsDelegate;
import 'package:exchange/exchange.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:primitives/primitives.dart';
import 'package:transactions/src/views/transactions_view.dart';
import 'package:transactions/src/widgets/exchange_order_warning.dart';
import 'package:transactions/testing.dart';

class _Read extends Mock implements GetTransactionsUsecase {}

class _Labels extends Mock implements RefreshTransactionLabelsUsecase {}

const _notice = 'Exchange orders could not be loaded.';

void main() {
  late _Read read;
  late TransactionsCubit cubit;
  late int reads;

  void answer(ExchangeOrdersInHistory exchangeOrders) {
    when(
      () => read.execute(
        walletId: any(named: 'walletId'),
        exchangeOrdersMode: ExchangeOrdersMode.cachedOnly,
      ),
    ).thenAnswer(
      (_) async => const Ok(
        TransactionHistory(
          transactions: [],
          exchangeOrders: ExchangeOrdersPending(),
        ),
      ),
    );
    when(
      () => read.execute(
        walletId: any(named: 'walletId'),
        sync: any(named: 'sync'),
      ),
    ).thenAnswer((_) async {
      reads++;
      return Ok(
        TransactionHistory(transactions: [], exchangeOrders: exchangeOrders),
      );
    });
  }

  Future<void> pumpScreen(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.themeData(AppThemeType.light),
        localizationsDelegates: [
          TransactionsLocalizations.delegate,
          bullUiLocalizationsDelegate,
          ...TransactionsLocalizations.localizationsDelegates,
        ],
        supportedLocales: TransactionsLocalizations.supportedLocales,
        home: BlocProvider.value(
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
  }

  setUp(() {
    reads = 0;
    read = _Read();
    cubit = TransactionsCubit(
      getTransactionsUsecase: read,
      refreshTransactionLabelsUsecase: _Labels(),
      watchStartedWalletSyncsUsecase: const Stream.empty(),
      watchFinishedWalletSyncsUsecase: const Stream.empty(),
    );
  });

  tearDown(() => cubit.close());

  testWidgets('a failed order read shows the notice, and Retry reloads', (
    tester,
  ) async {
    answer(const ExchangeOrdersUnavailable(ExchangeNetworkFailure()));
    await cubit.loadTxs();
    await pumpScreen(tester);

    expect(find.text(_notice), findsOneWidget);
    expect(find.byType(ExchangeOrderWarning), findsNothing);
    final error = tester.widget<BullText>(
      find.ancestor(of: find.text(_notice), matching: find.byType(BullText)),
    );
    expect(error.color, tester.element(find.text(_notice)).bull.error);
    expect(reads, 1);

    answer(const ExchangeOrdersMerged());
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();

    expect(reads, 2);
    expect(find.text(_notice), findsNothing);
  });

  testWidgets('stale orders use an amber warning with a working Retry', (
    tester,
  ) async {
    answer(const ExchangeOrdersStale(ExchangeNetworkFailure()));
    await cubit.loadTxs();
    await pumpScreen(tester);
    expect(find.text(_notice), findsNothing);
    expect(
      find.text('Showing cached exchange orders — couldn’t refresh.'),
      findsOneWidget,
    );
    final warning = find.byType(ExchangeOrderWarning);
    final decoration =
        tester
                .widget<Container>(
                  find.descendant(
                    of: warning,
                    matching: find.byWidgetPredicate(
                      (widget) =>
                          widget is Container &&
                          widget.decoration is BoxDecoration,
                    ),
                  ),
                )
                .decoration
            as BoxDecoration;
    expect(decoration.color, tester.element(warning).bull.warningContainer);
    answer(const ExchangeOrdersMerged());
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(reads, 2);
    expect(warning, findsNothing);
  });

  for (final quiet in const <ExchangeOrdersInHistory>[
    ExchangeOrdersPending(),
    ExchangeOrdersMerged(),
    ExchangeOrdersNoAccount(),
    ExchangeOrdersNotOffered(),
  ]) {
    testWidgets('${quiet.runtimeType} shows no notice', (tester) async {
      answer(quiet);
      await cubit.loadTxs();
      await pumpScreen(tester);

      expect(find.text(_notice), findsNothing);
    });
  }
}
