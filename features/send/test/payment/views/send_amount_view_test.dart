import '../testing/send_test_localizations.dart';

import 'package:send/setup.dart' show SendLocalizations;
import 'package:send/src/payment/domain/send_source.dart';

import '../testing/send_source_fixture.dart';

import 'package:secrets/secrets.dart' show WalletSigner;
import 'package:primitives/primitives.dart' show BitcoinNetwork;
import 'package:bull_pricer/bull_pricer.dart';
import 'package:primitives/primitives.dart' show BitcoinUnit;
import 'package:send/src/payment/presentation/send_wallet_view.dart';

import 'dart:async';

import 'package:bull_ui/app_theme.dart';
import 'package:satoshifier/payment_request.dart';
import 'package:bull_ui/bull_ui.dart'
    show
        BullAmountScope,
        BullAmountSnapshot,
        BullAmountUnitToggle,
        BullAmountInput,
        BullButton,
        BullDropdown,
        BullInlineTextButton,
        BullSettingsEntryTile,
        BullSwitch,
        BullValueLink,
        bullUiLocalizationsDelegate;
import 'package:send/src/payment/domain/send_failure.dart';
import 'package:send/src/payment/presentation/bloc/send_cubit.dart';
import 'package:send/src/payment/presentation/bloc/send_state.dart';
import 'package:send/src/payment/views/send_view.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:coins/testing.dart';

class _MockSendCubit extends Mock implements SendCubit {}

SendSource _wallet({WalletSigner signer = WalletSigner.local}) =>
    sendSourceFixture(
      signer: signer,
      id: 'wallet',
      network: BitcoinNetwork.mainnet,
      signerDevice: null,
      balanceSat: BigInt.from(1000000),
    );

