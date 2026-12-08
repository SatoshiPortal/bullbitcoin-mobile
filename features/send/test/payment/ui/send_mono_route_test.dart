import 'package:send/generated/l10n/send_localizations.dart'
    show lookupSendLocalizations;

import '../testing/send_test_localizations.dart';

import 'package:send/setup.dart' show SendLocalizations;
import 'package:primitives/primitives.dart' show BitcoinNetwork, LiquidNetwork;

import '../testing/send_source_fixture.dart';

import 'package:send/src/payment/domain/send_source.dart';

import 'package:go_router/go_router.dart';

import 'dart:async';

// The legacy screen already has a public shell import target.
import 'package:send/src/payment/ui/screens/send_payment_page.dart';
import 'package:send/src/payment/ui/screens/send_screen.dart';
import 'package:send/src/payment/ui/screens/send_payment_review.dart';
import 'package:send/src/payment/ui/send_payment_ui.dart';
import 'package:sync/sync.dart' show WalletKey;

import 'package:fees/fees.dart';
import 'package:satoshifier/payment_request.dart';
import 'package:secrets/secrets.dart' show WalletSigner;
import 'package:silent/silent.dart'
    show SpPayment, SpPaymentDirection, SpPaymentStatus;
import 'package:signers/signers.dart' show SignerDevice;
import 'package:send/src/payment/domain/send_amount_conversion.dart';
import 'package:primitives/primitives.dart' show Sats;
import 'package:send/src/payment/domain/send_failure.dart';
import 'package:send/src/payment/presentation/bloc/send_cubit.dart';
import 'package:send/src/payment/presentation/bloc/send_state.dart';
import 'package:send/src/payment/presentation/send_wallet_view.dart';
import 'package:send/generated/l10n/send_localizations_en.dart';
import 'package:flutter/foundation.dart' show SynchronousFuture;
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/app_theme.dart' show Device;
import 'package:bull_ui/testing.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:primitives/primitives.dart' show BitcoinUnit;
import 'package:transactions/routes.dart';
import 'package:transactions/transactions.dart'
    show WalletTransaction, WalletTransactionDirection, WalletTransactionStatus;
import 'package:swaps/order_swaps.dart';
import 'package:bull_payjoin/bull_payjoin.dart';

class _Cubit extends Mock implements SendCubit {}

class _OrderRecord extends Mock implements OrderSwapRecord {}

class _DuplicateFeeLabels extends SendLocalizationsEn {
  @override
  String get sendFastFee => 'Same preset label';

  @override
  String get sendEconomyFee => 'Same preset label';
}

class _DuplicateFeeLabelsDelegate
    extends LocalizationsDelegate<SendLocalizations> {
  const _DuplicateFeeLabelsDelegate();

  @override
  bool isSupported(Locale locale) => locale.languageCode == 'en';

  @override
  Future<SendLocalizations> load(Locale locale) =>
      SynchronousFuture(_DuplicateFeeLabels());

  @override
  bool shouldReload(_DuplicateFeeLabelsDelegate old) => false;
}

class _RouteLog extends NavigatorObserver {
  final pushed = <String>[];

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      pushed.add(route.settings.name ?? '?');

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) =>
      pushed.add('replace:${newRoute?.settings.name}');
}

