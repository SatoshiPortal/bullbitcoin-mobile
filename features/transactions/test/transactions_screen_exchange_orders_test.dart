import 'dart:async';

import 'package:transactions_pages/transactions_pages.dart';
import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart'
    show
        BullFadingLinearProgress,
        BullText,
        BullThemeX,
        bullUiLocalizationsDelegate;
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
    when(() => read.watch(walletId: any(named: 'walletId'))).thenAnswer((
      _,
    ) async* {
      reads++;
      yield Ok(
        TransactionHistory(transactions: [], exchangeOrders: exchangeOrders),
      );
    });
  }

  Future<void> pumpScreen(
    WidgetTester tester, {
    bool settle = true,
    AppThemeType theme = AppThemeType.light,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.themeData(theme),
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
    if (settle) await tester.pumpAndSettle();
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

  for (final theme in [AppThemeType.light, AppThemeType.dark]) {
    testWidgets(
      'cold preview uses the existing syncing Activity state in ${theme.name}',
      (tester) async {
        final activityProgress = find.descendant(
          of: find.byWidgetPredicate(
            (widget) =>
                widget is Semantics && widget.child is BullFadingLinearProgress,
          ),
          matching: find.byType(BullFadingLinearProgress),
        );
        answer(const ExchangeOrdersMerged());
        final history =
            StreamController<Result<TransactionHistory, TransactionFailure>>();
        addTearDown(() => unawaited(history.close()));
        when(() => read.watch(walletId: null))
            .thenAnswer((_) => history.stream);
        var settled = false;
        unawaited(cubit.loadTxs().then((_) => settled = true));
        await pumpScreen(tester, settle: false, theme: theme);
        history.add(
          Ok(
            TransactionHistory(
              transactions: [
                Transaction(
                  order: Order.buy(
                    orderId: 'first-page',
                    orderType: OrderType.buy,
                    message: OrderMessage(code: '', message: ''),
                    orderNumber: 1,
                    payinAmount: 100,
                    payinCurrency: 'CAD',
                    payoutAmount: 0.001,
                    payoutCurrency: 'BTC',
                    payinMethod: OrderPaymentMethod.cadBalance,
                    payoutMethod: OrderPaymentMethod.bitcoin,
                    orderStatus: OrderStatus.completed,
                    payinStatus: OrderPayinStatus.completed,
                    payoutStatus: OrderPayoutStatus.completed,
                    createdAt: DateTime.utc(2026),
                    isTestnet: false,
                  ),
                ),
              ],
              exchangeOrders: const ExchangeOrdersPartial(),
            ),
          ),
        );
        await tester.pump();
        final page = tester.widget<TransactionHistoryPage>(
          find.byType(TransactionHistoryPage),
        );
        expect(page.itemsByDay?.values.single, hasLength(1));
        expect(page.notice, isNull);
        expect(
          tester.widget<BullFadingLinearProgress>(activityProgress).trigger,
          isTrue,
        );
        expect(find.text(_notice), findsNothing);

        history.add(
          const Ok(
            TransactionHistory(
              transactions: [],
              exchangeOrders: ExchangeOrdersUnavailable(
                ExchangeNetworkFailure(),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(settled, isTrue);
        expect(
          tester
              .widget<TransactionHistoryPage>(
                find.byType(TransactionHistoryPage),
              )
              .hasActivity,
          isFalse,
        );
        expect(
          tester.widget<BullFadingLinearProgress>(activityProgress).trigger,
          isFalse,
        );
        expect(find.text(_notice), findsOneWidget);
      },
    );
  }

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