void main() {
  testWidgets(
    'invalid canonical entry blocks Continue despite previous positive sats',
    (tester) async {
      final cubit = _MockSendCubit();
      final state = SendState(
        amount: '2500',
        inputAmountCurrencyCode: BitcoinUnit.sats.code,
        amountEntryValid: false,
      );
      expect(state.effectiveAmountSat, greaterThan(0));
      expect(state.hasValidAmountEntry, isFalse);
      when(() => cubit.state).thenReturn(state);
      when(() => cubit.stream).thenAnswer((_) => const Stream.empty());
      final controller = TextEditingController(text: 'invalid');
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.themeData(AppThemeType.light),
          localizationsDelegates: const [
            bullUiLocalizationsDelegate,
            ...sendTestLocalizationsDelegates,
          ],
          supportedLocales: SendLocalizations.supportedLocales,
          home: BlocProvider<SendCubit>.value(
            value: cubit,
            child: Scaffold(
              body: SendAmountConfirmButton(amountController: controller),
            ),
          ),
        ),
      );
      final action = find.byWidgetPredicate(
        (w) => w is BullButton && w.label == 'Next',
      );
      expect(tester.widget<BullButton>(action).disabled, isTrue);
      await tester.tap(action, warnIfMissed: false);
      verifyNever(() => cubit.onAmountConfirmed());
      verifyNever(() => cubit.amountChanged(amount: any(named: 'amount')));
    },
  );

  for (final entry in <String, PaymentRequest>{
    'PSBT': const PaymentRequest.psbt(psbt: 'cHNidP8='),
    '2,500 SATS VIA BITCOIN TO': const PaymentRequest.bip21(
      network: BitcoinNetwork.mainnet,
      uri: 'bitcoin:bc1qfirst?amount=0.000025',
      address: 'bc1qfirst',
      amountSat: 2500,
    ),
    'Coffee shop': const PaymentRequest.bip21(
      network: BitcoinNetwork.mainnet,
      uri: 'bitcoin:bc1qfirst?label=Coffee%20shop',
      address: 'bc1qfirst',
      label: 'Coffee shop',
    ),
    '2,500 SATS VIA LIGHTNING TO': const PaymentRequest.bolt11(
      invoice: 'lnbc25u1fixture',
      amountSat: 2500,
      paymentHash: 'hash',
      expiresAt: 9999999999,
      isTestnet: false,
    ),
  }.entries) {
    testWidgets('destination card identifies ${entry.key}', (tester) async {
      final cubit = _MockSendCubit();
      when(() => cubit.isSpMode).thenReturn(false);
      when(cubit.readShowPaymentAnimations).thenAnswer((_) async => true);
      when(() => cubit.state)
          .thenReturn(SendState(paymentRequest: entry.value));
      when(() => cubit.stream).thenAnswer((_) => const Stream.empty());
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.themeData(AppThemeType.light),
          localizationsDelegates: const [
            bullUiLocalizationsDelegate,
            ...sendTestLocalizationsDelegates,
          ],
          supportedLocales: SendLocalizations.supportedLocales,
          home: BlocProvider<SendCubit>.value(
            value: cubit,
            child: const Scaffold(body: AddressField()),
          ),
        ),
      );
      expect(find.text(entry.key), findsOneWidget);
      if (entry.value is PsbtPaymentRequest) {
        expect(find.textContaining('VIA '), findsNothing);
      }
      final fullValue = switch (entry.value) {
        PsbtPaymentRequest(:final psbt) => psbt,
        Bip21PaymentRequest(:final uri) => uri,
        Bolt11PaymentRequest(:final invoice) => invoice,
        _ => fail('Unexpected destination fixture'),
      };
      expect(
        tester.widget<BullValueLink>(find.byType(BullValueLink)).value,
        fullValue,
      );
    });
  }
  for (final (address, label) in [
    ('sp1qexample', 'VIA SILENT PAYMENTS TO'),
    ('bc1qexample', 'VIA BITCOIN TO'),
  ]) {
    testWidgets('a silent payments send labels $address $label', (
      tester,
    ) async {
      Device.screen = const Size(800, 1600);
      final cubit = _MockSendCubit();
      when(() => cubit.isSpMode).thenReturn(true);
      when(cubit.readShowPaymentAnimations).thenAnswer((_) async => true);
      when(() => cubit.stream).thenAnswer((_) => const Stream.empty());
      when(() => cubit.state).thenReturn(
        SendState(
          copiedRawPaymentRequest: address,
          paymentRequest: PaymentRequest.bitcoin(
            address: address,
            isTestnet: false,
          ),
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.themeData(AppThemeType.light),
          localizationsDelegates: sendTestLocalizationsDelegates,
          supportedLocales: SendLocalizations.supportedLocales,
          home: BlocProvider<SendCubit>.value(
            value: cubit,
            child: const Scaffold(body: AddressField()),
          ),
        ),
      );
      expect(find.text(label), findsOneWidget);
    });
  }
  testWidgets('offers Add actions after enabling multiple recipients', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 1600);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    Device.screen = const Size(800, 1600);
    final wallet = _wallet(signer: WalletSigner.remote);
    final state = SendState(
      sendType: SendType.bitcoin,
      wallets: [wallet],
      selectedWallet: SendWalletBitcoin(wallet),
      paymentRequest: const PaymentRequest.bitcoin(
        address: 'bc1qfirst',
        isTestnet: false,
      ),
      copiedRawPaymentRequest: 'bc1qfirst',
      recipientDrafts: const [
        (
          id: 0,
          address: 'bc1qfirst',
          amount: '',
          receivesRemainder: false,
          isValid: true,
        ),
      ],
    );
    final cubit = _MockSendCubit();
    when(() => cubit.isSpMode).thenReturn(false);
    when(cubit.readShowPaymentAnimations).thenAnswer((_) async => true);
    when(() => cubit.state).thenReturn(state);
    when(() => cubit.stream).thenAnswer((_) => const Stream.empty());

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.themeData(AppThemeType.light),
        localizationsDelegates: const [
          bullUiLocalizationsDelegate,
          ...sendTestLocalizationsDelegates,
        ],
        builder: _amountScope,
        supportedLocales: SendLocalizations.supportedLocales,
        home: BlocProvider<SendCubit>.value(
          value: cubit,
          child: const SendView(),
        ),
      ),
    );
    await tester.pump();

    expect(find.byType(SendAddressView), findsOneWidget);
    expect(find.text('Add'), findsNothing);
    // Multiple recipients lives in Advanced settings.
    await tester.tap(find.byType(BullSettingsEntryTile));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byWidgetPredicate(
        (widget) =>
            widget is BullSwitch && !widget.value && widget.onChanged != null,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Add'), findsOneWidget);
    // The step bar also reads "Recipient"; the add action is in the form.
    expect(
      find.descendant(
        of: find.byType(SingleChildScrollView),
        matching: find.text('RECIPIENT'),
      ),
      findsOneWidget,
    );
    expect(find.text('MY WALLET'), findsOneWidget);
  });

  testWidgets(
    'fixed BIP21 amount stays locked and continues with the request amount',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(800, 1200);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      Device.screen = const Size(800, 1200);
      final wallet = _wallet();
      final state = SendState(
        step: SendStep.amount,
        sendType: SendType.bitcoin,
        wallets: [wallet],
        selectedWallet: SendWalletBitcoin(wallet),
        paymentRequest: const PaymentRequest.bip21(
          network: BitcoinNetwork.mainnet,
          uri: 'bitcoin:bc1qfirst?amount=0.000025',
          address: 'bc1qfirst',
          amountSat: 2500,
        ),
        bitcoinUnit: BitcoinUnit.sats,
        inputAmountCurrencyCode: BitcoinUnit.sats.code,
      );
      final cubit = _MockSendCubit();
      when(() => cubit.isSpMode).thenReturn(false);
      when(cubit.readShowPaymentAnimations).thenAnswer((_) async => true);
      when(() => cubit.state).thenReturn(state);
      when(() => cubit.stream).thenAnswer((_) => const Stream.empty());
      when(() => cubit.onAmountConfirmed()).thenAnswer((_) async {});
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.themeData(AppThemeType.light),
          localizationsDelegates: const [
            bullUiLocalizationsDelegate,
            ...sendTestLocalizationsDelegates,
          ],
          supportedLocales: SendLocalizations.supportedLocales,
          builder: _amountScope,
          home: BlocProvider<SendCubit>.value(
            value: cubit,
            child: const SendAmountView(),
          ),
        ),
      );
      expect(find.text('Amount set by the payment request'), findsOneWidget);
      expect(find.byType(BullAmountInput), findsNothing);
      expect(find.text('MAX'), findsNothing);
      final button = tester.widget<BullButton>(
        find.byWidgetPredicate((w) => w is BullButton && w.label == 'Next'),
      );
      expect(button.disabled, isFalse);
      await tester.tap(find.text('NEXT'));
      verify(() => cubit.onAmountConfirmed()).called(1);
      verifyNever(
        () => cubit.amountChanged(
          amount: any(named: 'amount'),
          isMax: any(named: 'isMax'),
        ),
      );
    },
  );

  testWidgets('renders a fixed recipient amount as editable', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 1200);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    Device.screen = const Size(800, 1200);
    final wallet = _wallet();
    final state = SendState(
      step: SendStep.amount,
      sendType: SendType.bitcoin,
      wallets: [wallet],
      selectedWallet: SendWalletBitcoin(wallet),
      paymentRequest: const PaymentRequest.bitcoin(
        address: 'bc1qfirst',
        isTestnet: false,
      ),
      amount: '10000',
      bitcoinUnit: BitcoinUnit.sats,
      inputAmountCurrencyCode: BitcoinUnit.sats.code,
      fiatCurrencyCodes: const ['USD'],
      fiatCurrencyCode: 'USD',
      exchangeRate: 50000,
      selectedUtxos: [walletUtxoFixture(walletId: wallet.id, sats: 75000)],
      recipientDrafts: const [
        (
          id: 0,
          address: 'bc1qfirst',
          amount: '10000',
          receivesRemainder: false,
          isValid: true,
        ),
      ],
    );
    final cubit = _MockSendCubit();
    when(() => cubit.isSpMode).thenReturn(false);
    when(cubit.readShowPaymentAnimations).thenAnswer((_) async => true);
    when(() => cubit.state).thenReturn(state);
    when(() => cubit.stream).thenAnswer((_) => const Stream.empty());
    when(() => cubit.amountChanged(amount: null, isMax: true))
        .thenAnswer((_) async {});

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.themeData(AppThemeType.light),
        localizationsDelegates: const [
          bullUiLocalizationsDelegate,
          ...sendTestLocalizationsDelegates,
        ],
        builder: _amountScope,
        supportedLocales: SendLocalizations.supportedLocales,
        home: BlocProvider<SendCubit>.value(
          value: cubit,
          child: const SendAmountView(),
        ),
      ),
    );
    await tester.pump();

    final input = tester.widget<BullAmountInput>(find.byType(BullAmountInput));
    expect(input.readOnly, isFalse);
    expect(input.isMax, isFalse);
    expect(find.text('MAX'), findsOneWidget);
    expect(find.text('Add Recipient'), findsNothing);
    expect(find.text('Send remaining balance'), findsNothing);
    expect(find.textContaining('Selected coins'), findsOneWidget);
    // Selected coins fix the wallet: From shows it but does not open.
    expect(
      tester
          .widget<BullDropdown<String>>(find.byType(BullDropdown<String>))
          .onChanged,
      isNull,
    );

    await tester.tap(find.widgetWithText(BullInlineTextButton, 'MAX'));
    verify(() => cubit.amountChanged(amount: null, isMax: true)).called(1);
  });

  testWidgets('single amount unit toggle keeps the canonical send draft', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 1200);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    Device.screen = const Size(800, 1200);
    final wallet = _wallet();
    var state = SendState(
      step: SendStep.amount,
      sendType: SendType.bitcoin,
      wallets: [wallet],
      selectedWallet: SendWalletBitcoin(wallet),
      paymentRequest: const PaymentRequest.bitcoin(
        address: 'bc1qfirst',
        isTestnet: false,
      ),
      amount: '10000',
      bitcoinUnit: BitcoinUnit.sats,
      inputAmountCurrencyCode: BitcoinUnit.sats.code,
      fiatCurrencyCodes: const ['USD'],
      fiatCurrencyCode: 'USD',
      exchangeRate: 50000,
      recipientDrafts: const [
        (
          id: 0,
          address: 'bc1qfirst',
          amount: '10000',
          receivesRemainder: false,
          isValid: true,
        ),
      ],
    );
    final cubit = _MockSendCubit();
    when(() => cubit.isSpMode).thenReturn(false);
    when(cubit.readShowPaymentAnimations).thenAnswer((_) async => true);
    when(() => cubit.state).thenAnswer((_) => state);
    when(() => cubit.stream).thenAnswer((_) => const Stream.empty());
    when(
      () => cubit.amountChanged(
        amount: any(named: 'amount'),
        isMax: any(named: 'isMax'),
      ),
    ).thenAnswer((invocation) async {
      final amount = invocation.namedArguments[#amount] as String?;
      if (amount != null) state = state.copyWith(amount: amount);
    });
    when(() => cubit.onAmountConfirmed()).thenAnswer((_) async {});

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.themeData(AppThemeType.light),
        localizationsDelegates: const [
          bullUiLocalizationsDelegate,
          ...sendTestLocalizationsDelegates,
        ],
        builder: _amountScope,
        supportedLocales: SendLocalizations.supportedLocales,
        home: MultiBlocProvider(
          providers: [BlocProvider<SendCubit>.value(value: cubit)],
          child: const SendAmountView(),
        ),
      ),
    );
    await tester.pump();

    final inputFinder = find.byType(BullAmountInput);
    final input = tester.widget<BullAmountInput>(inputFinder);
    expect(input.amountController.text, '10000');
    await tester.tap(
      find.descendant(
        of: inputFinder,
        matching: find.byType(BullAmountUnitToggle),
      ),
    );
    await tester.pump();
    expect(input.amountController.text, '10000');
    final editor = find.descendant(
      of: inputFinder,
      matching: find.byType(EditableText),
    );
    expect(tester.widget<EditableText>(editor).controller.text, '0.0001');
    verifyNever(
      () => cubit.amountChanged(
        amount: any(named: 'amount'),
        isMax: any(named: 'isMax'),
      ),
    );
    verifyNever(() => cubit.onCurrencyChanged(any()));

    await tester.enterText(
      find.descendant(of: inputFinder, matching: find.byType(TextField)),
      '0.0002',
    );
    await tester.pump();
    expect(input.amountController.text, '20000');
    verify(
      () => cubit.amountEntryChanged(
        sats: BigInt.from(20000),
        currencyCode: 'BTC',
        text: '0.0002',
        rate: null,
        quotedAt: null,
        isValid: true,
        isEdit: true,
      ),
    ).called(1);
    final continueButton = tester
        .widgetList<BullButton>(find.byType(BullButton))
        .singleWhere((button) => button.label == 'Next');
    expect(continueButton.disabled, isFalse);
    await tester.tap(find.byWidget(continueButton));
    await tester.pump();
    verify(() => cubit.onAmountConfirmed()).called(1);
    verifyNever(() => cubit.onCurrencyChanged(any()));
  });

  testWidgets('matches a refreshed wallet option by id', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 1200);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    Device.screen = const Size(800, 1200);
    final selectedWallet = _wallet();
    final refreshedWallet = sendSourceFixture(
      id: selectedWallet.id,
      network: selectedWallet.network,
      balanceSat: BigInt.from(900000),
    );
    final state = SendState(
      step: SendStep.amount,
      sendType: SendType.bitcoin,
      wallets: [refreshedWallet],
      selectedWallet: SendWalletBitcoin(selectedWallet),
      paymentRequest: const PaymentRequest.bitcoin(
        address: 'bc1qfirst',
        isTestnet: false,
      ),
      bitcoinUnit: BitcoinUnit.sats,
      inputAmountCurrencyCode: BitcoinUnit.sats.code,
      fiatCurrencyCodes: const ['USD'],
      fiatCurrencyCode: 'USD',
    );
    final cubit = _MockSendCubit();
    when(() => cubit.isSpMode).thenReturn(false);
    when(cubit.readShowPaymentAnimations).thenAnswer((_) async => true);
    when(() => cubit.state).thenReturn(state);
    when(() => cubit.stream).thenAnswer((_) => const Stream.empty());

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.themeData(AppThemeType.light),
        localizationsDelegates: const [
          bullUiLocalizationsDelegate,
          ...sendTestLocalizationsDelegates,
        ],
        builder: _amountScope,
        supportedLocales: SendLocalizations.supportedLocales,
        home: BlocProvider<SendCubit>.value(
          value: cubit,
          child: const SendAmountView(),
        ),
      ),
    );

    expect(tester.takeException(), isNull);
    expect(
      tester
          .widget<BullDropdown<String>>(find.byType(BullDropdown<String>))
          .value,
      selectedWallet.id,
    );
    expect(find.textContaining('available'), findsOneWidget);
  });

  testWidgets('renders a single remainder recipient with the MAX UI', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 1200);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    Device.screen = const Size(800, 1200);
    final wallet = _wallet();
    final state = SendState(
      step: SendStep.amount,
      sendType: SendType.bitcoin,
      wallets: [wallet],
      selectedWallet: SendWalletBitcoin(wallet),
      paymentRequest: const PaymentRequest.bitcoin(
        address: 'bc1qfirst',
        isTestnet: false,
      ),
      amount: '999000',
      bitcoinUnit: BitcoinUnit.sats,
      inputAmountCurrencyCode: BitcoinUnit.sats.code,
      fiatCurrencyCodes: const ['USD'],
      fiatCurrencyCode: 'USD',
      exchangeRate: 50000,
      recipientDrafts: const [
        (
          id: 0,
          address: 'bc1qfirst',
          amount: '',
          receivesRemainder: true,
          isValid: true,
        ),
      ],
    );
    final cubit = _MockSendCubit();
    when(() => cubit.isSpMode).thenReturn(false);
    when(cubit.readShowPaymentAnimations).thenAnswer((_) async => true);
    when(() => cubit.state).thenReturn(state);
    when(() => cubit.stream).thenAnswer((_) => const Stream.empty());
    when(() => cubit.amountChanged(amount: '999000', isMax: false))
        .thenAnswer((_) async {});

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.themeData(AppThemeType.light),
        localizationsDelegates: const [
          bullUiLocalizationsDelegate,
          ...sendTestLocalizationsDelegates,
        ],
        builder: _amountScope,
        supportedLocales: SendLocalizations.supportedLocales,
        home: BlocProvider<SendCubit>.value(
          value: cubit,
          child: const SendAmountView(),
        ),
      ),
    );
    await tester.pump();

    final input = tester.widget<BullAmountInput>(find.byType(BullAmountInput));
    expect(input.readOnly, isFalse);
    expect(input.isMax, isTrue);
    expect(find.text('MAX'), findsOneWidget);
    expect(find.text('MAX · balance minus fees'), findsOneWidget);
    expect(find.text('Add Recipient'), findsNothing);
    expect(find.text('Send remaining balance'), findsNothing);

    final max = find.widgetWithText(BullInlineTextButton, 'MAX');
    expect(
      tester.getSemantics(max),
      isSemantics(
        label: 'MAX',
        isButton: true,
        hasEnabledState: true,
        isEnabled: true,
        hasTapAction: true,
        isFocusable: true,
        hasToggledState: true,
        isToggled: true,
      ),
    );
    await tester.tap(max);
    verify(() => cubit.amountChanged(amount: '999000', isMax: false)).called(1);
  });

  testWidgets('keeps recipient controls on the multi-recipient amount page', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 1600);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    Device.screen = const Size(800, 1600);
    final wallet = _wallet();
    final state = SendState(
      step: SendStep.amount,
      sendType: SendType.bitcoin,
      wallets: [wallet],
      selectedWallet: SendWalletBitcoin(wallet),
      paymentRequest: const PaymentRequest.bitcoin(
        address: 'bc1qfirst',
        isTestnet: false,
      ),
      bitcoinUnit: BitcoinUnit.sats,
      inputAmountCurrencyCode: BitcoinUnit.sats.code,
      fiatCurrencyCodes: const ['USD'],
      fiatCurrencyCode: 'USD',
      exchangeRate: 50000,
      amountQuotes: {
        SupportedCurrency.usd: BitcoinPrice(
          currency: SupportedCurrency.usd,
          fiatAmount: 100000,
          fetchedAt: DateTime.utc(2026),
        ),
      },
      recipientAmountsSat: const [10000, 10000],
      recipientDrafts: const [
        (
          id: 0,
          address: 'bc1qfirst',
          amount: '10000',
          receivesRemainder: false,
          isValid: true,
        ),
        (
          id: 1,
          address: 'bc1qsecond',
          amount: '',
          receivesRemainder: true,
          isValid: true,
        ),
      ],
    );
    final cubit = _MockSendCubit();
    when(() => cubit.isSpMode).thenReturn(false);
    when(cubit.readShowPaymentAnimations).thenAnswer((_) async => true);
    when(() => cubit.state).thenReturn(state);
    when(() => cubit.stream).thenAnswer((_) => const Stream.empty());

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.themeData(AppThemeType.light),
        localizationsDelegates: const [
          bullUiLocalizationsDelegate,
          ...sendTestLocalizationsDelegates,
        ],
        builder: _amountScope,
        supportedLocales: SendLocalizations.supportedLocales,
        home: BlocProvider<SendCubit>.value(
          value: cubit,
          child: const SendAmountView(),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('≈ 20.00 USD'), findsOneWidget);
    final remainder = find.byType(BullDropdown<int>);
    final label = find.descendant(
      of: remainder,
      matching: find.text('REST GOES TO'),
    );
    final selection = find.descendant(
      of: remainder,
      matching: find.text('Recipient 2'),
    );
    expect(tester.getRect(remainder).contains(tester.getCenter(label)), isTrue);
    expect(
      tester.getBottomLeft(label).dy,
      lessThan(tester.getTopLeft(selection).dy),
    );
    expect(find.byType(Switch), findsNothing);
    expect(find.byType(Radio<int>), findsNothing);
    expect(find.text('Add Recipient'), findsNothing);
    expect(find.text('MAX'), findsNothing);
    // The first recipient is typed; the second holds the rest, read-only.
    final inputs = tester.widgetList<BullAmountInput>(
      find.byType(BullAmountInput),
    );
    expect(inputs.map((input) => input.readOnly), [false, true]);
    final input = inputs.first;
    expect(input.amountController.text, '10000');
    await tester.tap(find.byType(BullAmountUnitToggle).first);
    await tester.pump();
    // Both boxes follow the unit, the rest included.
    expect(find.text('0.0001'), findsNWidgets(2));
    expect(input.amountController.text, '10000');
    await tester.enterText(
      find
          .descendant(
            of: find.byType(BullAmountInput),
            matching: find.byType(TextField),
          )
          .first,
      '0.0002',
    );
    await tester.pump();
    expect(input.amountController.text, '20000');
    verify(
      () => cubit.recipientEntryChanged(
        0,
        BigInt.from(20000),
        isValid: true,
        isEdit: true,
        currencyCode: 'BTC',
        text: '0.0002',
        rate: null,
        quotedAt: null,
      ),
    ).called(1);
  });

  testWidgets('confirmation shows the selected coin count and total', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 1600);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    Device.screen = const Size(800, 1600);
    final wallet = _wallet();
    final state = SendState(
      step: SendStep.confirm,
      sendType: SendType.bitcoin,
      wallets: [wallet],
      selectedWallet: SendWalletBitcoin(wallet),
      selectedUtxos: [walletUtxoFixture(walletId: wallet.id, sats: 75000)],
      paymentRequest: const PaymentRequest.bitcoin(
        address: 'bc1qrecipient',
        isTestnet: false,
      ),
      bitcoinUnit: BitcoinUnit.sats,
      inputAmountCurrencyCode: BitcoinUnit.sats.code,
      fiatCurrencyCodes: const ['USD'],
      fiatCurrencyCode: 'USD',
      exchangeRate: 50000,
      confirmedAmountSat: 50000,
      bitcoinAbsoluteFeesSat: 1000,
      unsignedPsbt: 'unsigned',
      signedBitcoinPsbt: 'signed',
    );
    final cubit = _MockSendCubit();
    when(() => cubit.isSpMode).thenReturn(false);
    when(cubit.readShowPaymentAnimations).thenAnswer((_) async => true);
    when(() => cubit.state).thenReturn(state);
    when(() => cubit.stream).thenAnswer((_) => const Stream.empty());

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.themeData(AppThemeType.light),
        localizationsDelegates: const [
          bullUiLocalizationsDelegate,
          ...sendTestLocalizationsDelegates,
        ],
        builder: _amountScope,
        supportedLocales: SendLocalizations.supportedLocales,
        home: MultiBlocProvider(
          providers: [BlocProvider<SendCubit>.value(value: cubit)],
          child: const SendConfirmView(),
        ),
      ),
    );

    expect(find.text('Coin Control'), findsOneWidget);
    expect(find.text('1 selected'), findsOneWidget);
    expect(find.text('75,000 SATS', findRichText: true), findsOneWidget);
  });

  testWidgets(
    'uses a required recipient selection for a multi-recipient sweep',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(800, 1600);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      Device.screen = const Size(800, 1600);
      final wallet = _wallet();
      final state = SendState(
        step: SendStep.amount,
        sendType: SendType.bitcoin,
        wallets: [wallet],
        selectedWallet: SendWalletBitcoin(wallet),
        paymentRequest: const PaymentRequest.bitcoin(
          address: 'bc1qfirst',
          isTestnet: false,
        ),
        bitcoinUnit: BitcoinUnit.sats,
        inputAmountCurrencyCode: BitcoinUnit.sats.code,
        fiatCurrencyCodes: const ['USD'],
        fiatCurrencyCode: 'USD',
        exchangeRate: 50000,
        sweepOutpoints: const {(txId: 'selected', vout: 0)},
        recipientDrafts: const [
          (
            id: 0,
            address: 'bc1qfirst',
            amount: '',
            receivesRemainder: true,
            isValid: true,
          ),
          (
            id: 1,
            address: 'bc1qsecond',
            amount: '10000',
            receivesRemainder: false,
            isValid: true,
          ),
        ],
      );
      final cubit = _MockSendCubit();
      when(() => cubit.isSpMode).thenReturn(false);
      when(cubit.readShowPaymentAnimations).thenAnswer((_) async => true);
      when(() => cubit.state).thenReturn(state);
      when(() => cubit.stream).thenAnswer((_) => const Stream.empty());

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.themeData(AppThemeType.light),
          localizationsDelegates: const [
            bullUiLocalizationsDelegate,
            ...sendTestLocalizationsDelegates,
          ],
          builder: _amountScope,
          supportedLocales: SendLocalizations.supportedLocales,
          home: BlocProvider<SendCubit>.value(
            value: cubit,
            child: const SendAmountView(),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('REST GOES TO'), findsOneWidget);
      expect(find.byType(BullDropdown<int>), findsOneWidget);
      expect(find.byType(Radio<int>), findsNothing);
      expect(find.byType(Switch), findsNothing);
      await tester.tap(find.byType(BullDropdown<int>));
      await tester.pumpAndSettle();
      expect(find.text('None'), findsNothing);
      await tester.tap(find.text('Recipient 2').last);
      await tester.pumpAndSettle();
      verify(() => cubit.setRemainderRecipient(1, true)).called(1);
    },
  );

  testWidgets(
    'confirmation lists recipients and clears amounts after a failed rebuild',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(800, 1600);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      Device.screen = const Size(800, 1600);
      final wallet = _wallet();
      var state = SendState(
        step: SendStep.confirm,
        sendType: SendType.bitcoin,
        wallets: [wallet],
        selectedWallet: SendWalletBitcoin(wallet),
        paymentRequest: const PaymentRequest.bitcoin(
          address: 'bc1qfirst',
          isTestnet: false,
        ),
        bitcoinUnit: BitcoinUnit.sats,
        inputAmountCurrencyCode: BitcoinUnit.sats.code,
        fiatCurrencyCodes: const ['USD'],
        fiatCurrencyCode: 'USD',
        exchangeRate: 50000,
        recipientDrafts: const [
          (
            id: 0,
            address: 'bc1qfirst',
            amount: '10000',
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
        recipientAmountsSat: const [97000, 2000],
        confirmedAmountSat: 99000,
        bitcoinAbsoluteFeesSat: 1000,
        unsignedPsbt: 'unsigned',
        signedBitcoinPsbt: 'signed',
      );
      final states = StreamController<SendState>.broadcast();
      addTearDown(states.close);
      final cubit = _MockSendCubit();
      when(() => cubit.isSpMode).thenReturn(false);
      when(cubit.readShowPaymentAnimations).thenAnswer((_) async => true);
      when(() => cubit.state).thenAnswer((_) => state);
      when(() => cubit.stream).thenAnswer((_) => states.stream);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.themeData(AppThemeType.light),
          localizationsDelegates: const [
            bullUiLocalizationsDelegate,
            ...sendTestLocalizationsDelegates,
          ],
          builder: _amountScope,
          supportedLocales: SendLocalizations.supportedLocales,
          home: MultiBlocProvider(
            providers: [BlocProvider<SendCubit>.value(value: cubit)],
            child: const SendConfirmView(),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('bc1qfirst'), findsOneWidget);
      expect(find.text('bc1qsecond'), findsOneWidget);
      expect(find.text('97,000 SATS', findRichText: true), findsOneWidget);
      expect(find.text('2,000 SATS', findRichText: true), findsOneWidget);
      expect(find.text('−1,000 SATS', findRichText: true), findsOneWidget);

      state = state.copyWith(
        failure: const SendInsufficientFundsForFeesFailure(),
        recipientAmountsSat: const [],
        confirmedAmountSat: null,
        bitcoinAbsoluteFeesSat: null,
        unsignedPsbt: null,
        signedBitcoinPsbt: null,
      );
      states.add(state);
      await tester.pumpAndSettle();

      expect(find.text('97,000 SATS', findRichText: true), findsNothing);
      expect(find.text('97,000 sats'), findsNothing);
      expect(
        find.text('Not enough funds to cover amount and fees'),
        findsOneWidget,
      );
      final confirmButton = tester
          .widgetList<BullButton>(find.byType(BullButton))
          .singleWhere((button) => button.label == 'Confirm');
      expect(confirmButton.disabled, isTrue);
    },
  );
}

Widget _amountScope(BuildContext context, Widget? child) => BullAmountScope(
  snapshot: const BullAmountSnapshot(
    unit: BitcoinUnit.sats,
    hideAmounts: false,
    isReady: true,
  ),
  writeUnit: (_) async => true,
  child: child ?? const SizedBox.shrink(),
);