void main() {
  setUpAll(() {
    registerFallbackValue(const RelativeFee(500));
    registerFallbackValue(FeeSelection.fastest);
  });
  final wallet = sendSourceFixture(
    id: 'mono',
    network: BitcoinNetwork.mainnet,
    signerDevice: null,
    balanceSat: BigInt.from(1000000),
  );
  final regtestWallet = sendSourceFixture(
    id: 'mono-regtest',
    network: BitcoinNetwork.regtest,
    signerDevice: null,
    balanceSat: BigInt.from(1000000),
  );
  SendState state({
    SendStep step = SendStep.amount,
    bool max = false,
    bool regtest = false,
    PaymentRequest request = const PaymentRequest.bitcoin(
      address: 'bc1qfixture',
      isTestnet: false,
    ),
  }) => SendState(
    step: step,
    selectedWallet: SendWalletBitcoin(regtest ? regtestWallet : wallet),
    paymentRequest: request,
    bitcoinUnit: BitcoinUnit.sats,
    inputAmountCurrencyCode: 'sats',
    amount: '10000',
    confirmedAmountSat: 10000,
    bitcoinAbsoluteFeesSat: 200,
    bitcoinFeesList: const FeeOptions(
      fastest: RelativeFee(500),
      economic: RelativeFee(250),
      slow: RelativeFee(125),
      minRelay: RelativeFee(25),
    ),
    feePreviewCache: const BitcoinFeePreviewCache(
      fastest: BitcoinFeePreviewSlot(
        feeSat: 200,
        txSize: 140,
        unsignedPsbt: 'current',
        recipientAmountsSat: [10000],
      ),
    ),
    recipientDrafts: [
      (
        id: 0,
        address: regtest ? 'bcrt1qfixture' : 'bc1qfixture',
        amount: '10000',
        receivesRemainder: max,
        isValid: true,
      ),
    ],
    recipientAmountsSat: max ? [80000] : [10000],
  );

  Future<_Cubit> pump(
    WidgetTester tester,
    SendState value, {
    Stream<SendState>? updates,
    GoRouter? router,
    bool animations = true,
    bool silent = false,
    Locale? locale,
    LocalizationsDelegate<SendLocalizations>? localizationOverride,
  }) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final cubit = _Cubit();
    when(() => cubit.state).thenReturn(value);
    when(() => cubit.stream)
        .thenAnswer((_) => updates ?? const Stream<SendState>.empty());
    final subscription = updates?.listen(
      (next) => when(() => cubit.state).thenReturn(next),
    );
    if (subscription != null) addTearDown(subscription.cancel);
    when(() => cubit.isSpMode).thenReturn(silent);
    when(cubit.readShowPaymentAnimations).thenAnswer((_) async => animations);
    when(() => cubit.preparedMaxAmountSat)
        .thenReturn(value.isMaxSend ? 80000 : null);
    when(() => cubit.customFeesChanged(any())).thenAnswer((_) async {});
    await tester.pumpWidget(
      BlocProvider<SendCubit>.value(
        value: cubit,
        child: MaterialApp.router(
          locale: locale,
          builder: (context, child) => SendPaymentUi(
            openHome: (context) => GoRouter.of(context).go('/'),
            openCoins: (context, wallet) =>
                GoRouter.of(context)
                    .pushReplacementNamed('coins', extra: wallet),
            orderUnderReview: (_) => const SizedBox.shrink(),
            successImage: const AssetImage('unused-success'),
            child: child ?? const SizedBox.shrink(),
          ),
          routerConfig:
              router ??
              GoRouter(
                routes: [
                  GoRoute(
                    path: '/',
                    builder: (_, _) => BlocProvider<SendCubit>.value(
                      value: cubit,
                      child: const SendScreen(),
                    ),
                  ),
                ],
              ),
          theme: ThemeData(
            extensions: testBullExtensions,
            textTheme: testBullTypography.toTextTheme(),
          ),
          localizationsDelegates: [
            ?localizationOverride,
            ...bullUiLocalizationsDelegates,
            ...sendTestLocalizationsDelegates,
          ],
          supportedLocales: SendLocalizations.supportedLocales,
        ),
      ),
    );
    await tester.pumpAndSettle();
    return cubit;
  }

  SendState liquidState({SendStep step = SendStep.amount}) {
    final liquid = sendSourceFixture(
      id: 'liquid',
      network: LiquidNetwork.mainnet,
      balanceSat: BigInt.from(1000000),
    );
    return state(step: step).copyWith(
      sendType: SendType.liquid,
      selectedWallet: SendWalletBitcoin(liquid),
      wallets: [liquid],
      paymentRequest: const PaymentRequest.liquid(
        address: 'ex1qfixture',
        isTestnet: false,
      ),
      liquidAbsoluteFees: 100,
      recipientDrafts: [],
      recipientAmountsSat: [],
    );
  }

  testWidgets(
    'direct Liquid uses the new amount page and existing MAX action',
    (tester) async {
      final cubit = await pump(tester, liquidState());
      when(() => cubit.amountChanged(isMax: true)).thenAnswer((_) async {});
      expect(find.byType(SendPaymentPage), findsOneWidget);
      await tester.tap(find.text('MAX'));
      verify(() => cubit.amountChanged(isMax: true)).called(1);
    },
  );

  testWidgets('direct Liquid review uses Liquid fee and warns about privacy', (
    tester,
  ) async {
    await pump(tester, liquidState(step: SendStep.confirm));
    expect(find.byType(SendPaymentReview), findsOneWidget);
    expect(find.text('Public amount'), findsOneWidget);
    expect(find.text('100 sats'), findsOneWidget);
    expect(find.text('10,100 sats'), findsOneWidget);
    // Advanced settings live on the amount step, not on the review.
    expect(find.byType(BullAdvancedOptionsLink), findsNothing);
  });

  testWidgets('Liquid shows no Advanced settings', (tester) async {
    await pump(tester, liquidState());
    expect(find.byType(SendPaymentPage), findsOneWidget);
    expect(find.byType(BullSettingsEntryTile), findsNothing);
  });

  testWidgets('the recipient decides whether Advanced settings shows', (
    tester,
  ) async {
    final empty = SendState(step: SendStep.address, wallets: [wallet]);
    final updates = StreamController<SendState>.broadcast();
    addTearDown(updates.close);
    await pump(tester, empty, updates: updates.stream);
    final tile = find.byType(BullSettingsEntryTile);
    // Nothing entered yet: no settings.
    expect(tile, findsNothing);

    updates.add(
      empty.copyWith(
        paymentRequest: const PaymentRequest.liquid(
          address: 'lq1fixture',
          isTestnet: false,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(SendPaymentPage), findsOneWidget);
    expect(tile, findsNothing);

    updates.add(
      empty.copyWith(
        paymentRequest: const PaymentRequest.bitcoin(
          address: 'bc1qfixture',
          isTestnet: false,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tile, findsOneWidget);
  });

  testWidgets('confidential Liquid review does not show the public warning', (
    tester,
  ) async {
    await pump(
      tester,
      liquidState(step: SendStep.confirm).copyWith(
        paymentRequest: const PaymentRequest.liquid(
          address: 'lq1fixture',
          isTestnet: false,
        ),
      ),
    );
    expect(find.byType(SendPaymentReview), findsOneWidget);
    expect(find.text('Public amount'), findsNothing);
  });

  testWidgets('Liquid source to Bitcoin destination stays on legacy flow', (
    tester,
  ) async {
    Device.screen = const Size(390, 844);
    await pump(
      tester,
      liquidState().copyWith(
        sendType: SendType.bitcoin,
        paymentRequest: const PaymentRequest.bitcoin(
          address: 'bc1qfixture',
          isTestnet: false,
        ),
      ),
    );
    expect(find.byType(SendPaymentPage), findsNothing);
    expect(find.byType(SendAmountScreen), findsOneWidget);
  });

  testWidgets('amount stays synchronized while moving from legacy to Liquid', (
    tester,
  ) async {
    Device.screen = const Size(390, 844);
    final updates = StreamController<SendState>.broadcast(sync: true);
    addTearDown(updates.close);
    final liquid = liquidState().copyWith(amount: '25000');
    await pump(
      tester,
      liquid.copyWith(
        sendType: SendType.bitcoin,
        paymentRequest: const PaymentRequest.bitcoin(
          address: 'bc1qfixture',
          isTestnet: false,
        ),
        amount: '10000',
      ),
      updates: updates.stream,
    );
    expect(find.byType(SendAmountScreen), findsOneWidget);
    updates.add(liquid);
    await tester.pumpAndSettle();
    expect(find.byType(SendPaymentPage), findsOneWidget);
    expect(
      tester
          .widget<BullAmountInput>(find.byType(BullAmountInput))
          .amountController
          .text,
      '25000',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('a bare regtest address uses the redesigned Send page', (
    tester,
  ) async {
    await pump(
      tester,
      state(
        regtest: true,
        request: const PaymentRequest.bip21(
          network: BitcoinNetwork.regtest,
          uri: 'bcrt1qfixture',
          address: 'bcrt1qfixture',
        ),
      ),
    );

    expect(find.byType(SendPaymentPage), findsOneWidget);
  });

  testWidgets('Continue confirms a recipient kept after Edit', (tester) async {
    final cubit = await pump(tester, state(step: SendStep.address));
    when(cubit.continueOnAddressConfirmed).thenAnswer((_) async {});

    expect(find.byType(SendPaymentPage), findsOneWidget);
    final button = find.widgetWithText(BullButton, 'Continue');
    expect(tester.widget<BullButton>(button).disabled, isFalse);
    await tester.tap(button);
    verify(cubit.continueOnAddressConfirmed).called(1);
  });

  testWidgets('a valid typed or pasted recipient stays on the recipient step', (
    tester,
  ) async {
    final cubit = await pump(
      tester,
      state(step: SendStep.address).copyWith(paymentRequest: null),
    );
    when(() => cubit.onChangedText(any())).thenAnswer((_) async {
      when(() => cubit.state).thenReturn(state(step: SendStep.address));
    });
    when(cubit.continueOnAddressConfirmed).thenAnswer((_) async {});

    await tester.enterText(find.byType(TextField).first, 'bc1qfixture');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    verify(() => cubit.onChangedText('bc1qfixture')).called(1);
    verifyNever(cubit.continueOnAddressConfirmed);
  });

  testWidgets('a Bitcoin wallet paying a Liquid address keeps its settings', (
    tester,
  ) async {
    Device.screen = const Size(390, 844);
    await pump(
      tester,
      state().copyWith(
        sendType: SendType.liquid,
        paymentRequest: const PaymentRequest.liquid(
          address: 'lq1fixture',
          isTestnet: false,
        ),
        recipientDrafts: [],
        recipientAmountsSat: [],
      ),
    );

    // A swap funded by a Bitcoin transaction: its fee is chosen as usual.
    expect(find.byType(SendAmountScreen), findsOneWidget);
    await tester.tap(
      find.widgetWithText(BullSettingsEntryTile, 'Advanced settings'),
    );
    await tester.pumpAndSettle();
    expect(find.text('Replace-by-fee activated'), findsOneWidget);
  });

  testWidgets(
    'a chosen Bitcoin wallet keeps settings for a Lightning recipient',
    (tester) async {
      Device.screen = const Size(390, 844);
      final hardware = sendSourceFixture(
        id: 'hardware',
        network: BitcoinNetwork.mainnet,
        balanceSat: BigInt.from(1000000),
        signerDevice: SignerDevice.ledgerNanoX,
        signer: WalletSigner.remote,
        label: 'Ledger',
      );
      await pump(
        tester,
        state(step: SendStep.address).copyWith(
          sendType: SendType.lightning,
          selectedWallet: SendWalletBitcoin(hardware),
          wallets: [hardware],
          paymentRequest: const PaymentRequest.lnAddress(address: 'a@b.com'),
          recipientDrafts: [],
          recipientAmountsSat: [],
        ),
      );

      // The wallet funds the swap with a Bitcoin transaction: its fee is
      // chosen as usual, even before the amount.
      expect(find.byType(SendAddressScreen), findsOneWidget);
      await tester.tap(
        find.widgetWithText(BullSettingsEntryTile, 'Advanced settings'),
      );
      await tester.pumpAndSettle();
      expect(find.text('Replace-by-fee activated'), findsOneWidget);
    },
  );

  testWidgets('From lists the Liquid wallet without subtitles', (tester) async {
    final liquid = sendSourceFixture(
      id: 'mono-liquid',
      network: LiquidNetwork.mainnet,
      balanceSat: BigInt.from(1000000),
      label: 'Instant',
    );
    await pump(
      tester,
      state().copyWith(
        wallets: [
          sendSourceFixture(
            id: 'mono',
            network: BitcoinNetwork.mainnet,
            balanceSat: BigInt.from(1000000),
            label: 'Secure',
          ),
          liquid,
        ],
      ),
    );

    await tester.tap(find.text('Secure'));
    await tester.pumpAndSettle();
    expect(find.text('Instant'), findsWidgets);
    expect(find.textContaining('Secure Bitcoin wallet'), findsNothing);
  });

  testWidgets('a plain Liquid payment confirms on the shared review', (
    tester,
  ) async {
    final liquid = sendSourceFixture(
      id: 'liquid',
      network: LiquidNetwork.mainnet,
      balanceSat: BigInt.from(4909),
      label: 'Instant payments',
    );
    await pump(
      tester,
      state(step: SendStep.confirm).copyWith(
        sendType: SendType.liquid,
        selectedWallet: SendWalletBitcoin(liquid),
        paymentRequest: const PaymentRequest.liquid(
          address: 'lq1qqwzrpfmt9d7tx76jq6lgr7ylkg',
          isTestnet: false,
        ),
        recipientDrafts: [],
        recipientAmountsSat: [],
        confirmedAmountSat: 1000,
        liquidAbsoluteFees: 26,
      ),
    );

    expect(find.byType(SendPaymentReview), findsOneWidget);
    expect(find.text('Note'), findsOneWidget);
    expect(find.byType(SendConfirmScreen), findsNothing);
  });

  testWidgets('the classic amount step chooses the fee in Advanced settings', (
    tester,
  ) async {
    Device.screen = const Size(390, 844);
    await pump(
      tester,
      state().copyWith(
        recipientDrafts: [
          (
            id: 0,
            address: 'bc1qfixture',
            amount: '',
            receivesRemainder: true,
            isValid: true,
          ),
          (
            id: 1,
            address: 'bc1qsecond',
            amount: '2000',
            receivesRemainder: false,
            isValid: true,
          ),
        ],
        recipientAmountsSat: [8000, 2000],
      ),
    );
    expect(find.byType(SendPaymentPage), findsNothing);

    await tester.tap(
      find.widgetWithText(BullSettingsEntryTile, 'Advanced settings'),
    );
    await tester.pumpAndSettle();
    expect(find.text('Replace-by-fee activated'), findsOneWidget);
    expect(find.text('Multiple recipients'), findsNothing);
  });

  testWidgets('several recipients confirm on the shared review', (
    tester,
  ) async {
    await pump(
      tester,
      state(step: SendStep.confirm).copyWith(
        recipientDrafts: [
          (
            id: 0,
            address: 'bc1qfixture',
            amount: '',
            receivesRemainder: true,
            isValid: true,
          ),
          (
            id: 1,
            address: 'bc1qsecond',
            amount: '2000',
            receivesRemainder: false,
            isValid: true,
          ),
        ],
        recipientAmountsSat: [8000, 2000],
        confirmedAmountSat: 10000,
      ),
    );

    expect(find.byType(SendPaymentReview), findsOneWidget);
    expect(find.text('Total'), findsOneWidget);
    expect(find.textContaining('2,000'), findsWidgets);
  });

  testWidgets('a watch-only Liquid payment keeps the classic confirmation', (
    tester,
  ) async {
    Device.screen = const Size(390, 844);
    final liquid = sendSourceFixture(
      id: 'liquid-watch',
      network: LiquidNetwork.mainnet,
      balanceSat: BigInt.from(4909),
      signer: WalletSigner.none,
    );
    await pump(
      tester,
      state(step: SendStep.confirm).copyWith(
        sendType: SendType.liquid,
        selectedWallet: SendWalletBitcoin(liquid),
        paymentRequest: const PaymentRequest.liquid(
          address: 'lq1qqwzrpfmt9d7tx76jq6lgr7ylkg',
          isTestnet: false,
        ),
        recipientDrafts: [],
        recipientAmountsSat: [],
        confirmedAmountSat: 1000,
        liquidAbsoluteFees: 26,
      ),
    );

    // The shared review has no PSBT or device action.
    expect(find.byType(SendPaymentReview), findsNothing);
    expect(find.byType(SendConfirmScreen), findsOneWidget);
  });

  testWidgets('a Liquid payment on the classic screen has no settings', (
    tester,
  ) async {
    Device.screen = const Size(390, 844);
    final liquid = sendSourceFixture(
      id: 'liquid',
      network: LiquidNetwork.mainnet,
      balanceSat: BigInt.from(100000),
    );
    await pump(
      tester,
      state().copyWith(
        sendType: SendType.lightning,
        selectedWallet: SendWalletBitcoin(liquid),
        paymentRequest: const PaymentRequest.lnAddress(address: 'a@b.com'),
        recipientDrafts: [],
        recipientAmountsSat: [],
      ),
    );
    expect(find.byType(SendPaymentPage), findsNothing);
    expect(find.byType(SendAmountScreen), findsOneWidget);
    expect(find.byType(BullSettingsEntryTile), findsNothing);
  });

  testWidgets(
    'a request with an amount chooses its fee on the recipient step',
    (tester) async {
      Device.screen = const Size(390, 844);
      await pump(
        tester,
        SendState(
          step: SendStep.address,
          paymentRequest: const PaymentRequest.bip21(
            network: BitcoinNetwork.mainnet,
            uri: 'bitcoin:bc1qfixture?amount=0.0001',
            address: 'bc1qfixture',
            amountSat: 10000,
          ),
          bitcoinFeesList: const FeeOptions(
            fastest: RelativeFee(500),
            economic: RelativeFee(250),
            slow: RelativeFee(125),
            minRelay: RelativeFee(25),
          ),
        ),
      );

      // The request sets an amount, so the classic screen opens, before any
      // wallet is picked.
      expect(find.byType(SendPaymentPage), findsNothing);
      await tester.tap(
        find.widgetWithText(BullSettingsEntryTile, 'Advanced settings'),
      );
      await tester.pumpAndSettle();
      expect(find.text('Replace-by-fee activated'), findsOneWidget);
    },
  );

  testWidgets('a single sweep chooses its fee on the recipient step', (
    tester,
  ) async {
    Device.screen = const Size(390, 844);
    await pump(
      tester,
      state(step: SendStep.address)
          .copyWith(sweepOutpoints: {(txId: 'sweep', vout: 0)}),
    );
    expect(find.byType(SendPaymentPage), findsNothing);
    await tester.tap(
      find.widgetWithText(BullSettingsEntryTile, 'Advanced settings'),
    );
    await tester.pumpAndSettle();
    expect(find.text('Replace-by-fee activated'), findsOneWidget);
  });

  testWidgets(
    'picking a wallet the page cannot sign hands over to the classic screen',
    (tester) async {
      Device.screen = const Size(390, 844);
      final hardware = sendSourceFixture(
        id: 'hardware',
        network: BitcoinNetwork.mainnet,
        balanceSat: BigInt.from(1000000),
        signerDevice: SignerDevice.ledgerNanoX,
        signer: WalletSigner.remote,
        label: 'Ledger',
      );
      final updates = StreamController<SendState>.broadcast();
      addTearDown(updates.close);
      final start = state().copyWith(wallets: [wallet, hardware]);
      final cubit = await pump(tester, start, updates: updates.stream);
      when(() => cubit.updateSelectedWallet(hardware)).thenAnswer((_) async {
        updates.add(
          start.copyWith(selectedWallet: SendWalletBitcoin(hardware)),
        );
      });

      await tester.tap(find.byType(BullDropdown<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ledger').last);
      await tester.pumpAndSettle();

      verify(() => cubit.updateSelectedWallet(hardware)).called(1);
      expect(find.byType(SendPaymentPage), findsNothing);
      expect(find.byType(SendAmountScreen), findsOneWidget);
    },
  );

  testWidgets('a regtest payment URI keeps the legacy Send page', (
    tester,
  ) async {
    Device.screen = const Size(390, 844);
    await pump(
      tester,
      state(
        regtest: true,
        request: const PaymentRequest.bip21(
          network: BitcoinNetwork.regtest,
          uri: 'bitcoin:bcrt1qfixture?label=shop',
          address: 'bcrt1qfixture',
          label: 'shop',
        ),
      ),
    );

    expect(find.byType(SendPaymentPage), findsNothing);
    expect(find.byType(SendAmountScreen), findsOneWidget);
  });

  testWidgets('the locked invoice amount follows a new invoice', (
    tester,
  ) async {
    PaymentRequest invoice(int sats) => PaymentRequest.bolt11(
      invoice: 'lnbc$sats',
      amountSat: sats,
      paymentHash: 'hash',
      expiresAt: 0,
      isTestnet: false,
    );
    final start = state().copyWith(
      sendType: SendType.lightning,
      paymentRequest: invoice(50000),
    );
    final updates = StreamController<SendState>.broadcast();
    addTearDown(updates.close);
    await pump(tester, start, updates: updates.stream);
    BullAmountInput input() =>
        tester.widget<BullAmountInput>(find.byType(BullAmountInput));
    expect(input().amountController.text, '50000');

    updates.add(start.copyWith(paymentRequest: invoice(21000)));
    await tester.pumpAndSettle();
    expect(input().amountController.text, '21000');
  });

  testWidgets('switching the unit never changes the locked invoice amount', (
    tester,
  ) async {
    await pump(
      tester,
      state().copyWith(
        sendType: SendType.lightning,
        paymentRequest: PaymentRequest.bolt11(
          invoice: 'lnbc50000',
          amountSat: 50000,
          paymentHash: 'hash',
          expiresAt: 0,
          isTestnet: false,
        ),
      ),
    );
    final field = find.byType(BullAmountInput);
    await tester.tap(
      find.descendant(of: field, matching: find.byType(BullAmountUnitToggle)),
    );
    await tester.pumpAndSettle();

    expect(
      find.descendant(of: field, matching: find.textContaining('0.0005')),
      findsOneWidget,
    );
    expect(
      tester.widget<BullAmountInput>(field).amountController.text,
      '50000',
    );
  });

  testWidgets('fixed invoice offers eligible sources before continuing', (
    tester,
  ) async {
    final bitcoin = sendSourceFixture(
      id: 'bitcoin-source',
      label: 'Bitcoin source',
      balanceSat: BigInt.from(100000),
    );
    final liquid = sendSourceFixture(
      id: 'liquid-source',
      label: 'Liquid source',
      network: LiquidNetwork.mainnet,
      balanceSat: BigInt.from(100000),
    );
    final wrongNetwork = sendSourceFixture(
      id: 'wrong-network',
      label: 'Wrong network',
      network: BitcoinNetwork.testnet,
      balanceSat: BigInt.from(100000),
    );
    final invoice = PaymentRequest.bolt11(
      invoice: 'lnbc1invoice',
      amountSat: 50000,
      paymentHash: 'hash',
      expiresAt: 0,
      isTestnet: false,
    );
    final cubit = await pump(
      tester,
      SendState(
        step: SendStep.amount,
        sendType: SendType.lightning,
        paymentRequest: invoice,
        selectedWallet: SendWalletBitcoin(bitcoin),
        wallets: [bitcoin, liquid, wrongNetwork],
        bitcoinUnit: BitcoinUnit.sats,
      ),
    );
    when(() => cubit.updateSelectedWallet(liquid)).thenAnswer((_) async {});
    when(() => cubit.onAmountConfirmed()).thenAnswer((_) async {});

    // The invoice sets the amount: the same field as a typed one, locked.
    final input = tester.widget<BullAmountInput>(find.byType(BullAmountInput));
    expect(input.readOnly, isTrue);
    expect(input.amountController.text, '50000');
    expect(find.text('Amount set by the payment request'), findsOneWidget);
    expect(find.text('MAX'), findsNothing);
    expect(find.byType(BullSettingsEntryTile), findsNothing);
    verifyNever(() => cubit.onAmountConfirmed());
    await tester.tap(find.text('Bitcoin source'));
    await tester.pumpAndSettle();
    expect(find.text('Liquid source'), findsOneWidget);
    expect(find.text('Wrong network'), findsNothing);
    await tester.tap(find.text('Liquid source'));
    await tester.pumpAndSettle();
    verify(() => cubit.updateSelectedWallet(liquid)).called(1);
    verifyNever(() => cubit.onAmountConfirmed());
    await tester.tap(find.text('Continue'));
    await tester.pump();
    verify(() => cubit.onAmountConfirmed()).called(1);
  });

  testWidgets('fixed invoice keeps the existing Lightning confirmation', (
    tester,
  ) async {
    final invoice = PaymentRequest.bolt11(
      invoice: 'lnbc1invoice',
      amountSat: 50000,
      paymentHash: 'hash',
      expiresAt: 0,
      isTestnet: false,
    );
    await pump(
      tester,
      state(step: SendStep.confirm)
          .copyWith(sendType: SendType.lightning, paymentRequest: invoice),
    );
    expect(find.byType(SendConfirmScreen), findsOneWidget);
    expect(find.byType(SendPaymentReview), findsNothing);
  });

  testWidgets('fixed invoice locks source and continuation while creating', (
    tester,
  ) async {
    final invoice = PaymentRequest.bolt11(
      invoice: 'lnbc1invoice',
      amountSat: 50000,
      paymentHash: 'hash',
      expiresAt: 0,
      isTestnet: false,
    );
    final cubit = await pump(
      tester,
      SendState(
        step: SendStep.amount,
        sendType: SendType.lightning,
        paymentRequest: invoice,
        selectedWallet: SendWalletBitcoin(wallet),
        wallets: [wallet],
        creatingSwap: true,
      ),
    );
    final page = tester.widget<SendPaymentPage>(find.byType(SendPaymentPage));
    // The From dropdown is the source picker.
    expect(
      tester
          .widget<BullDropdown<String>>(find.byType(BullDropdown<String>))
          .onChanged,
      isNull,
    );
    expect(page.onContinue, isNull);
    expect(page.isBusy, isTrue);
    verifyNever(() => cubit.onAmountConfirmed());
  });

  testWidgets('fixed invoice cannot continue with an ineligible source', (
    tester,
  ) async {
    final lowBalance = sendSourceFixture(
      id: 'low-balance',
      balanceSat: BigInt.from(50000),
    );
    final invoice = PaymentRequest.bolt11(
      invoice: 'lnbc1invoice',
      amountSat: 50000,
      paymentHash: 'hash',
      expiresAt: 0,
      isTestnet: false,
    );
    await pump(
      tester,
      SendState(
        step: SendStep.amount,
        sendType: SendType.lightning,
        paymentRequest: invoice,
        selectedWallet: SendWalletBitcoin(lowBalance),
        wallets: [lowBalance, wallet],
      ),
    );
    final page = tester.widget<SendPaymentPage>(find.byType(SendPaymentPage));
    expect(page.onContinue, isNull);
    expect(
      tester
          .widget<BullDropdown<String>>(find.byType(BullDropdown<String>))
          .onChanged,
      isNotNull,
    );
  });

  testWidgets('identical fee labels keep distinct preset actions', (
    tester,
  ) async {
    final cubit = await pump(
      tester,
      state(),
      localizationOverride: const _DuplicateFeeLabelsDelegate(),
    );
    when(() => cubit.feeOptionSelected(any())).thenAnswer((_) async {});
    await tester.tap(find.byType(BullSettingsEntryTile));
    await tester.pumpAndSettle();

    final duplicate = find.descendant(
      of: find.byType(BullSegmented),
      matching: find.text('Same preset label'),
    );
    expect(duplicate, findsNWidgets(2));
    await tester.tap(duplicate.at(1));
    await tester.pumpAndSettle();
    await tester.tap(duplicate.at(0));
    await tester.pumpAndSettle();

    verifyInOrder([
      () => cubit.feeOptionSelected(FeeSelection.economic),
      () => cubit.feeOptionSelected(FeeSelection.fastest),
    ]);
  });

  testWidgets('Multiple recipients opens the recipient list', (tester) async {
    await pump(tester, state(step: SendStep.address));

    await tester.tap(find.byType(BullSettingsEntryTile));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Multiple recipients'));
    await tester.pumpAndSettle();

    expect(find.byType(SendPaymentPage), findsNothing);
    expect(find.byType(SendAddressScreen), findsOneWidget);
  });

  testWidgets('an open recipient list can always be switched off', (
    tester,
  ) async {
    final start = state(step: SendStep.address);
    final updates = StreamController<SendState>.broadcast();
    addTearDown(updates.close);
    await pump(tester, start, updates: updates.stream);
    await tester.tap(find.byType(BullSettingsEntryTile));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Multiple recipients'));
    await tester.pumpAndSettle();
    expect(find.byType(SendAddressScreen), findsOneWidget);

    // The first recipient becomes one that has no settings of its own.
    updates.add(
      start.copyWith(
        selectedWallet: null,
        paymentRequest: const PaymentRequest.liquid(
          address: 'lq1fixture',
          isTestnet: false,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byType(BullSettingsEntryTile));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Multiple recipients'));
    await tester.pumpAndSettle();
    // The list is closed: the single-recipient page is back.
    expect(find.byType(SendAddressScreen), findsNothing);
    expect(find.byType(SendPaymentPage), findsOneWidget);
  });

  SendState beforeWalletPick(List<SendSource> wallets) =>
      state(step: SendStep.address).copyWith(
        selectedWallet: null,
        wallets: wallets,
        copiedRawPaymentRequest: 'bc1qfixture',
        amount: '',
        recipientDrafts: [],
        recipientAmountsSat: [],
      );

  testWidgets(
    'Send UTXOs instead opens Coins of the only Bitcoin wallet before a pick',
    (tester) async {
      Object? source;
      final router = GoRouter(
        initialLocation: '/send',
        routes: [
          GoRoute(path: '/send', builder: (_, _) => const SendScreen()),
          GoRoute(
            path: '/coins',
            name: 'coins',
            builder: (_, state) {
              source = state.extra;
              return const Scaffold(body: Text('Coins destination'));
            },
          ),
        ],
      );
      addTearDown(router.dispose);
      await pump(tester, beforeWalletPick([wallet]), router: router);
      await tester.tap(find.byType(BullSettingsEntryTile));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Send UTXOs instead'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open Coins'));
      await tester.pumpAndSettle();
      expect(source, WalletKey(id: wallet.id, network: wallet.network));
    },
  );

  testWidgets(
    'Send UTXOs instead asks which Bitcoin wallet when there are several',
    (tester) async {
      final second = sendSourceFixture(
        id: 'second',
        network: BitcoinNetwork.mainnet,
        balanceSat: BigInt.from(500000),
        label: 'Savings',
      );
      final liquid = sendSourceFixture(
        id: 'liquid',
        network: LiquidNetwork.mainnet,
        balanceSat: BigInt.from(500000),
        label: 'Instant',
      );
      Object? source;
      final router = GoRouter(
        initialLocation: '/send',
        routes: [
          GoRoute(path: '/send', builder: (_, _) => const SendScreen()),
          GoRoute(
            path: '/coins',
            name: 'coins',
            builder: (_, state) {
              source = state.extra;
              return const Scaffold(body: Text('Coins destination'));
            },
          ),
        ],
      );
      addTearDown(router.dispose);
      await pump(
        tester,
        beforeWalletPick([wallet, second, liquid]),
        router: router,
      );
      await tester.tap(find.byType(BullSettingsEntryTile));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Send UTXOs instead'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open Coins'));
      await tester.pumpAndSettle();

      // The picker lists the Bitcoin wallets only.
      expect(find.text('Savings'), findsOneWidget);
      expect(find.text('Instant'), findsNothing);
      await tester.tap(find.text('Savings'));
      await tester.pumpAndSettle();
      expect(source, WalletKey(id: second.id, network: second.network));
    },
  );

  testWidgets('Send UTXOs instead offers only wallets on the request network', (
    tester,
  ) async {
    final savings = sendSourceFixture(
      id: 'savings',
      network: BitcoinNetwork.mainnet,
      balanceSat: BigInt.from(500000),
      label: 'Savings',
    );
    final regtest = sendSourceFixture(
      id: 'regtest',
      network: BitcoinNetwork.regtest,
      balanceSat: BigInt.from(500000),
      label: 'Regtest',
    );
    Object? source;
    final router = GoRouter(
      initialLocation: '/send',
      routes: [
        GoRoute(path: '/send', builder: (_, _) => const SendScreen()),
        GoRoute(
          path: '/coins',
          name: 'coins',
          builder: (_, state) {
            source = state.extra;
            return const Scaffold(body: Text('Coins destination'));
          },
        ),
      ],
    );
    addTearDown(router.dispose);
    // A mainnet request that sets its own amount.
    await pump(
      tester,
      beforeWalletPick([wallet, savings, regtest]).copyWith(
        paymentRequest: const PaymentRequest.bip21(
          network: BitcoinNetwork.mainnet,
          uri: 'bitcoin:bc1qfixture?amount=0.0001',
          address: 'bc1qfixture',
          amountSat: 10000,
        ),
      ),
      router: router,
    );
    await tester.tap(find.byType(BullSettingsEntryTile));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Send UTXOs instead'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open Coins'));
    await tester.pumpAndSettle();

    expect(find.text('Savings'), findsOneWidget);
    expect(find.text('Regtest'), findsNothing);
    await tester.tap(find.text('Savings'));
    await tester.pumpAndSettle();
    expect(source, WalletKey(id: savings.id, network: savings.network));
  });

  testWidgets('Advanced settings opens and reopens without a wallet', (
    tester,
  ) async {
    await pump(
      tester,
      state(step: SendStep.address).copyWith(
        selectedWallet: null,
        amount: '',
        confirmedAmountSat: null,
        bitcoinFeesList: null,
        bitcoinAbsoluteFeesSat: null,
        feePreviewCache: BitcoinFeePreviewCache.empty,
        recipientDrafts: [],
        recipientAmountsSat: [],
      ),
    );
    expect(tester.takeException(), isNull);

    for (var opening = 0; opening < 2; opening++) {
      await tester.tap(find.byType(BullSettingsEntryTile));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Send UTXOs instead'), findsOneWidget);
      expect(find.textContaining(RegExp(r'\b(?:sats|sat/vB)\b')), findsNothing);

      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Send UTXOs instead'), findsNothing);
    }
  });

  testWidgets(
    'Advanced fee summary has single-spaced separators and no layout gaps',
    (tester) async {
      await pump(tester, state());
      await tester.tap(find.byType(BullSettingsEntryTile));
      await tester.pumpAndSettle();
      final line = find
          .ancestor(
            of: find.text('~10 min · 2 sat/vB'),
            matching: find.byType(Wrap),
          )
          .first;
      expect(tester.widget<Wrap>(line).spacing, 0);
      final text = tester
          .widgetList<Text>(
            find.descendant(of: line, matching: find.byType(Text)),
          )
          .map((text) => text.data ?? '')
          .join();
      expect(text, '~10 min · 2 sat/vB · 200 sats');
    },
  );

  testWidgets(
    'Coins leave Cancel preserves payment; Open replaces Send and Back returns origin',
    (tester) async {
      Object? source;
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) => const Scaffold(body: Text('Origin')),
          ),
          GoRoute(path: '/send', builder: (_, _) => const SendScreen()),
          GoRoute(
            path: '/coins',
            name: 'coins',
            builder: (_, state) {
              source = state.extra;
              return const Scaffold(body: Text('Coins destination'));
            },
          ),
        ],
      );
      addTearDown(router.dispose);
      final cubit = await pump(tester, state(), router: router);
      router.push('/send');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Advanced settings'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Send UTXOs instead'));
      await tester.pumpAndSettle();
      expect(find.text('Leave this payment?'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(cubit.state.amount, '10000');
      expect(source, isNull);
      expect(find.text('Advanced settings'), findsWidgets);
      await tester.tap(find.text('Send UTXOs instead'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open Coins'));
      await tester.pumpAndSettle();
      expect(source, WalletKey(id: wallet.id, network: wallet.network));
      expect(find.byType(SendScreen), findsNothing);
      router.pop();
      await tester.pumpAndSettle();
      expect(find.text('Origin'), findsOneWidget);
      expect(find.byType(SendScreen), findsNothing);
    },
  );

  testWidgets(
    'confirmation absolute effective rate uses final fee and size, not cached quote',
    (tester) async {
      await pump(
        tester,
        state(step: SendStep.confirm).copyWith(
          selectedFeeOption: FeeSelection.custom,
          customFee: const AbsoluteFee(300),
          bitcoinAbsoluteFeesSat: 300,
          bitcoinTxSize: 150,
          feePreviewCache: const BitcoinFeePreviewCache(
            custom: BitcoinFeePreviewSlot(feeSat: 100, txSize: 100),
          ),
        ),
      );
      expect(find.text('300 sats'), findsOneWidget);
      expect(find.text('Custom · 2 sat/vB'), findsOneWidget);
      expect(find.textContaining('1 sat/vB'), findsNothing);
    },
  );

  testWidgets('mono Confirm retains signing and broadcast admission guards', (
    tester,
  ) async {
    await pump(
      tester,
      state(step: SendStep.confirm).copyWith(signingTransaction: true),
    );
    expect(tester.widget<BullButton>(find.byType(BullButton)).disabled, isTrue);
  });

  testWidgets('mono Confirm starts one confirmation for repeated taps', (
    tester,
  ) async {
    final cubit = await pump(
      tester,
      state(step: SendStep.confirm).copyWith(sendType: SendType.bitcoin),
    );
    final pending = Completer<void>();
    when(cubit.onConfirmTransactionClicked).thenAnswer((_) => pending.future);
    final confirm = tester.widget<BullButton>(find.byType(BullButton));

    confirm.onPressed();
    confirm.onPressed();
    await tester.pump();

    // The Send page never plays the payment status: the details own both
    // views, so no full-screen transition appears here.
    expect(find.byType(BullPaymentTransition), findsNothing);
    verify(cubit.onConfirmTransactionClicked).called(1);

    pending.complete();
    await tester.pump();
    expect(find.byType(BullPaymentTransition), findsNothing);
  });

  testWidgets(
    'payment animations off: no transition and one navigation to the details',
    (tester) async {
      final updates = StreamController<SendState>.broadcast();
      addTearDown(updates.close);
      final detailsViews = <String>[];
      final router = GoRouter(
        routes: [
          GoRoute(path: '/', builder: (_, _) => const SendScreen()),
          GoRoute(
            name: TransactionsRoute.transactionDetails.name,
            path: TransactionsRoute.transactionDetails.path,
            builder: (_, routeState) {
              detailsViews.add(routeState.uri.toString());
              return const Scaffold(body: Text('Details'));
            },
          ),
        ],
      );
      addTearDown(router.dispose);
      final cubit = await pump(
        tester,
        state(step: SendStep.confirm).copyWith(sendType: SendType.bitcoin),
        updates: updates.stream,
        router: router,
        animations: false,
      );
      final pending = Completer<void>();
      when(cubit.onConfirmTransactionClicked).thenAnswer((_) => pending.future);
      tester.widget<BullButton>(find.byType(BullButton)).onPressed();
      await tester.pump();
      expect(find.byType(BullPaymentTransition), findsNothing);
      verify(cubit.onConfirmTransactionClicked).called(1);

      updates.add(
        state(step: SendStep.confirm)
            .copyWith(sendType: SendType.bitcoin, txId: 'broadcast-tx'),
      );
      await tester.pumpAndSettle();
      pending.complete();
      await tester.pumpAndSettle();
      expect(find.byType(BullPaymentTransition), findsNothing);
      expect(find.text('Details'), findsOneWidget);
      expect(detailsViews, hasLength(1));
      expect(detailsViews.single, contains('view=details'));
    },
  );

  group('payment animations off: handoff gating', () {
    OrderSwapRecord order({String? payin, OrderSwapLocalStatus? status}) {
      final record = _OrderRecord();
      when(() => record.localId).thenReturn('order-1');
      when(() => record.localPayinTransactionId).thenReturn(payin);
      when(() => record.localStatus).thenReturn(
        status ??
            (payin == null
                ? OrderSwapLocalStatus.readyToBroadcast
                : OrderSwapLocalStatus.payinBroadcast),
      );
      when(() => record.hasFundsMoved).thenReturn(payin != null);
      when(() => record.inNetwork).thenReturn(OrderSwapNetwork.liquid);
      when(() => record.outNetwork).thenReturn(OrderSwapNetwork.bitcoin);
      when(() => record.order).thenReturn(null);
      return record;
    }

    GoRouter routerFor(List<String> opened) => GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, _) => const SendScreen()),
        GoRoute(
          name: TransactionsRoute.orderSwapTransactionDetails.name,
          path: TransactionsRoute.orderSwapTransactionDetails.path,
          builder: (_, routeState) {
            opened.add(routeState.uri.toString());
            return const Scaffold(body: Text('Details'));
          },
        ),
        GoRoute(
          path: '/other',
          builder: (_, _) => const Scaffold(body: Text('Other')),
        ),
        GoRoute(
          name: TransactionsRoute.transactionDetails.name,
          path: TransactionsRoute.transactionDetails.path,
          builder: (_, routeState) {
            opened.add(routeState.uri.toString());
            return const Scaffold(body: Text('Details'));
          },
        ),
        GoRoute(
          name: TransactionsRoute.payjoinTransactionDetailsByTxId.name,
          path: TransactionsRoute.payjoinTransactionDetailsByTxId.path,
          builder: (_, routeState) {
            opened.add(routeState.uri.toString());
            return const Scaffold(body: Text('Details'));
          },
        ),
      ],
    );

    testWidgets('a pre-existing order and a signing failure stay in the flow', (
      tester,
    ) async {
      final updates = StreamController<SendState>.broadcast();
      addTearDown(updates.close);
      final opened = <String>[];
      final router = routerFor(opened);
      addTearDown(router.dispose);
      final base = state(step: SendStep.confirm)
          .copyWith(sendType: SendType.bitcoin, lightningOrder: order());
      final cubit = await pump(
        tester,
        base,
        updates: updates.stream,
        router: router,
        animations: false,
      );
      final pending = Completer<void>();
      when(cubit.onConfirmTransactionClicked).thenAnswer((_) => pending.future);
      tester.widget<BullButton>(find.byType(BullButton)).onPressed();
      await tester.pump();
      updates.add(base.copyWith(signingTransaction: true));
      await tester.pump();
      updates.add(
        base.copyWith(
          signingTransaction: false,
          failure: const SendTransactionConfirmationFailure(),
        ),
      );
      await tester.pump();
      pending.complete();
      await tester.pumpAndSettle();
      expect(opened, isEmpty);
      expect(find.text('Details'), findsNothing);
      expect(find.byType(SendScreen), findsOneWidget);
    });

    testWidgets('an order whose payin broadcast now opens details once', (
      tester,
    ) async {
      final updates = StreamController<SendState>.broadcast();
      addTearDown(updates.close);
      final opened = <String>[];
      final router = routerFor(opened);
      addTearDown(router.dispose);
      final base = state(step: SendStep.confirm)
          .copyWith(sendType: SendType.bitcoin, lightningOrder: order());
      final cubit = await pump(
        tester,
        base,
        updates: updates.stream,
        router: router,
        animations: false,
      );
      final pending = Completer<void>();
      when(cubit.onConfirmTransactionClicked).thenAnswer((_) => pending.future);
      tester.widget<BullButton>(find.byType(BullButton)).onPressed();
      await tester.pump();
      updates.add(base.copyWith(signingTransaction: true));
      await tester.pump();
      expect(opened, isEmpty);
      updates.add(base.copyWith(lightningOrder: order(payin: 'payin-tx')));
      await tester.pumpAndSettle();
      pending.complete();
      await tester.pumpAndSettle();
      expect(opened, hasLength(1));
      expect(opened.single, contains('view=details'));
    });

    testWidgets(
      'a payin whose write failed after the receipt opens the wallet transaction',
      (tester) async {
        final updates = StreamController<SendState>.broadcast();
        addTearDown(updates.close);
        final opened = <String>[];
        final router = routerFor(opened);
        addTearDown(router.dispose);
        final base = state(step: SendStep.confirm)
            .copyWith(sendType: SendType.bitcoin, lightningOrder: order());
        final cubit = await pump(
          tester,
          base,
          updates: updates.stream,
          router: router,
          animations: false,
        );
        final pending = Completer<void>();
        when(cubit.onConfirmTransactionClicked)
            .thenAnswer((_) => pending.future);
        tester.widget<BullButton>(find.byType(BullButton)).onPressed();
        await tester.pump();
        // The receipt is in, but the order record never learned the payin:
        // it still reads as a broadcast of unknown outcome.
        updates.add(
          base.copyWith(
            step: SendStep.success,
            txId: 'payin-tx',
            lightningOrder: order(
              status: OrderSwapLocalStatus.broadcastUnknown,
            ),
            failure: const SendTransactionConfirmationFailure(),
          ),
        );
        await tester.pumpAndSettle();
        expect(opened, hasLength(1));
        expect(opened.single, contains('/transaction/payin-tx'));
        expect(opened.single, contains('walletId=mono'));
        pending.complete();
        await tester.pumpAndSettle();
      },
    );

    testWidgets('leaving the route while confirming never navigates later', (
      tester,
    ) async {
      final updates = StreamController<SendState>.broadcast();
      addTearDown(updates.close);
      final opened = <String>[];
      final router = routerFor(opened);
      addTearDown(router.dispose);
      final base = state(step: SendStep.confirm)
          .copyWith(sendType: SendType.bitcoin);
      final cubit = await pump(
        tester,
        base,
        updates: updates.stream,
        router: router,
        animations: false,
      );
      final pending = Completer<void>();
      when(cubit.onConfirmTransactionClicked).thenAnswer((_) => pending.future);
      tester.widget<BullButton>(find.byType(BullButton)).onPressed();
      await tester.pump();
      unawaited(router.push('/other'));
      await tester.pumpAndSettle();
      expect(find.text('Other'), findsOneWidget);
      updates.add(base.copyWith(txId: 'broadcast-tx'));
      await tester.pumpAndSettle();
      pending.complete();
      await tester.pumpAndSettle();
      expect(opened, isEmpty);
      expect(find.text('Details'), findsNothing);
    });

    PayjoinSenderSession sender(PayjoinStatus status, {String? txId}) =>
        PayjoinSenderSession(
          status: status,
          uri: 'bitcoin:bc1qaddr?amount=0.0005&pj=https://payjo.in',
          network: BitcoinNetwork.mainnet,
          walletId: 'w1',
          originalTransactionId: 'orig-tx',
          amount: Sats.fromInt(10000),
          createdAt: DateTime(2026),
          expiresAt: DateTime.now().add(const Duration(hours: 5)),
          transactionId: txId,
        );

    testWidgets('Payjoin shows plain progress and hands off once settled', (
      tester,
    ) async {
      final updates = StreamController<SendState>.broadcast();
      addTearDown(updates.close);
      final opened = <String>[];
      final router = routerFor(opened);
      addTearDown(router.dispose);
      final base = state(step: SendStep.confirm)
          .copyWith(sendType: SendType.bitcoin);
      final cubit = await pump(
        tester,
        base.copyWith(payjoinSender: sender(PayjoinStatus.started)),
        updates: updates.stream,
        router: router,
        animations: false,
      );
      final pending = Completer<void>();
      when(cubit.onConfirmTransactionClicked).thenAnswer((_) => pending.future);
      tester.widget<BullButton>(find.byType(BullButton)).onPressed();
      await tester.pump();
      updates.add(
        base.copyWith(
          step: SendStep.sending,
          txId: 'orig-tx',
          payjoinSender: sender(PayjoinStatus.requested),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(BullPaymentAnimation), findsNothing);
      expect(find.byType(BullPaymentTransition), findsNothing);
      // The session exists before the payjoin transaction does: its original
      // transaction id targets the details, never a final id that may never
      // come.
      expect(opened, hasLength(1));
      expect(opened.single, contains('/transaction/payjoin/tx/orig-tx'));
      expect(opened.single, contains('view=details'));
      updates.add(
        base.copyWith(
          step: SendStep.success,
          txId: 'final-tx',
          payjoinSender: sender(PayjoinStatus.completed, txId: 'final-tx'),
        ),
      );
      await tester.pumpAndSettle();
      pending.complete();
      await tester.pumpAndSettle();
      expect(opened, hasLength(1));
    });

    testWidgets(
      'Payjoin send hands off to the status on its original id, never inside',
      (tester) async {
        final updates = StreamController<SendState>.broadcast();
        addTearDown(updates.close);
        final opened = <String>[];
        final router = routerFor(opened);
        addTearDown(router.dispose);
        final base = state(step: SendStep.confirm)
            .copyWith(sendType: SendType.bitcoin);
        final cubit = await pump(
          tester,
          base.copyWith(payjoinSender: sender(PayjoinStatus.started)),
          updates: updates.stream,
          router: router,
        );
        final pending = Completer<void>();
        when(cubit.onConfirmTransactionClicked)
            .thenAnswer((_) => pending.future);
        tester.widget<BullButton>(find.byType(BullButton)).onPressed();
        await tester.pump();

        // The Send page renders neither the status nor an embedded animation:
        // the details own both, behind their Status | Details bar.
        expect(find.byType(BullPaymentTransition), findsNothing);
        expect(find.byType(BullPaymentAnimation), findsNothing);
        expect(find.text('View Details'), findsNothing);
        expect(find.text('View status'), findsNothing);

        updates.add(
          base.copyWith(
            step: SendStep.sending,
            txId: 'orig-tx',
            payjoinSender: sender(PayjoinStatus.requested),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        expect(opened, hasLength(1));
        expect(opened.single, contains('/transaction/payjoin/tx/orig-tx'));
        expect(opened.single, isNot(contains('view=details')));

        updates.add(
          base.copyWith(
            step: SendStep.success,
            payjoinSender: sender(PayjoinStatus.completed, txId: 'final-tx'),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        pending.complete();
        await tester.pumpAndSettle();
        expect(opened, hasLength(1));
      },
    );

    testWidgets(
      'a payjoin attempt without a session does not swallow the next handoff',
      (tester) async {
        final updates = StreamController<SendState>.broadcast();
        addTearDown(updates.close);
        final opened = <String>[];
        final router = routerFor(opened);
        addTearDown(router.dispose);
        final base = state(step: SendStep.confirm)
            .copyWith(sendType: SendType.bitcoin);
        final cubit = await pump(
          tester,
          base.copyWith(payjoinSender: sender(PayjoinStatus.started)),
          updates: updates.stream,
          router: router,
          animations: false,
        );
        var pending = Completer<void>();
        when(cubit.onConfirmTransactionClicked)
            .thenAnswer((_) => pending.future);
        tester.widget<BullButton>(find.byType(BullButton)).onPressed();
        await tester.pump();
        // The negotiation ended before a session existed.
        updates.add(
          base.copyWith(failure: const SendTransactionConfirmationFailure()),
        );
        await tester.pumpAndSettle();
        pending.complete();
        await tester.pumpAndSettle();
        expect(opened, isEmpty);

        // The retry is a plain send: it still hands off to its details.
        pending = Completer<void>();
        when(cubit.onConfirmTransactionClicked)
            .thenAnswer((_) => pending.future);
        tester.widget<BullButton>(find.byType(BullButton)).onPressed();
        await tester.pump();
        updates.add(base.copyWith(txId: 'broadcast-tx'));
        await tester.pumpAndSettle();
        expect(opened, hasLength(1));
        expect(opened.single, contains('/transaction/broadcast-tx'));
        pending.complete();
        await tester.pumpAndSettle();
      },
    );

    testWidgets('a settling Payjoin never re-opens the details', (
      tester,
    ) async {
      final updates = StreamController<SendState>.broadcast();
      addTearDown(updates.close);
      final opened = <String>[];
      final router = routerFor(opened);
      addTearDown(router.dispose);
      final base = state(step: SendStep.confirm)
          .copyWith(sendType: SendType.bitcoin);
      final cubit = await pump(
        tester,
        base.copyWith(payjoinSender: sender(PayjoinStatus.requested)),
        updates: updates.stream,
        router: router,
      );
      final pending = Completer<void>();
      when(cubit.onConfirmTransactionClicked).thenAnswer((_) => pending.future);
      tester.widget<BullButton>(find.byType(BullButton)).onPressed();
      await tester.pump();

      updates.add(
        base.copyWith(
          step: SendStep.sending,
          payjoinSender: sender(PayjoinStatus.requested),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(opened, hasLength(1));

      updates.add(
        base.copyWith(
          step: SendStep.success,
          payjoinSender: sender(PayjoinStatus.aborted),
        ),
      );
      await tester.pumpAndSettle();
      pending.complete();
      await tester.pumpAndSettle();

      expect(opened, hasLength(1));
      expect(opened.single, contains('/transaction/payjoin/tx/orig-tx'));
      expect(Uri.parse(opened.single).queryParameters['walletId'], 'w1');
      expect(opened.single, isNot(contains('view=details')));
    });
  });

  testWidgets('payment animations on: broadcast opens status once', (
    tester,
  ) async {
    final updates = StreamController<SendState>.broadcast();
    addTearDown(updates.close);
    final opened = <String>[];
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, _) => const SendScreen()),
        GoRoute(
          name: TransactionsRoute.transactionDetails.name,
          path: TransactionsRoute.transactionDetails.path,
          builder: (_, routeState) {
            opened.add(routeState.uri.toString());
            return const Scaffold(body: Text('Details'));
          },
        ),
      ],
    );
    addTearDown(router.dispose);
    final cubit = await pump(
      tester,
      state(step: SendStep.confirm).copyWith(sendType: SendType.bitcoin),
      updates: updates.stream,
      router: router,
    );
    final pending = Completer<void>();
    when(cubit.onConfirmTransactionClicked).thenAnswer((_) => pending.future);
    tester.widget<BullButton>(find.byType(BullButton)).onPressed();
    await tester.pump();
    expect(find.byType(BullPaymentTransition), findsNothing);
    updates.add(
      state(step: SendStep.confirm)
          .copyWith(sendType: SendType.bitcoin, txId: ''),
    );
    await tester.pump();
    expect(opened, isEmpty);
    updates.add(
      state(step: SendStep.confirm)
          .copyWith(sendType: SendType.bitcoin, txId: 'broadcast-tx'),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(opened, hasLength(1));
    expect(opened.single, isNot(contains('view=details')));
    pending.complete();
    await tester.pumpAndSettle();
  });

  for (final animations in [true, false]) {
    testWidgets('Liquid broadcast passes private wallet context: $animations', (
      tester,
    ) async {
      final updates = StreamController<SendState>.broadcast();
      addTearDown(updates.close);
      final extras = <Object?>[];
      final uris = <Uri>[];
      final router = GoRouter(
        routes: [
          GoRoute(path: '/', builder: (_, _) => const SendScreen()),
          GoRoute(
            name: TransactionsRoute.transactionDetails.name,
            path: TransactionsRoute.transactionDetails.path,
            builder: (_, state) {
              extras.add(state.extra);
              uris.add(state.uri);
              return const Scaffold(body: Text('Details'));
            },
          ),
        ],
      );
      addTearDown(router.dispose);
      final base = liquidState(step: SendStep.confirm);
      final cubit = await pump(
        tester,
        base,
        updates: updates.stream,
        router: router,
        animations: animations,
      );
      final pending = Completer<void>();
      when(cubit.onConfirmTransactionClicked).thenAnswer((_) => pending.future);
      tester.widget<BullButton>(find.byType(BullButton)).onPressed();
      await tester.pump();
      updates.add(base.copyWith(txId: 'liquid-tx'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(extras, [(txId: 'liquid-tx', walletId: 'liquid', isLiquid: true)]);
      expect(uris.single.queryParameters.containsKey('isLiquid'), isFalse);
      expect(
        uris.single.queryParameters['view'],
        animations ? isNull : 'details',
      );
      pending.complete();
      await tester.pump();
    });
  }

  testWidgets('back during signing does not navigate after broadcast', (
    tester,
  ) async {
    final updates = StreamController<SendState>.broadcast();
    addTearDown(updates.close);
    final opened = <String>[];
    final router = GoRouter(
      initialLocation: '/send',
      routes: [
        // A route to pop back to, so Back actually leaves the Send page.
        GoRoute(
          path: '/',
          builder: (_, _) => const Scaffold(body: Text('Home')),
          routes: [
            GoRoute(path: 'send', builder: (_, _) => const SendScreen()),
          ],
        ),
        GoRoute(
          name: TransactionsRoute.transactionDetails.name,
          path: TransactionsRoute.transactionDetails.path,
          builder: (_, state) {
            opened.add(state.uri.toString());
            return const Scaffold(body: Text('Details'));
          },
        ),
      ],
    );
    addTearDown(router.dispose);
    final base = state(step: SendStep.confirm)
        .copyWith(sendType: SendType.bitcoin);
    final cubit = await pump(
      tester,
      base,
      updates: updates.stream,
      router: router,
    );
    final pending = Completer<void>();
    when(cubit.onConfirmTransactionClicked).thenAnswer((_) => pending.future);
    tester.widget<BullButton>(find.byType(BullButton)).onPressed();
    await tester.pump();
    await tester.binding.handlePopRoute();
    await tester.pump();
    updates.add(base.copyWith(txId: 'broadcast-tx'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(opened, isEmpty);
    pending.complete();
    await tester.pump();
  });

  testWidgets('Silent Payments hand off to their payment details', (
    tester,
  ) async {
    final updates = StreamController<SendState>.broadcast();
    addTearDown(updates.close);
    final opened = <String>[];
    final payments = <SpPayment>[];
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, _) => const SendScreen()),
        GoRoute(
          name: 'spTransactionDetails',
          path: '/sp-transaction-details',
          builder: (_, state) {
            opened.add(state.uri.toString());
            payments.add(state.extra as SpPayment);
            return const Scaffold(body: Text('Payment details'));
          },
        ),
        GoRoute(
          name: TransactionsRoute.transactionDetails.name,
          path: TransactionsRoute.transactionDetails.path,
          builder: (_, state) {
            opened.add(state.uri.toString());
            return const Scaffold(body: Text('Details'));
          },
        ),
      ],
    );
    addTearDown(router.dispose);
    final base = state(step: SendStep.confirm).copyWith(
      sendType: SendType.bitcoin,
      selectedWallet: SendWalletSp(
        label: 'Silent Payments',
        network: BitcoinNetwork.mainnet,
        balanceSat: BigInt.from(100000),
      ),
    );
    final cubit = await pump(
      tester,
      base,
      updates: updates.stream,
      router: router,
      silent: true,
    );
    final pending = Completer<void>();
    when(cubit.onConfirmTransactionClicked).thenAnswer((_) => pending.future);
    tester.widget<BullButton>(find.byType(BullButton).last).onPressed();
    await tester.pump();
    updates.add(base.copyWith(txId: 'silent-tx', step: SendStep.success));
    await tester.pump();
    // The txid is durable identity: the details take over from it, never the
    // send flow's own success screen, and never the artificial sp wallet.
    pending.complete();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(opened, hasLength(1));
    expect(opened.single, contains('/sp-transaction-details'));
    final payment = payments.single;
    expect(payment.txid, 'silent-tx');
    expect(payment.direction, SpPaymentDirection.send);
    expect(payment.status, SpPaymentStatus.unconfirmed);
    expect(payment.network, BitcoinNetwork.mainnet);
    expect(payment.amountSat, Sats.fromInt(10000));
    expect(payment.feeSat, Sats.fromInt(200));
    expect(find.text('Payment details'), findsOneWidget);
    expect(find.byType(SendSucessScreen), findsNothing);
  });

  testWidgets('Bitcoin broadcast and confirmation navigate only once', (
    tester,
  ) async {
    final updates = StreamController<SendState>.broadcast();
    addTearDown(updates.close);
    final opened = <String>[];
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, _) => const SendScreen()),
        GoRoute(
          name: TransactionsRoute.transactionDetails.name,
          path: TransactionsRoute.transactionDetails.path,
          builder: (_, routeState) {
            opened.add(routeState.uri.toString());
            return const Scaffold(body: Text('Details'));
          },
        ),
      ],
    );
    addTearDown(router.dispose);
    final base = state(step: SendStep.confirm)
        .copyWith(sendType: SendType.bitcoin);
    final cubit = await pump(
      tester,
      base,
      updates: updates.stream,
      router: router,
    );
    final pending = Completer<void>();
    when(cubit.onConfirmTransactionClicked).thenAnswer((_) => pending.future);
    tester.widget<BullButton>(find.byType(BullButton)).onPressed();
    await tester.pump();

    updates.add(base.copyWith(txId: 'broadcast-tx'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(opened, hasLength(1));
    expect(opened.single, isNot(contains('view=details')));

    updates.add(
      base.copyWith(
        txId: 'broadcast-tx',
        walletTransaction: WalletTransaction(
          walletId: 'mono',
          network: BitcoinNetwork.mainnet,
          direction: WalletTransactionDirection.outgoing,
          status: WalletTransactionStatus.confirmed,
          txId: 'broadcast-tx',
          amountSat: 10000,
          feeSat: 200,
          vsize: 140,
          inputs: const [],
          outputs: const [],
          isRbf: false,
        ),
      ),
    );
    await tester.pump();
    expect(opened, hasLength(1));
    pending.complete();
    await tester.pumpAndSettle();
  });

  testWidgets('a Bitcoin send never stops on a sending or success page', (
    tester,
  ) async {
    final updates = StreamController<SendState>.broadcast();
    addTearDown(updates.close);
    final log = _RouteLog();
    final router = GoRouter(
      observers: [log],
      routes: [
        GoRoute(path: '/', builder: (_, _) => const SendScreen()),
        GoRoute(
          name: TransactionsRoute.transactionDetails.name,
          path: TransactionsRoute.transactionDetails.path,
          builder: (_, _) => const Scaffold(body: Text('Details')),
        ),
      ],
    );
    addTearDown(router.dispose);
    final base = state(step: SendStep.confirm)
        .copyWith(sendType: SendType.bitcoin);
    final cubit = await pump(
      tester,
      base,
      updates: updates.stream,
      router: router,
    );
    final pending = Completer<void>();
    when(cubit.onConfirmTransactionClicked).thenAnswer((_) => pending.future);
    tester.widget<BullButton>(find.byType(BullButton)).onPressed();
    await tester.pump();

    // Signing and broadcasting happen on the review the user confirmed.
    updates.add(base.copyWith(step: SendStep.sending));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    // Still the review of the confirmed payment, on the one route, with no
    // page of another step in its place.
    expect(log.pushed, ['/']);
    expect(find.byType(SendPaymentReview), findsOneWidget);
    expect(find.byType(SendPaymentPage), findsNothing);
    expect(find.byType(SendSucessScreen), findsNothing);
    expect(find.text('Sending'), findsNothing);

    updates.add(base.copyWith(step: SendStep.success, txId: 'broadcast-tx'));
    await tester.pump();
    pending.complete();
    await tester.pumpAndSettle();
    expect(log.pushed, ['/', TransactionsRoute.transactionDetails.name]);
    expect(find.text('Details'), findsOneWidget);
    expect(find.byType(SendPaymentReview), findsNothing);
    expect(find.byType(SendSucessScreen), findsNothing);
  });

  testWidgets('the review is inert while the send is sending', (tester) async {
    final updates = StreamController<SendState>.broadcast();
    addTearDown(updates.close);
    final log = _RouteLog();
    final router = GoRouter(
      observers: [log],
      routes: [
        GoRoute(path: '/', builder: (_, _) => const Text('Home')),
        GoRoute(path: '/send', builder: (_, _) => const SendScreen()),
        GoRoute(
          name: TransactionsRoute.transactionDetails.name,
          path: TransactionsRoute.transactionDetails.path,
          builder: (_, _) => const Scaffold(body: Text('Details')),
        ),
      ],
    );
    addTearDown(router.dispose);
    final base = state(step: SendStep.confirm)
        .copyWith(sendType: SendType.bitcoin);
    final cubit = await pump(
      tester,
      base,
      updates: updates.stream,
      router: router,
    );
    unawaited(router.push('/send'));
    await tester.pumpAndSettle();
    final pending = Completer<void>();
    when(cubit.onConfirmTransactionClicked).thenAnswer((_) => pending.future);
    tester.widget<BullButton>(find.byType(BullButton)).onPressed();
    await tester.pump();

    // The cubit keeps sending after the confirmation call stopped waiting.
    updates.add(base.copyWith(step: SendStep.sending));
    await tester.pump();
    pending.complete();
    await tester.pumpAndSettle();

    expect(find.byType(SendPaymentReview), findsOneWidget);
    final confirm = find.widgetWithText(BullButton, 'Confirm');
    expect(tester.widget<BullButton>(confirm).disabled, isTrue);
    await tester.tap(confirm, warnIfMissed: false);
    await tester.tap(find.byTooltip('Back'), warnIfMissed: false);
    await tester.pump();
    verifyNever(cubit.backClicked);
    verify(cubit.onConfirmTransactionClicked).called(1);

    // The system back gesture does not leave the review either.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(SendPaymentReview), findsOneWidget);
    expect(find.text('Home'), findsNothing);

    updates.add(base.copyWith(step: SendStep.success, txId: 'broadcast-tx'));
    await tester.pumpAndSettle();
    expect(log.pushed.last, TransactionsRoute.transactionDetails.name);
    expect(find.text('Details'), findsOneWidget);
  });

  testWidgets('a handoff covered by another route runs once it is back', (
    tester,
  ) async {
    final updates = StreamController<SendState>.broadcast();
    addTearDown(updates.close);
    final log = _RouteLog();
    final router = GoRouter(
      observers: [log],
      routes: [
        GoRoute(path: '/', builder: (_, _) => const SendScreen()),
        GoRoute(path: '/cover', builder: (_, _) => const Text('Cover')),
        GoRoute(
          name: TransactionsRoute.transactionDetails.name,
          path: TransactionsRoute.transactionDetails.path,
          builder: (_, _) => const Scaffold(body: Text('Details')),
        ),
      ],
    );
    addTearDown(router.dispose);
    final base = state(step: SendStep.confirm)
        .copyWith(sendType: SendType.bitcoin);
    await pump(tester, base, updates: updates.stream, router: router);
    unawaited(router.push('/cover'));
    await tester.pumpAndSettle();

    updates.add(base.copyWith(step: SendStep.success, txId: 'late-tx'));
    await tester.pumpAndSettle();
    expect(log.pushed, ['/', '/cover']);

    // What waits under the covering route is never a dead end.
    final bar = find.descendant(
      of: find.byType(SendScreen, skipOffstage: false),
      matching: find.byType(BullTopBar, skipOffstage: false),
      skipOffstage: false,
    );
    expect(tester.widget<BullTopBar>(bar).onAction, isNotNull);

    router.pop();
    await tester.pumpAndSettle();
    expect(log.pushed.last, TransactionsRoute.transactionDetails.name);
    expect(find.text('Details'), findsOneWidget);
  });

  testWidgets('a success the flow did not hand off still opens the details', (
    tester,
  ) async {
    final log = _RouteLog();
    final router = GoRouter(
      observers: [log],
      routes: [
        GoRoute(path: '/', builder: (_, _) => const SendScreen()),
        GoRoute(
          name: TransactionsRoute.transactionDetails.name,
          path: TransactionsRoute.transactionDetails.path,
          builder: (_, _) => const Scaffold(body: Text('Details')),
        ),
      ],
    );
    addTearDown(router.dispose);
    await pump(
      tester,
      state(step: SendStep.success)
          .copyWith(sendType: SendType.bitcoin, txId: 'resumed-tx'),
      router: router,
    );
    expect(log.pushed, ['/', TransactionsRoute.transactionDetails.name]);
    expect(find.text('Details'), findsOneWidget);
    expect(find.byType(SendSucessScreen), findsNothing);
  });

  testWidgets('a success naming nothing to open keeps the success page', (
    tester,
  ) async {
    final log = _RouteLog();
    final router = GoRouter(
      observers: [log],
      routes: [GoRoute(path: '/', builder: (_, _) => const SendScreen())],
    );
    addTearDown(router.dispose);
    await pump(
      tester,
      state(step: SendStep.success).copyWith(sendType: SendType.bitcoin),
      router: router,
    );
    expect(log.pushed, ['/']);
    expect(find.byType(SendSucessScreen), findsOneWidget);
  });

  testWidgets('mono MAX review shows the actual drain recipient amount', (
    tester,
  ) async {
    await pump(
      tester,
      state(
        step: SendStep.confirm,
        max: true,
      ).copyWith(confirmedAmountSat: 999800),
    );
    expect(find.text('80,000 sats'), findsOneWidget);
    expect(find.text('80,200 sats'), findsOneWidget);
  });
  testWidgets('mono Total uses the real current preset preview size', (
    tester,
  ) async {
    await pump(tester, state());
    await tester.tap(find.byType(BullSettingsEntryTile));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Custom'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Total (sats)'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.descendant(
        of: find.byType(BullInputText),
        matching: find.byType(TextField),
      ),
      '200',
    );
    await tester.pumpAndSettle();
    expect(
      tester.widget<BullInputText>(find.byType(BullInputText)).onDone,
      isNotNull,
    );
  });
  testWidgets('mono unchanged Custom submit invalidates an old Custom PSBT', (
    tester,
  ) async {
    final cubit = await pump(tester, state());
    await tester.tap(find.byType(BullSettingsEntryTile));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Custom'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(BullInputText),
        matching: find.byType(TextField),
      ),
    );
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    verifyInOrder([
      () => cubit.armCustomFee(const RelativeFee(500)),
      () => cubit.customFeesChanged(const RelativeFee(500)),
    ]);
  });
  testWidgets('mono untouched Custom cancellation preserves a MAX preview', (
    tester,
  ) async {
    final cubit = await pump(tester, state(max: true));
    await tester.tap(find.byType(BullSettingsEntryTile));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Custom'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Back').last);
    await tester.pumpAndSettle();
    verifyNever(cubit.clearBitcoinFeePreviews);
  });
  testWidgets(
    'mono Confirm blocks a retained fee during broadcast or failure',
    (tester) async {
      for (final value in [
        state(step: SendStep.confirm).copyWith(broadcastingTransaction: true),
        state(step: SendStep.confirm)
            .copyWith(failure: const SendInsufficientFundsForFeesFailure()),
      ]) {
        await tester.pumpWidget(const SizedBox());
        await pump(tester, value);
        expect(
          tester.widget<BullButton>(find.byType(BullButton)).disabled,
          isTrue,
        );
      }
    },
  );
  const failureLocale = Locale('fr');
  final failureLabels = lookupSendLocalizations(failureLocale);
  for (final (kind, failure, messages) in <(String, SendFailure, List<String>)>[
    (
      'build',
      const SendTransactionBuildFailure('internal build detail'),
      [failureLabels.sendErrorBuildFailed],
    ),
    (
      'confirmation',
      const SendTransactionConfirmationFailure(
        logMessage: 'internal signing detail',
      ),
      [failureLabels.sendErrorConfirmationFailed],
    ),
    (
      'broadcast',
      const SendTransactionConfirmationFailure(
        isBroadcastFailure: true,
        logMessage: 'internal broadcast detail',
      ),
      [
        failureLabels.sendErrorConfirmationFailed,
        failureLabels.sendErrorBroadcastFailed,
      ],
    ),
  ]) {
    testWidgets('mono review presents localized $kind failure', (tester) async {
      await pump(
        tester,
        state(step: SendStep.confirm).copyWith(failure: failure),
        locale: failureLocale,
      );

      for (final message in messages) {
        expect(find.text(message).hitTestable(), findsOneWidget);
      }
      expect(find.textContaining('internal '), findsNothing);
      expect(
        tester.widget<BullButton>(find.byType(BullButton)).disabled,
        failure is SendTransactionBuildFailure,
      );
    });
  }

  testWidgets(
    'mono review warns only when the legacy fee threshold is exceeded',
    (tester) async {
      final incoming = StreamController<SendState>.broadcast(sync: true);
      addTearDown(incoming.close);
      final ordinary = state(step: SendStep.confirm);
      expect(ordinary.showFeeWarning, isFalse);
      await pump(tester, ordinary, updates: incoming.stream);

      final warning = find.text('High fee warning');
      expect(warning, findsNothing);

      final boundary = ordinary.copyWith(bitcoinAbsoluteFeesSat: 500);
      expect(boundary.showFeeWarning, isFalse);
      incoming.add(boundary);
      await tester.pumpAndSettle();
      expect(warning, findsNothing);

      final high = ordinary.copyWith(bitcoinAbsoluteFeesSat: 600);
      expect(high.showFeeWarning, isTrue);
      incoming.add(high);
      await tester.pumpAndSettle();
      expect(warning.hitTestable(), findsOneWidget);
      expect(
        find.text('Total fee is 6.00% of the amount you are sending'),
        findsOneWidget,
      );
      expect(
        tester.widget<BullButton>(find.byType(BullButton)).disabled,
        isFalse,
      );

      incoming.add(ordinary);
      await tester.pumpAndSettle();
      expect(warning, findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('mono fiat review retains entered amount and rate time', (
    tester,
  ) async {
    await pump(
      tester,
      state(step: SendStep.confirm).copyWith(
        confirmedAmountSat: 25000,
        confirmedConversion: SendAmountConversion(
          enteredText: '31.25',
          currencyCode: 'CAD',
          rate: 125000,
          // Price timestamps are local instants; the review shows them as-is.
          quotedAt: DateTime(2026, 11, 19, 14, 32),
          sats: Sats.fromInt(25000),
        ),
      ),
    );
    expect(find.text('You entered 31.25 CAD · rate of 14:32'), findsOneWidget);
  });
  testWidgets('mono Total adopts a slow preset preview without reopening', (
    tester,
  ) async {
    final updates = StreamController<SendState>.broadcast(sync: true);
    addTearDown(updates.close);
    final initial = state().copyWith(
      feePreviewCache: BitcoinFeePreviewCache.empty,
    );
    await pump(tester, initial, updates: updates.stream);
    await tester.tap(find.byType(BullSettingsEntryTile));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Custom'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Total (sats)'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.descendant(
        of: find.byType(BullInputText),
        matching: find.byType(TextField),
      ),
      '200',
    );
    await tester.pumpAndSettle();
    expect(
      tester.widget<BullInputText>(find.byType(BullInputText)).onDone,
      isNull,
    );
    updates.add(initial.copyWith(feePreviewCache: state().feePreviewCache));
    await tester.pumpAndSettle();
    expect(
      tester.widget<BullInputText>(find.byType(BullInputText)).onDone,
      isNotNull,
    );
  });
}
