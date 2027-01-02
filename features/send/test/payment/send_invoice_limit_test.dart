import 'dart:async';

import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:primitives/primitives.dart';
import 'package:satoshifier/payment_request.dart';
import 'package:send/setup.dart' show SendLocalizations;
import 'package:send/src/payment/domain/send_failure.dart';
import 'package:send/src/payment/presentation/bloc/send_cubit.dart';
import 'package:send/src/payment/presentation/bloc/send_state.dart';
import 'package:send/src/payment/presentation/send_wallet_view.dart';
import 'package:send/src/payment/send_payment_ui.dart';
import 'package:send/src/payment/views/send_view.dart';

import 'testing/send_source_fixture.dart';
import 'testing/send_test_localizations.dart';

class _Send extends Mock implements SendCubit {}

void main() {
  for (final network in <Network>[
    BitcoinNetwork.mainnet,
    LiquidNetwork.mainnet,
  ]) {
    for (final (name, failure, message)
        in <(String, SendFailure, String Function(SendLocalizations))>[
          (
            'below limit',
            SendAmountOutOfBoundsFailure(minimumSat: BigInt.from(1000)),
            (loc) => loc.sendErrorAmountBelowMinimum('1000'),
          ),
          (
            'expired',
            const SendInvoiceExpiredFailure(),
            (loc) => loc.sendErrorInvoiceExpired,
          ),
          (
            'insufficient balance',
            const SendInsufficientBalanceFailure(),
            (loc) => loc.sendErrorInsufficientBalanceForPayment,
          ),
        ]) {
      testWidgets('fixed invoice $name is visible on $network Recipient step', (
        tester,
      ) async {
        final wallet = sendSourceFixture(
          network: network,
          balanceSat: BigInt.from(10000),
        );
        const invoice = 'lnbc1invoice-fixture';
        final initial = SendState(
          selectedWallet: SendWalletBitcoin(wallet),
          wallets: [wallet],
          copiedRawPaymentRequest: invoice,
          paymentRequest: const PaymentRequest.bolt11(
            invoice: invoice,
            amountSat: 100,
            paymentHash: '',
            expiresAt: 0,
            isTestnet: false,
          ),
        );
        final updates = StreamController<SendState>.broadcast();
        addTearDown(updates.close);
        final cubit = _Send();
        var state = initial;
        void publish(SendState value) {
          state = value;
          updates.add(value);
        }

        when(() => cubit.state).thenAnswer((_) => state);
        when(() => cubit.stream).thenAnswer((_) => updates.stream);
        when(() => cubit.isSpMode).thenReturn(false);
        when(() => cubit.readShowPaymentAnimations())
            .thenAnswer((_) async => true);
        when(() => cubit.continueOnAddressConfirmed()).thenAnswer((_) async {
          publish(state.copyWith(failure: failure));
        });
        when(() => cubit.onChangedText('')).thenAnswer((_) async {
          publish(
            initial.copyWith(copiedRawPaymentRequest: '', paymentRequest: null),
          );
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(extensions: testBullExtensions),
            localizationsDelegates: sendTestLocalizationsDelegates,
            home: BlocProvider<SendCubit>.value(
              value: cubit,
              child: SendPaymentUi(
                openHome: (_) {},
                openCoins: (_, _) {},
                orderUnderReview: (_) => const SizedBox.shrink(),
                balances: const [],
                openBalancePayment: (_, _) {},
                child: const SendView(),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final loc = SendLocalizations.of(tester.element(find.byType(SendView)));
        final error = find.text(message(loc));
        final recipient = find.byType(BullPaymentDestinationInput);
        final next = find.byWidgetPredicate(
          (w) => w is BullButton && w.label == loc.sendContinue,
        );
        final initialFooter = tester.getRect(next);
        expect(error, findsNothing);

        await tester.tap(next);
        await tester.pumpAndSettle();
        expect(error, findsOneWidget);
        final semantics = tester.ensureSemantics();
        try {
          await tester.pump();
          expect(
            tester.getSemantics(error).flagsCollection.isLiveRegion,
            isTrue,
          );
        } finally {
          semantics.dispose();
        }
        expect(
          tester.getTopLeft(error).dy,
          greaterThan(tester.getBottomLeft(recipient).dy),
        );
        expect(
          find.text(
            loc
                .sendAmountViaNetworkTo(100, loc.transactionNetworkLightning)
                .toUpperCase(),
          ),
          findsOneWidget,
        );
        expect(tester.getRect(next), initialFooter);
        expect(tester.widget<BullButton>(next).disabled, isTrue);

        publish(state.copyWith(step: SendStep.amount));
        await tester.pumpAndSettle();
        expect(find.byType(BullAmountInput), findsOneWidget);
        expect(error, findsOneWidget);

        publish(state.copyWith(step: SendStep.address));
        await tester.pumpAndSettle();
        expect(find.text(loc.silentClearButton), findsNothing);
        await tester.tap(
          find.descendant(of: recipient, matching: find.byType(BullValueLink)),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.descendant(
            of: find.byType(BullValueSheet),
            matching: find.text(loc.silentClearButton),
          ),
        );
        await tester.pumpAndSettle();
        expect(error, findsNothing);
        expect(
          find.text(
            loc
                .sendAmountViaNetworkTo(100, loc.transactionNetworkLightning)
                .toUpperCase(),
          ),
          findsNothing,
        );
      });
    }
  }
}
