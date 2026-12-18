import 'testing/send_test_localizations.dart';

import 'package:send/setup.dart' show SendLocalizations;

import 'testing/send_source_fixture.dart';

import 'package:bull_ui/app_theme.dart';
import 'package:satoshifier/payment_request.dart';
import 'package:send/src/payment/presentation/bloc/send_cubit.dart';
import 'package:send/src/payment/presentation/bloc/send_state.dart';
import 'package:send/src/payment/views/send_view.dart';
import 'package:send/src/payment/widgets/recipient_fields.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:primitives/primitives.dart' show BitcoinNetwork, BitcoinUnit;

class _Cubit extends Mock implements SendCubit {}

void main() {
  const address = 'bc1qfirst';
  const raw = PaymentRequest.bitcoin(address: address, isTestnet: false);
  const uri = PaymentRequest.bip21(
    address: address,
    network: BitcoinNetwork.mainnet,
    uri: 'bitcoin:bc1qfirst',
  );
  final wallet = sendSourceFixture(
    id: 'fixture',
    network: BitcoinNetwork.mainnet,
    signerDevice: null,
    balanceSat: BigInt.from(1000000),
    label: 'Fixture wallet',
  );

  Future<_Cubit> pump(
    WidgetTester tester, {
    required PaymentRequest request,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 1600);
    addTearDown(tester.view.reset);
    Device.screen = const Size(800, 1600);
    final cubit = _Cubit();
    when(() => cubit.state).thenReturn(
      SendState(
        paymentRequest: request,
        sendType: SendType.bitcoin,
        copiedRawPaymentRequest: address,
        wallets: [wallet],
        recipientDrafts: const [
          (
            id: 0,
            address: address,
            amount: '',
            receivesRemainder: false,
            isValid: true,
          ),
        ],
      ),
    );
    when(() => cubit.isSpMode).thenReturn(false);
    when(cubit.readShowPaymentAnimations).thenAnswer((_) async => true);
    when(() => cubit.stream).thenAnswer((_) => const Stream<SendState>.empty());
    when(() => cubit.addRecipient()).thenAnswer((_) async => true);
    when(() => cubit.addInternalRecipient(wallet.id)).thenAnswer((_) async {});
    final router = GoRouter(
      initialLocation: '/send',
      routes: [
        GoRoute(
          path: '/send',
          builder: (_, _) => BlocProvider<SendCubit>.value(
            value: cubit,
            child: const SendView(),
          ),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      MaterialApp.router(
        routerConfig: router,
        theme: AppTheme.themeData(AppThemeType.light),
        localizationsDelegates: const [
          bullUiLocalizationsDelegate,
          ...sendTestLocalizationsDelegates,
        ],
        supportedLocales: SendLocalizations.supportedLocales,
        builder: (_, child) => BullAmountScope(
          snapshot: const BullAmountSnapshot(
            unit: BitcoinUnit.sats,
            hideAmounts: false,
            isReady: true,
          ),
          writeUnit: (_) async => true,
          child: child!,
        ),
      ),
    );
    await tester.pumpAndSettle();
    return cubit;
  }

  /// Multiple recipients lives in Advanced settings: open it and return the
  /// switch that is off and enabled, or nothing when it is unavailable.
  Future<Finder> openMultipleSwitch(WidgetTester tester) async {
    await tester.tap(find.bySemanticsLabel('Advanced settings'));
    await tester.pumpAndSettle();
    return find.byWidgetPredicate(
      (widget) =>
          widget is BullSwitch && !widget.value && widget.onChanged != null,
    );
  }

  /// The recipient list, open only once Multiple recipients is on.
  bool listIsOpen(WidgetTester tester) =>
      find.byType(RecipientAddressFields).evaluate().isNotEmpty &&
      tester
          .widget<RecipientAddressFields>(find.byType(RecipientAddressFields))
          .multipleRecipients;

  testWidgets(
    'legacy amountless Bitcoin BIP21 opens My wallet and selects a wallet',
    (tester) async {
      final cubit = await pump(tester, request: uri);
      expect(find.byType(SendAddressView), findsOneWidget);
      expect(find.text('Add'), findsNothing);
      final toggle = await openMultipleSwitch(tester);
      expect(toggle, findsOneWidget);
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(find.text('Add'), findsOneWidget);

      await tester.tap(
        find.byWidgetPredicate(
          (w) => w is BullButton && w.label == 'Recipient',
        ),
      );
      await tester.pumpAndSettle();
      verify(() => cubit.addRecipient()).called(1);

      await tester.tap(
        find.byWidgetPredicate(
          (w) => w is BullButton && w.label == 'My wallet',
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Send to my wallet'), findsOneWidget);
      expect(tester.takeException(), isNull);
      // The shared `s-mywallet` picker, as in Send and Sweep.
      await tester.tap(find.widgetWithText(BullListRow, 'Fixture wallet'));
      await tester.pumpAndSettle();
      verify(() => cubit.addInternalRecipient(wallet.id)).called(1);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'normal /send plain Bitcoin Advanced settings opens multiple recipients',
    (tester) async {
      final cubit = await pump(tester, request: raw);
      expect(find.byType(SendAddressView), findsNothing);
      await tester.tap(find.bySemanticsLabel('Advanced settings'));
      await tester.pumpAndSettle();
      final toggle = find.byWidgetPredicate(
        (widget) =>
            widget is BullSwitch && !widget.value && widget.onChanged != null,
      );
      expect(toggle, findsOneWidget);
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(find.byType(SendAddressView), findsOneWidget);
      // Opening the list adds nobody until the user asks.
      verifyNever(() => cubit.addRecipient());
      verifyNever(() => cubit.addInternalRecipient(wallet.id));
      expect(tester.takeException(), isNull);
    },
  );

  group('Multiple recipients with a request that sets an amount', () {
    const amountRequest = PaymentRequest.bip21(
      address: address,
      network: BitcoinNetwork.mainnet,
      uri: 'bitcoin:bc1qfirst?amount=0.0001',
      amountSat: 10000,
    );

    testWidgets('clears the request once the user confirms', (tester) async {
      final cubit = await pump(tester, request: amountRequest);
      when(() => cubit.onChangedText('')).thenAnswer((_) async {});
      final toggle = await openMultipleSwitch(tester);
      expect(toggle, findsOneWidget);

      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(find.text('Clear this payment request?'), findsOneWidget);
      await tester.tap(
        find.byWidgetPredicate((w) => w is BullButton && w.label == 'Clear'),
      );
      await tester.pumpAndSettle();

      verify(() => cubit.onChangedText('')).called(1);
      expect(listIsOpen(tester), isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets('keeps the request when the user cancels', (tester) async {
      final cubit = await pump(tester, request: amountRequest);

      await tester.tap(await openMultipleSwitch(tester));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byWidgetPredicate((w) => w is BullButton && w.label == 'Cancel'),
      );
      await tester.pumpAndSettle();

      verifyNever(() => cubit.onChangedText(any()));
      expect(listIsOpen(tester), isFalse);
      expect(tester.takeException(), isNull);
    });
  });
}
