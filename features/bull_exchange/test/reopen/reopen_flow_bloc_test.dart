import 'dart:async';

import 'package:bull_exchange/bull_exchange.dart' show ExchangeLocalizations;
import 'package:bull_exchange/src/buy/views/buy_review_view.dart';
import 'package:bull_exchange/src/payin/payin_spend_calls.dart';
import 'package:bull_exchange/src/reopen/presentation/reopen_flow.dart';
import 'package:bull_exchange/src/reopen/presentation/reopen_flow_bloc.dart';
import 'package:bull_exchange/src/reopen/reopen_flow_shell.dart';
import 'package:bull_payjoin/bull_payjoin.dart';
import 'package:bull_ui/bull_ui.dart'
    show BullAmountScope, BullAmountSnapshot, bullUiLocalizationsDelegate;
import 'package:bull_ui/testing.dart';
import 'package:clock/clock.dart';
import 'package:exchange/exchange.dart';
import 'package:exchange/steps.dart';
import 'package:exchange/testing.dart';
import 'package:fees/fees.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:labels/labels.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:primitives/primitives.dart';
import 'package:spend/spend.dart';

import '../sell/sell_fixtures.dart';
import 'reopen_fixtures.dart';

class _Orders extends Mock implements ExchangeOrders {}

class _Spend extends Mock implements Spend {}

class _Fees extends Mock implements Fees {}

class _PayjoinPolicy extends Mock implements PayjoinPolicyAccess {}

class _PayjoinSender extends Mock implements PayjoinSender {}

class _PayjoinSessions extends Mock implements PayjoinSessions {}

class _Labels extends Mock implements Labels {}

final PayinWalletServices _wallets = (
  spend: _Spend(),
  fees: _Fees(),
  payjoinPolicy: _PayjoinPolicy(),
  payjoinSender: _PayjoinSender(),
  payjoinSessions: _PayjoinSessions(),
  labels: _Labels(),
  coins: (_) async => null,
);

void main() {
  late _Orders orders;
  setUp(() => orders = _Orders());

  ReopenFlowBloc bloc() {
    final exchange = exchangeForTesting(
      orders: (_) => orders,
      access: fixedAccessForTesting(const ExchangeAccessSignedIn(sellSession)),
    );
    return ReopenFlowBloc(
      calls: (session) =>
          reopenFlowCallsOf(exchange, session, _wallets, orderId: 'b-1'),
      session: sellSession,
      accessChanges: exchange.watchAccess(),
    );
  }

  test('an order sent back unchanged is never shown as a new price', () async {
    final expired = reopenBuy(status: OrderStatus.expired);
    when(() => orders.getOrder('b-1')).thenAnswer((_) async => Ok(reopenBuy()));
    when(() => orders.refreshBuyOrder('b-1'))
        .thenAnswer((_) async => Ok(expired));
    await withClock(Clock.fixed(DateTime.utc(2026, 11, 24, 13)), () async {
      final flow = bloc();
      addTearDown(flow.close);
      final review = await flow.stream
          .where(
            (state) =>
                state is ReopenReview && state.quote.status is QuoteRetrying,
          )
          .first
          .timeout(const Duration(seconds: 5));
      expect(
        (review as ReopenReview).order.orderStatus,
        isNot(expired.orderStatus),
      );
    });
    verify(() => orders.refreshBuyOrder('b-1')).called(1);
  });

  test('on regtest, the order is read and confirmed on regtest', () async {
    const session = ExchangeSession(
      environment: ExchangeEnvironment.regtest,
      epoch: 1,
      sessionId: 'a',
    );
    final asked = <ExchangeEnvironment>[];
    final exchange = exchangeForTesting(
      orders: (environment) {
        asked.add(environment);
        return orders;
      },
      access: fixedAccessForTesting(const ExchangeAccessSignedIn(session)),
    );
    final order = reopenBuy(environment: ExchangeEnvironment.regtest);
    when(() => orders.getOrder('b-1')).thenAnswer((_) async => Ok(order));
    when(() => orders.confirmBuyOrder('b-1'))
        .thenAnswer((_) async => WriteDone(order));

    await withClock(Clock.fixed(sellNow), () async {
      final flow = ReopenFlowBloc(
        calls: (session) =>
            reopenFlowCallsOf(exchange, session, _wallets, orderId: 'b-1'),
        session: session,
        accessChanges: exchange.watchAccess(),
      );
      addTearDown(flow.close);
      final review = await flow.stream
          .firstWhere((state) => state is ReopenReview)
          .timeout(const Duration(seconds: 5));
      expect(
        (review as ReopenReview).order.environment,
        ExchangeEnvironment.regtest,
      );
      flow.add(ReopenConfirmPressed(sellNow));
      await flow.stream
          .firstWhere((state) => state is ReopenBought)
          .timeout(const Duration(seconds: 5));
    });
    verify(() => orders.confirmBuyOrder('b-1')).called(1);
    expect(asked, everyElement(ExchangeEnvironment.regtest));
  });

  testWidgets('the screen opens the review, and Back returns to the order', (
    tester,
  ) async {
    when(() => orders.getOrder('b-1')).thenAnswer((_) async => Ok(reopenBuy()));
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (context, _) => Scaffold(
            body: TextButton(
              onPressed: () => unawaited(context.push('/flow')),
              child: const Text('order'),
            ),
          ),
        ),
        GoRoute(
          path: '/flow',
          builder: (_, _) => BlocProvider(
            create: (_) => bloc(),
            child: ReopenFlowShell(
              ui: (
                walletCards: (_, _, _, {rail}) => const SizedBox.shrink(),
                openWalletHome: (_) {},
              ),
              unit: const Stream.empty(),
            ),
          ),
        ),
      ],
    );
    addTearDown(router.dispose);
    await withClock(Clock.fixed(sellNow), () async {
      await tester.pumpWidget(
        MaterialApp.router(
          routerConfig: router,
          theme: ThemeData(extensions: testBullExtensions),
          localizationsDelegates: const [
            ...ExchangeLocalizations.localizationsDelegates,
            bullUiLocalizationsDelegate,
          ],
          builder: (_, child) => BullAmountScope(
            snapshot: const BullAmountSnapshot(
              unit: BitcoinUnit.btc,
              hideAmounts: false,
              isReady: true,
            ),
            writeUnit: (_) async => false,
            child: child ?? const SizedBox.shrink(),
          ),
        ),
      );
      await tester.tap(find.text('order'));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
      expect(find.byType(BuyReviewView), findsOneWidget);
      await tester.binding.handlePopRoute();
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
      expect(find.byType(BuyReviewView), findsNothing);
      expect(find.text('order'), findsOneWidget);
    });
  });
}
