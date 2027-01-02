import 'package:send_pages/send_pages.dart';

import 'testing/send_test_localizations.dart';

import 'package:primitives/primitives.dart'
    show BitcoinNetwork, BitcoinUnit, LiquidNetwork, Sats;

import 'testing/send_source_fixture.dart';

import 'package:send/src/payment/domain/send_source.dart';

import 'package:go_router/go_router.dart';

import 'dart:async';
import 'dart:ui' show SemanticsAction, Tristate;

// The legacy screen already has a public shell import target.
import 'package:send/src/payment/views/send_view.dart';
import 'package:send/src/payment/send_payment_ui.dart';
import 'package:sync/sync.dart' show WalletKey;

import 'package:fees/fees.dart';
import 'package:satoshifier/payment_request.dart';
import 'package:secrets/secrets.dart' show WalletSigner;
import 'package:silent/silent.dart'
    show SpPayment, SpPaymentDirection, SpPaymentStatus;
import 'package:signers/signers.dart' show SignerDevice;
import 'package:send/src/payment/domain/send_amount_conversion.dart';
import 'package:send/src/payment/domain/send_failure.dart';
import 'package:send/src/payment/presentation/bloc/send_cubit.dart';
import 'package:send/src/payment/presentation/bloc/send_state.dart';
import 'package:send/src/payment/presentation/send_wallet_view.dart';
import 'package:send/src/payment/widgets/send_note_field.dart';
import 'package:flutter/foundation.dart' show SynchronousFuture;
import 'package:bull_pricer/bull_pricer.dart'
    show BitcoinPrice, SupportedCurrency;
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/app_theme.dart' show Device;
import 'package:bull_ui/testing.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:transactions/routes.dart';
import 'package:transactions/transactions.dart'
    show WalletTransaction, WalletTransactionDirection, WalletTransactionStatus;
import 'package:swaps/order_swaps.dart';
import 'package:swaps/swaps.dart' show LnSendSwap, Swap, SwapStatus, SwapType;
import 'package:bull_payjoin/bull_payjoin.dart';
import 'package:address_view/payment_destination.dart'
    show FullScreenScannerView;

class _Cubit extends Mock implements SendCubit {}

class _ScannerObserver extends NavigatorObserver {
  MaterialPageRoute<void>? scanner;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (previousRoute != null && route is MaterialPageRoute<void>) {
      scanner = route;
    }
  }
}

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

/// The details a plain send opens on its confirmation, recorded with the
/// announcement it hands them.
GoRoute _pendingDetailsRoute(
  List<PendingBroadcast> pendings, [
  List<Uri>? uris,
]) => GoRoute(
  name: TransactionsRoute.pendingTransactionDetails.name,
  path: TransactionsRoute.pendingTransactionDetails.path,
  builder: (_, routeState) {
    // A rebuild of the same page is not another opening.
    final pending = routeState.extra as PendingBroadcast;
    if (!pendings.any((opened) => identical(opened, pending))) {
      pendings.add(pending);
      uris?.add(routeState.uri);
    }
    return const Scaffold(body: Text('Pending details'));
  },
);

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
    NavigatorObserver? observer,
    bool animations = true,
    bool silent = false,
    Locale? locale,
    List<SendFiatBalance> balances = const [],
    void Function(({String destination, int amountSat, String currencyCode}))?
    onBalancePayment,
    LocalizationsDelegate<SendLocalizations>? localizationOverride,
    // The loader loops: it never settles.
    bool settle = true,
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
            balances: balances,
            openBalancePayment: (_, payment) => onBalancePayment?.call(payment),
            orderUnderReview: (_) => const SizedBox.shrink(),
            child: BullAmountScope(
              snapshot: BullAmountSnapshot(
                unit: value.bitcoinUnit ?? BitcoinUnit.sats,
                hideAmounts: false,
                isReady: true,
              ),
              writeUnit: (_) async => true,
              child: child ?? const SizedBox.shrink(),
            ),
          ),
          routerConfig:
              router ??
              GoRouter(
                observers: [?observer],
                routes: [
                  GoRoute(
                    path: '/',
                    builder: (_, _) => BlocProvider<SendCubit>.value(
                      value: cubit,
                      child: const SendView(),
                    ),
                  ),
                  _pendingDetailsRoute([]),
                ],
              ),
          theme: ThemeData(
            extensions: testBullExtensions,
            textTheme: testBullTypography.toTextTheme(),
          ),
          localizationsDelegates: [
            ?localizationOverride,
            SendLocalizations.delegate,
            ...bullUiLocalizationsDelegates,
            ...sendTestLocalizationsDelegates,
          ],
          supportedLocales: SendLocalizations.supportedLocales,
        ),
      ),
    );
    if (settle) {
      await tester.pumpAndSettle();
    } else {
      await tester.pump();
    }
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
    'plain Bitcoin uses the dust issue and blocks Next until edited',
    (tester) async {
      SendState draft(String amount) => state().copyWith(
        amount: amount,
        confirmedAmountSat: null,
        recipientDrafts: [
          (
            id: 0,
            address: 'bc1qfixture',
            amount: amount,
            receivesRemainder: false,
            isValid: true,
          ),
        ],
      );
      final updates = StreamController<SendState>.broadcast();
      addTearDown(updates.close);
      await pump(
        tester,
        draft('100').copyWith(failure: const SendAmountBelowDustFailure()),
        updates: updates.stream,
      );
      final next = find.widgetWithText(BullButton, 'NEXT');
      final message = find.text(
        'Amount is below the minimum allowed for this transaction.',
      );
      expect(find.byType(SendPaymentPage), findsOneWidget);
      expect(message, findsOneWidget);
      expect(tester.widget<BullButton>(next).disabled, isTrue);
      updates.add(draft('546'));
      await tester.pumpAndSettle();
      expect(message, findsNothing);
      expect(tester.widget<BullButton>(next).disabled, isFalse);
    },
  );

  testWidgets('the note follows the amount and invalid drafts block Next', (
    tester,
  ) async {
    final updates = StreamController<SendState>.broadcast();
    addTearDown(updates.close);
    final initial = state();
    await pump(tester, initial, updates: updates.stream);
    final note = find.byType(SendNoteField);
    expect(note, findsOneWidget);
    expect(
      tester.getTopLeft(note).dy,
      greaterThan(tester.getBottomLeft(find.byType(BullAmountInput)).dy),
    );
    final next = find.widgetWithText(BullButton, 'NEXT');
    expect(tester.widget<BullButton>(next).disabled, isFalse);

    updates.add(initial.copyWith(noteDraft: 'Invalid: note'));
    await tester.pumpAndSettle();
    expect(find.text('Note cannot contain the character :'), findsOneWidget);
    expect(tester.widget<BullButton>(next).disabled, isTrue);
    expect(find.byType(BottomSheet), findsNothing);
  });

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
    expect(find.byType(PaymentReviewPage), findsOneWidget);
    expect(find.text('Public amount'), findsOneWidget);
    expect(find.text('−100 SATS', findRichText: true), findsOneWidget);
    expect(find.text('−10,100 SATS', findRichText: true), findsOneWidget);
    // Advanced settings live on the amount step, not on the review.
    expect(find.byType(BullAdvancedOptionsLink), findsNothing);
  });

  testWidgets('Liquid shows no Advanced settings', (tester) async {
    await pump(tester, liquidState());
    expect(find.byType(SendPaymentPage), findsOneWidget);
    expect(find.bySemanticsLabel('Advanced settings'), findsNothing);
  });

  testWidgets('the recipient decides whether Advanced settings shows', (
    tester,
  ) async {
    final empty = SendState(step: SendStep.address, wallets: [wallet]);
    final updates = StreamController<SendState>.broadcast();
    addTearDown(updates.close);
    await pump(tester, empty, updates: updates.stream);
    final tile = find.bySemanticsLabel('Advanced settings');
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
    expect(find.byType(PaymentReviewPage), findsOneWidget);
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
    expect(find.byType(SendAmountView), findsOneWidget);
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
    expect(find.byType(SendAmountView), findsOneWidget);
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

  testWidgets('Continue confirms a recognised recipient', (tester) async {
    final cubit = await pump(tester, state(step: SendStep.address));
    when(cubit.continueOnAddressConfirmed).thenAnswer((_) async {});

    expect(find.byType(SendPaymentPage), findsOneWidget);
    final button = find.byWidgetPredicate(
      (w) => w is BullButton && w.label == 'Continue',
    );
    expect(tester.widget<BullButton>(button).disabled, isFalse);
    await tester.tap(button);
    verify(cubit.continueOnAddressConfirmed).called(1);
  });

  for (final classic in [false, true]) {
    testWidgets(
      '${classic ? 'Classic' : 'Mono'} replaces a recognised recipient through Clear or Scan, not Edit',
      (tester) async {
        const address = '1BoatSLRHtKNngkdXEeobR76b53LETtpyT';
        const replacement = '1BitcoinEaterAddressDontSendf59kuE';
        final initial = state(step: SendStep.address).copyWith(
          copiedRawPaymentRequest: address,
          paymentRequest: const PaymentRequest.bitcoin(
            address: address,
            isTestnet: false,
          ),
          selectedWallet: SendWalletBitcoin(
            classic
                ? sendSourceFixture(
                    signerDevice: SignerDevice.ledgerNanoX,
                    signer: WalletSigner.remote,
                  )
                : wallet,
          ),
        );
        final updates = StreamController<SendState>.broadcast(sync: true);
        addTearDown(updates.close);
        final observer = _ScannerObserver();
        final cubit = await pump(
          tester,
          initial,
          updates: updates.stream,
          observer: observer,
        );
        final submitted = <String>[];
        void submit(String raw) {
          submitted.add(raw);
          updates.add(
            initial.copyWith(
              copiedRawPaymentRequest: raw,
              paymentRequest: raw.isEmpty
                  ? null
                  : PaymentRequest.bitcoin(address: raw, isTestnet: false),
            ),
          );
        }

        when(() => cubit.onChangedText(any())).thenAnswer(
          (call) async => submit(call.positionalArguments.single as String),
        );
        when(() => cubit.onScannedPaymentRequest(any())).thenAnswer(
          (call) async => submit(call.positionalArguments.single as String),
        );
        final next = find.byWidgetPredicate(
          (widget) => widget is BullButton && widget.label == 'Continue',
        );
        expect(
          find.byType(classic ? SendAddressView : SendPaymentPage),
          findsOneWidget,
        );
        expect(tester.widget<BullButton>(next).disabled, isFalse);
        await tester.tap(find.byType(BullValueLink));
        await tester.pumpAndSettle();
        expect(find.byType(BullValueSheet), findsOneWidget);
        expect(find.text('Edit'), findsNothing);
        expect(
          find.descendant(
            of: find.byType(SendAddressInput),
            matching: find.byType(EditableText),
          ),
          findsNothing,
        );
        await tester.tap(find.text('Clear'));
        await tester.pumpAndSettle();
        expect(submitted, ['']);
        expect(tester.widget<BullButton>(next).disabled, isTrue);
        await tester.tap(next, warnIfMissed: false);
        verifyNever(cubit.continueOnAddressConfirmed);

        // Restore the recognised fixture to check Scan as an independent route.
        updates.add(initial);
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Scan'));
        final route = observer.scanner;
        expect(route, isNotNull);
        if (route == null) return;
        final scanner = route.builder(
          tester.element(find.byType(SendAddressInput)),
        ) as FullScreenScannerView;
        scanner.onScannedPaymentRequest(replacement);
        route.navigator?.pop();
        await tester.pumpAndSettle();
        expect(submitted, ['', replacement]);
        expect(
          tester.widget<BullValueLink>(find.byType(BullValueLink)).value,
          replacement,
        );
      },
    );
  }

  testWidgets('picking one of my wallets waits for Continue', (tester) async {
    final cubit = await pump(
      tester,
      state(step: SendStep.address)
          .copyWith(paymentRequest: null, wallets: [wallet]),
    );
    when(() => cubit.sendToOwnWallet(any())).thenAnswer((_) async {
      when(
        () => cubit.state,
      ).thenReturn(state(step: SendStep.address).copyWith(wallets: [wallet]));
    });
    when(cubit.continueOnAddressConfirmed).thenAnswer((_) async {});

    await tester.tap(find.text('Send to one of my wallets'));
    await tester.pumpAndSettle();
    await tester.tap(
      find
          .descendant(
            of: find.byType(BullListGroup),
            matching: find.byType(BullListRow),
          )
          .first,
    );
    await tester.pumpAndSettle();

    verify(() => cubit.sendToOwnWallet(wallet.id)).called(1);
    // The recipient step stays, so Advanced settings can still be opened.
    verifyNever(cubit.continueOnAddressConfirmed);
  });

  testWidgets('a failed own-wallet address stays on the recipient step', (
    tester,
  ) async {
    final cubit = await pump(
      tester,
      state(step: SendStep.address)
          .copyWith(paymentRequest: null, wallets: [wallet]),
    );
    when(() => cubit.sendToOwnWallet(any())).thenAnswer((_) async {
      when(() => cubit.state).thenReturn(
        state(step: SendStep.address).copyWith(
          paymentRequest: null,
          wallets: [wallet],
          failure: const SendInvalidPaymentRequestFailure(),
        ),
      );
    });
    when(cubit.continueOnAddressConfirmed).thenAnswer((_) async {});

    await tester.tap(find.text('Send to one of my wallets'));
    await tester.pumpAndSettle();
    await tester.tap(
      find
          .descendant(
            of: find.byType(BullListGroup),
            matching: find.byType(BullListRow),
          )
          .first,
    );
    await tester.pumpAndSettle();

    verifyNever(cubit.continueOnAddressConfirmed);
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
      state(step: SendStep.address).copyWith(
        sendType: SendType.liquid,
        paymentRequest: const PaymentRequest.liquid(
          address: 'lq1fixture',
          isTestnet: false,
        ),
        recipientDrafts: [],
        recipientAmountsSat: [],
      ),
    );

    // A swap funded by a Bitcoin transaction: its fee is chosen as usual,
    // on the recipient step.
    await tester.tap(find.bySemanticsLabel('Advanced settings'));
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
      expect(find.byType(SendAddressView), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('Advanced settings'));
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

    expect(find.byType(PaymentReviewPage), findsOneWidget);
    final note = find.descendant(
      of: find.byType(PaymentReviewPage),
      matching: find.byType(SendNoteField),
    );
    expect(note, findsOneWidget);
    final label = find.descendant(of: note, matching: find.text('ADD NOTE'));
    final editor = find.descendant(
      of: note,
      matching: find.byType(EditableText),
    );
    expect(
      tester.getBottomLeft(label).dy,
      lessThan(tester.getTopLeft(editor).dy),
    );
    expect(find.byType(SendConfirmView), findsNothing);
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

    await tester.tap(find.bySemanticsLabel('Advanced settings'));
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

    expect(find.byType(PaymentReviewPage), findsOneWidget);
    expect(find.text('Total to send'), findsOneWidget);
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

    expect(find.byType(ShowPsbtButton), findsOneWidget);
    expect(find.byType(SendConfirmView), findsOneWidget);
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
    expect(find.byType(SendAmountView), findsOneWidget);
    expect(find.bySemanticsLabel('Advanced settings'), findsNothing);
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
      await tester.tap(find.bySemanticsLabel('Advanced settings'));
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
    await tester.tap(find.bySemanticsLabel('Advanced settings'));
    await tester.pumpAndSettle();
    expect(find.text('Replace-by-fee activated'), findsOneWidget);
  });

  testWidgets('a sweep can pay one of my wallets, itself included', (
    tester,
  ) async {
    Device.screen = const Size(390, 844);
    final cubit = await pump(
      tester,
      state(step: SendStep.address).copyWith(
        paymentRequest: null,
        wallets: [wallet],
        sweepOutpoints: {(txId: 'sweep', vout: 0)},
      ),
    );
    when(() => cubit.sendToOwnWallet(any())).thenAnswer((_) async {});

    expect(find.byType(SendPaymentPage), findsNothing);
    await tester.tap(find.text('Send to one of my wallets'));
    await tester.pumpAndSettle();
    await tester.tap(
      find
          .descendant(
            of: find.byType(BullListGroup),
            matching: find.byType(BullListRow),
          )
          .first,
    );
    await tester.pumpAndSettle();

    verify(() => cubit.sendToOwnWallet(wallet.id)).called(1);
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
      expect(find.byType(SendAmountView), findsOneWidget);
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
    expect(find.byType(SendAmountView), findsOneWidget);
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
    expect(find.bySemanticsLabel('Advanced settings'), findsNothing);
    verifyNever(() => cubit.onAmountConfirmed());
    await tester.tap(find.text('Bitcoin source'));
    await tester.pumpAndSettle();
    expect(find.text('Liquid source'), findsOneWidget);
    expect(find.text('Wrong network'), findsNothing);
    await tester.tap(find.text('Liquid source'));
    await tester.pumpAndSettle();
    verify(() => cubit.updateSelectedWallet(liquid)).called(1);
    verifyNever(() => cubit.onAmountConfirmed());
    await tester.tap(find.bySemanticsLabel('Next'));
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
    expect(find.byType(SendConfirmView), findsOneWidget);
    expect(find.text('lnbc1invoice'), findsOneWidget);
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

  group('a fiat balance', () {
    const cad = (
      currencyCode: 'CAD',
      amount: 500.0,
      label: r'CAD balance · $500.00',
    );
    final quotes = {
      SupportedCurrency.cad: BitcoinPrice(
        currency: SupportedCurrency.cad,
        fiatAmount: 95000,
        fetchedAt: DateTime(2026),
      ),
    };
    final row = find.byType(BullDropdown<String>);
    List<String> offered(WidgetTester tester) => [
      for (final item in tester.widget<BullDropdown<String>>(row).items)
        item.value,
    ];

    testWidgets('that covers the amount pays the recipient', (tester) async {
      final payments = <Object>[];
      await pump(
        tester,
        state().copyWith(wallets: [wallet], amountQuotes: quotes),
        balances: const [cad],
        onBalancePayment: payments.add,
      );
      expect(tester.widget<BullDropdown<String>>(row).value, wallet.id);

      await tester.tap(row);
      await tester.pumpAndSettle();
      expect(find.text('Buy and send'), findsOneWidget);
      await tester.tap(find.text(cad.label));
      await tester.pumpAndSettle();

      expect(payments, [
        (destination: 'bc1qfixture', amountSat: 10000, currencyCode: 'CAD'),
      ]);
      expect(tester.widget<BullDropdown<String>>(row).value, wallet.id);
    });

    for (final (reason, balance, value) in [
      (
        'too small',
        (currencyCode: 'CAD', amount: 9.49, label: 'CAD'),
        state().copyWith(amountQuotes: quotes),
      ),
      ('without a price', cad, state()),
      (
        'for the whole wallet',
        cad,
        state(max: true).copyWith(amountQuotes: quotes),
      ),
      (
        'for an LNURL code',
        cad,
        state(request: const PaymentRequest.lnAddress(address: 'lnurl1code'))
            .copyWith(amountQuotes: quotes),
      ),
      (
        'for an invoice with a fraction of a sat',
        cad,
        state(
          request: const PaymentRequest.bolt11(
            invoice: 'lnbc1invoice',
            amountSat: 10000,
            msats: 9999500,
            paymentHash: 'hash',
            expiresAt: 0,
            isTestnet: false,
          ),
        ).copyWith(amountQuotes: quotes),
      ),
      (
        'with no amount yet',
        cad,
        state().copyWith(amountQuotes: quotes, amount: ''),
      ),
    ]) {
      testWidgets('$reason is not offered', (tester) async {
        await pump(
          tester,
          value.copyWith(wallets: [wallet]),
          balances: [balance],
        );
        expect(offered(tester), [wallet.id]);
      });
    }

    for (final liquid in [
      null,
      sendSourceFixture(
        id: 'liquid',
        network: LiquidNetwork.mainnet,
        balanceSat: BigInt.from(100000),
      ),
    ]) {
      testWidgets('can pay a link that sets its amount, with '
          '${liquid == null ? 'no wallet' : 'a wallet'} that can', (
        tester,
      ) async {
        final payments = <Object>[];
        await pump(
          tester,
          SendState(
            step: SendStep.amount,
            sendType: SendType.bitcoin,
            amountQuotes: quotes,
            wallets: [?liquid],
            selectedWallet: liquid == null ? null : SendWalletBitcoin(liquid),
            paymentRequest: const PaymentRequest.bip21(
              network: BitcoinNetwork.mainnet,
              uri: 'bitcoin:bc1qfixture?amount=0.0001',
              address: 'bc1qfixture',
              amountSat: 10000,
            ),
          ),
          balances: const [cad],
          onBalancePayment: payments.add,
        );
        expect(find.byType(SendAmountView), findsOneWidget);
        expect(offered(tester), [?liquid?.id, 'CAD']);
        final next = tester
            .widgetList<BullButton>(find.byType(BullButton))
            .singleWhere((button) => button.label == 'Next');
        expect(next.disabled, liquid == null);

        await tester.tap(row);
        await tester.pumpAndSettle();
        await tester.tap(find.text(cad.label));
        await tester.pumpAndSettle();
        expect(payments, [
          (destination: 'bc1qfixture', amountSat: 10000, currencyCode: 'CAD'),
        ]);
      });
    }

    testWidgets('can pay an invoice no wallet can', (tester) async {
      await pump(
        tester,
        SendState(
          step: SendStep.amount,
          amountQuotes: quotes,
          paymentRequest: const PaymentRequest.bolt11(
            invoice: 'lnbc1invoice',
            amountSat: 50000,
            paymentHash: 'hash',
            expiresAt: 0,
            isTestnet: false,
          ),
        ),
        balances: const [cad],
      );
      expect(offered(tester), ['CAD']);
      expect(tester.widget<BullDropdown<String>>(row).onChanged, isNotNull);
      expect(
        tester.widget<SendPaymentPage>(find.byType(SendPaymentPage)).onContinue,
        isNull,
      );
    });
  });

  testWidgets('identical fee labels keep distinct preset actions', (
    tester,
  ) async {
    final cubit = await pump(
      tester,
      state(step: SendStep.address),
      localizationOverride: const _DuplicateFeeLabelsDelegate(),
    );
    when(() => cubit.feeOptionSelected(any())).thenAnswer((_) async {});
    await tester.tap(find.bySemanticsLabel('Advanced settings'));
    await tester.pumpAndSettle();

    final duplicate = find.descendant(
      of: find.byType(BullSegmented),
      matching: find.text('SAME PRESET LABEL'),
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

    await tester.tap(find.bySemanticsLabel('Advanced settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Multiple recipients'));
    await tester.pumpAndSettle();

    expect(find.byType(SendPaymentPage), findsNothing);
    expect(find.byType(SendAddressView), findsOneWidget);
  });

  testWidgets('an open recipient list can always be switched off', (
    tester,
  ) async {
    final start = state(step: SendStep.address);
    final updates = StreamController<SendState>.broadcast();
    addTearDown(updates.close);
    await pump(tester, start, updates: updates.stream);
    await tester.tap(find.bySemanticsLabel('Advanced settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Multiple recipients'));
    await tester.pumpAndSettle();
    expect(find.byType(SendAddressView), findsOneWidget);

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

    await tester.tap(find.bySemanticsLabel('Advanced settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Multiple recipients'));
    await tester.pumpAndSettle();
    // The list is closed: the single-recipient page is back.
    expect(find.byType(SendAddressView), findsNothing);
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
          GoRoute(path: '/send', builder: (_, _) => const SendView()),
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
      await tester.tap(find.bySemanticsLabel('Advanced settings'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Send UTXOs instead'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('OPEN COINS'));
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
          GoRoute(path: '/send', builder: (_, _) => const SendView()),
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
      await tester.tap(find.bySemanticsLabel('Advanced settings'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Send UTXOs instead'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('OPEN COINS'));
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
        GoRoute(path: '/send', builder: (_, _) => const SendView()),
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
    await tester.tap(find.bySemanticsLabel('Advanced settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Send UTXOs instead'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OPEN COINS'));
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
      await tester.tap(find.bySemanticsLabel('Advanced settings'));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Send UTXOs instead'), findsOneWidget);
      expect(
        find.textContaining(
          RegExp(r'\b(?:sats|sat/vB)\b', caseSensitive: false),
          findRichText: true,
        ),
        findsNothing,
      );

      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Send UTXOs instead'), findsNothing);
    }
  });

  testWidgets(
    'Advanced fee summary has single-spaced separators and no layout gaps',
    (tester) async {
      await pump(tester, state(step: SendStep.address));
      await tester.tap(find.bySemanticsLabel('Advanced settings'));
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
          .map((text) => text.data ?? text.textSpan?.toPlainText() ?? '')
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
          GoRoute(path: '/send', builder: (_, _) => const SendView()),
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
      final cubit = await pump(
        tester,
        state(step: SendStep.address),
        router: router,
      );
      router.push('/send');
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel('Advanced settings'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Send UTXOs instead'));
      await tester.pumpAndSettle();
      expect(find.text('Leave this payment?'), findsOneWidget);
      await tester.tap(find.text('CANCEL'));
      await tester.pumpAndSettle();
      expect(cubit.state.amount, '10000');
      expect(source, isNull);
      expect(find.bySemanticsLabel('Advanced settings'), findsWidgets);
      await tester.tap(find.text('Send UTXOs instead'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('OPEN COINS'));
      await tester.pumpAndSettle();
      expect(source, WalletKey(id: wallet.id, network: wallet.network));
      expect(find.byType(SendView), findsNothing);
      router.pop();
      await tester.pumpAndSettle();
      expect(find.text('Origin'), findsOneWidget);
      expect(find.byType(SendView), findsNothing);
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
      expect(find.text('−300 SATS', findRichText: true), findsOneWidget);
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
      settle: false,
    );
    final button = tester.widget<BullButton>(find.byType(BullButton));
    expect(button.disabled, isTrue);
    expect(button.loading, isFalse);
    expect(find.byType(BullShimmerLine), findsOneWidget);
    expect(button.label, 'Sending');
  });

  testWidgets('mono review stays on screen while the send broadcasts', (
    tester,
  ) async {
    final router = GoRouter(
      initialLocation: '/send',
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => const Scaffold(body: Text('Home')),
        ),
        GoRoute(path: '/send', builder: (_, _) => const SendView()),
      ],
    );
    addTearDown(router.dispose);
    final cubit = await pump(
      tester,
      state(step: SendStep.sending).copyWith(broadcastingTransaction: true),
      router: router,
      settle: false,
    );

    // No sending page with the loader: the review holds the payment until
    // the transaction details take over with the payment animation.
    expect(find.byType(SendSendingView), findsNothing);
    expect(find.byType(BullFadingLinearProgress), findsNothing);
    expect(find.byType(PaymentReviewPage), findsOneWidget);
    expect(tester.widget<BullButton>(find.byType(BullButton)).disabled, isTrue);

    // Nothing is left to edit: back leaves to Home, as closing the sending
    // page did, and never edits the payment being broadcast.
    await tester.tap(find.byTooltip('Back').first);
    await tester.pumpAndSettle();
    expect(find.text('Home'), findsOneWidget);
    verifyNever(cubit.backClicked);
  });

  testWidgets('Silent Payments keep the sending page and its loader', (
    tester,
  ) async {
    await pump(
      tester,
      state(step: SendStep.sending).copyWith(broadcastingTransaction: true),
      silent: true,
      settle: false,
    );

    expect(find.byType(SendSendingView), findsOneWidget);
    expect(find.byType(BullFadingLinearProgress), findsOneWidget);
  });

  testWidgets('the sent page waits for our own refund', (tester) async {
    await pump(
      tester,
      state(step: SendStep.success).copyWith(
        lightningSwap: Swap.lnSend(
          id: 'boltz-1',
          keyIndex: 0,
          type: SwapType.bitcoinToLightning,
          status: SwapStatus.refunded,
          network: BitcoinNetwork.mainnet,
          creationTime: DateTime.utc(2026),
          sendWalletId: 'mono',
          invoice: 'fixture-invoice',
          paymentAddress: 'bc1qfixture',
          paymentAmount: 10000,
          sendTxid: 'lockup',
        ) as LnSendSwap,
      ),
      silent: true,
      settle: false,
    );

    expect(find.text('Swap Refund In Progress'), findsOneWidget);
    expect(find.text('Swap Refund Completed'), findsNothing);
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
      final pendings = <PendingBroadcast>[];
      final pendingUris = <Uri>[];
      final router = GoRouter(
        routes: [
          GoRoute(path: '/', builder: (_, _) => const SendView()),
          _pendingDetailsRoute(pendings, pendingUris),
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
      // The details opened on the tap, on their details view, and received
      // the transaction: one page, never a second one.
      expect(find.text('Pending details'), findsOneWidget);
      expect(pendings, hasLength(1));
      expect(pendingUris.single.queryParameters['view'], 'details');
      expect(pendings.single.txId.value, 'broadcast-tx');
      expect(detailsViews, isEmpty);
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

    LnSendSwap boltzSwap() => Swap.lnSend(
      id: 'boltz-1',
      keyIndex: 0,
      type: SwapType.bitcoinToLightning,
      status: SwapStatus.pending,
      network: BitcoinNetwork.mainnet,
      creationTime: DateTime.utc(2026),
      sendWalletId: 'mono',
      invoice: 'fixture-invoice',
      paymentAddress: 'bc1qfixture',
      paymentAmount: 10000,
    ) as LnSendSwap;

    GoRouter routerFor(
      List<String> opened, [
      List<PendingBroadcast>? pendings,
    ]) => GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, _) => const SendView()),
        _pendingDetailsRoute(pendings ?? []),
        GoRoute(
          name: TransactionsRoute.orderSwapTransactionDetails.name,
          path: TransactionsRoute.orderSwapTransactionDetails.path,
          builder: (_, routeState) {
            opened.add(routeState.uri.toString());
            return const Scaffold(body: Text('Details'));
          },
        ),
        GoRoute(
          name: TransactionsRoute.swapTransactionDetails.name,
          path: TransactionsRoute.swapTransactionDetails.path,
          builder: (_, routeState) {
            opened.add(routeState.uri.toString());
            return const Scaffold(body: Text('Swap status'));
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
            return const Scaffold(body: Text('Native status'));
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

    for (final provider in ['order', 'Boltz']) {
      for (final linkSucceeded in [true, false]) {
        testWidgets(
          '$provider first scene waits for link (success=$linkSucceeded)',
          (tester) async {
            final updates = StreamController<SendState>.broadcast();
            addTearDown(updates.close);
            final opened = <String>[];
            final pendings = <PendingBroadcast>[];
            final router = routerFor(opened, pendings);
            addTearDown(router.dispose);
            final swap = boltzSwap();
            final isOrder = provider == 'order';
            final base = state(step: SendStep.confirm).copyWith(
              sendType: SendType.lightning,
              lightningOrder: isOrder ? order() : null,
              lightningSwap: isOrder ? null : swap,
              txId: 'old-receipt',
            );
            final cubit = await pump(
              tester,
              base,
              updates: updates.stream,
              router: router,
            );
            final confirmation = Completer<void>();
            when(cubit.onConfirmTransactionClicked)
                .thenAnswer((_) => confirmation.future);
            tester.widget<BullButton>(find.byType(BullButton)).onPressed();
            await tester.pump();

            final sending = base.copyWith(
              step: SendStep.sending,
              broadcastingTransaction: true,
            );
            updates.add(sending);
            await tester.pump();
            expect(opened, isEmpty); // The previous attempt is not evidence.
            final receipt = sending.copyWith(txId: 'current-receipt');
            updates.add(receipt);
            await tester.pump();
            await tester.pump();
            expect(cubit.state.txId, 'current-receipt');
            expect(pendings, isEmpty);
            expect(opened, isEmpty);
            expect(find.text('Native status'), findsNothing);
            expect(find.byType(BullPaymentTransition), findsNothing);

            if (linkSucceeded) {
              updates.add(
                isOrder
                    ? receipt.copyWith(
                        lightningOrder: order(payin: 'current-receipt'),
                      )
                    : receipt.copyWith(
                        lightningSwap: swap.copyWith(
                          sendTxid: 'current-receipt',
                        ),
                      ),
              );
              await tester.pump();
              await tester.pump();
              expect(confirmation.isCompleted, isFalse);
              expect(opened, hasLength(1));
              expect(find.text('Native status'), findsNothing);
            } else {
              // Exchange surfaces the write failure; Boltz reports success
              // without a linked swap. Both retain the broadcast receipt.
              updates.add(
                receipt.copyWith(
                  step: SendStep.success,
                  broadcastingTransaction: false,
                  failure: isOrder
                      ? const SendTransactionConfirmationFailure()
                      : null,
                ),
              );
              await tester.pump();
              expect(opened, isEmpty);
              expect(find.byType(SendSucessView), findsNothing);
              expect(find.byType(PaymentReviewPage), findsOneWidget);
              final semantics = tester.ensureSemantics();
              try {
                await tester.pump();
                final loc = SendLocalizations.of(
                  tester.element(find.byType(PaymentReviewPage)),
                );
                final sendingButton = find.widgetWithText(
                  BullButton,
                  loc.sendSending.toUpperCase(),
                );
                expect(sendingButton, findsOneWidget);
                expect(
                  tester.widget<BullButton>(sendingButton).disabled,
                  isTrue,
                );
                final sendingNode = find.semantics
                    .byPredicate(
                      (node) =>
                          node.label == loc.sendSending &&
                          node.flagsCollection.isButton,
                    )
                    .evaluate()
                    .single;
                expect(sendingNode.flagsCollection.isEnabled, Tristate.isFalse);
                expect(
                  sendingNode.getSemanticsData().hasAction(SemanticsAction.tap),
                  isFalse,
                );
                await tester.tap(sendingButton, warnIfMissed: false);
                expect(find.text(loc.transactionNoteHint), findsNothing);
                await tester.pump();
                verify(cubit.onConfirmTransactionClicked).called(1);
                verifyNever(cubit.fetchDistinctLabels);
              } finally {
                semantics.dispose();
              }
            }
            confirmation.complete();
            await tester.pumpAndSettle();
            expect(opened, hasLength(1));
            final uri = Uri.parse(opened.single);
            expect(
              uri.path,
              linkSucceeded
                  ? (isOrder
                        ? '/transaction/order-swap/order-1'
                        : '/transaction/swap/boltz-1')
                  : '/transaction/current-receipt',
            );
            expect(uri.queryParameters['view'], isNull);
            expect(
              find.text('Native status'),
              linkSucceeded ? findsNothing : findsOneWidget,
            );
          },
        );
      }
    }

    for (final classic in [false, true]) {
      final review = classic ? 'classic' : 'mono';
      testWidgets(
        '$review held swap review ignores Back and cannot hand off after exit',
        (tester) async {
          final updates = StreamController<SendState>.broadcast();
          addTearDown(updates.close);
          final opened = <String>[];
          final router = routerFor(opened);
          addTearDown(router.dispose);
          final swap = boltzSwap();
          final initial = state(step: SendStep.confirm);
          final base = initial.copyWith(
            paymentRequest: classic
                ? PaymentRequest.bolt11(
                    invoice: swap.invoice,
                    amountSat: 10000,
                    paymentHash: 'fixture-hash',
                    expiresAt: 0,
                    isTestnet: false,
                  )
                : initial.paymentRequest,
            sendType: SendType.lightning,
            lightningSwap: swap,
            signedBitcoinPsbt: 'signed-psbt',
          );
          final cubit = await pump(
            tester,
            base,
            updates: updates.stream,
            router: router,
          );
          final confirmation = Completer<void>();
          when(cubit.onConfirmTransactionClicked)
              .thenAnswer((_) => confirmation.future);
          final reviewFinder = find.byType(
            classic ? SendConfirmView : PaymentReviewPage,
          );
          expect(reviewFinder, findsOneWidget);
          tester
              .widget<BullButton>(
                find.descendant(
                  of: reviewFinder,
                  matching: find.widgetWithText(BullButton, 'CONFIRM'),
                ),
              )
              .onPressed();
          await tester.pump();
          verify(cubit.onConfirmTransactionClicked).called(1);

          final sending = base.copyWith(
            step: SendStep.sending,
            broadcastingTransaction: true,
          );
          updates.add(sending);
          await tester.pump();
          // Broadcast succeeded, but Boltz never linked the swap to its txid.
          updates.add(
            sending.copyWith(
              step: SendStep.success,
              broadcastingTransaction: false,
              txId: 'current-receipt',
            ),
          );
          await tester.pump();
          expect(reviewFinder, findsOneWidget);
          expect(find.widgetWithText(BullButton, 'SENDING'), findsOneWidget);
          expect(confirmation.isCompleted, isFalse);
          expect(opened, isEmpty);

          await tester.tap(
            find.descendant(of: reviewFinder, matching: find.byTooltip('Back')),
          );
          await tester.pump();
          // The real Cubit's edit path invalidates the signature, cancels
          // Boltz monitoring and drops the swap. Back must not enter it.
          verifyNever(cubit.backClicked);
          expect(reviewFinder, findsOneWidget);
          expect(opened, isEmpty);

          router.go('/other');
          await tester.pumpAndSettle();
          expect(find.byType(SendView), findsNothing);
          confirmation.complete();
          await tester.pumpAndSettle();
          expect(find.text('Other'), findsOneWidget);
          expect(opened, isEmpty);
        },
      );
    }

    testWidgets(
      'held swap review leaves when confirmation returns without a target',
      (tester) async {
        final updates = StreamController<SendState>.broadcast();
        addTearDown(updates.close);
        final opened = <String>[];
        final router = routerFor(opened);
        addTearDown(router.dispose);
        final base = state(step: SendStep.confirm)
            .copyWith(sendType: SendType.lightning);
        final cubit = await pump(
          tester,
          base,
          updates: updates.stream,
          router: router,
        );
        final confirmation = Completer<void>();
        when(cubit.onConfirmTransactionClicked)
            .thenAnswer((_) => confirmation.future);
        await tester.tap(find.byType(BullButton));
        const receipt = 'receipt-without-link';
        final success = base.copyWith(step: SendStep.success, txId: receipt);
        updates.add(success);
        await tester.pump();
        expect(find.byType(SendSucessView), findsNothing);
        confirmation.complete();
        await tester.pump();
        expect(opened, isEmpty);
        expect(find.byType(SendSucessView), findsOneWidget);

        updates.add(
          success.copyWith(
            lightningSwap: boltzSwap().copyWith(sendTxid: receipt),
          ),
        );
        await tester.pump();
        await tester.pump();
        expect(opened, isEmpty);
        expect(find.byType(SendSucessView), findsOneWidget);
      },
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
      expect(find.byType(SendView), findsOneWidget);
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
        await tester.pump();
        expect(opened, isEmpty);
        pending.complete();
        await tester.pumpAndSettle();
        expect(opened, hasLength(1));
        expect(opened.single, contains('/transaction/payin-tx'));
        expect(opened.single, contains('walletId=mono'));
      },
    );

    testWidgets('leaving the route while confirming never navigates later', (
      tester,
    ) async {
      final updates = StreamController<SendState>.broadcast();
      addTearDown(updates.close);
      final opened = <String>[];
      final pendings = <PendingBroadcast>[];
      final router = routerFor(opened, pendings);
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
      // The details opened on the tap; the broadcast only names their
      // transaction and never navigates over the page the user went to.
      expect(find.text('Other'), findsOneWidget);
      expect(pendings, hasLength(1));
      expect(pendings.single.txId.value, 'broadcast-tx');
      expect(opened, isEmpty);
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

    testWidgets('a Payjoin keeps the review while it sends', (tester) async {
      await pump(
        tester,
        state(step: SendStep.sending).copyWith(
          sendType: SendType.bitcoin,
          payjoinSender: sender(PayjoinStatus.requested),
        ),
        settle: false,
      );

      // Its progress, retry and countdown live on the transaction details.
      expect(find.byType(SendSendingView), findsNothing);
      expect(find.byType(BullFadingLinearProgress), findsNothing);
      expect(
        tester.widget<BullButton>(find.byType(BullButton)).disabled,
        isTrue,
      );
    });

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
        final pendings = <PendingBroadcast>[];
        final router = routerFor(opened, pendings);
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
        expect(pendings, isEmpty);

        // The retry is a plain send: it still hands off to its details.
        pending = Completer<void>();
        when(cubit.onConfirmTransactionClicked)
            .thenAnswer((_) => pending.future);
        tester.widget<BullButton>(find.byType(BullButton)).onPressed();
        await tester.pump();
        updates.add(base.copyWith(txId: 'broadcast-tx'));
        await tester.pumpAndSettle();
        expect(pendings, hasLength(1));
        expect(pendings.single.txId.value, 'broadcast-tx');
        expect(opened, isEmpty);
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
    final pendings = <PendingBroadcast>[];
    final pendingUris = <Uri>[];
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, _) => const SendView()),
        _pendingDetailsRoute(pendings, pendingUris),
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
    // An empty receipt names nothing yet.
    expect(pendings.single.txId.value, isNull);
    updates.add(
      state(step: SendStep.confirm)
          .copyWith(sendType: SendType.bitcoin, txId: 'broadcast-tx'),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(pendings, hasLength(1));
    expect(pendingUris.single.queryParameters['view'], isNull);
    expect(pendings.single.txId.value, 'broadcast-tx');
    expect(opened, isEmpty);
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
      final pendings = <PendingBroadcast>[];
      final pendingUris = <Uri>[];
      final router = GoRouter(
        routes: [
          GoRoute(path: '/', builder: (_, _) => const SendView()),
          _pendingDetailsRoute(pendings, pendingUris),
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
      // The wallet and its network travel in memory, never in the URL.
      expect(pendings, hasLength(1));
      expect(pendings.single.walletId, 'liquid');
      expect(pendings.single.isLiquid, isTrue);
      expect(pendings.single.txId.value, 'liquid-tx');
      expect(
        pendingUris.single.queryParameters.containsKey('isLiquid'),
        isFalse,
      );
      expect(
        pendingUris.single.queryParameters['view'],
        animations ? isNull : 'details',
      );
      expect(extras, isEmpty);
      expect(uris, isEmpty);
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
    final pendings = <PendingBroadcast>[];
    final router = GoRouter(
      initialLocation: '/send',
      routes: [
        // A route to pop back to, so Back actually leaves the Send page.
        GoRoute(
          path: '/',
          builder: (_, _) => const Scaffold(body: Text('Home')),
          routes: [GoRoute(path: 'send', builder: (_, _) => const SendView())],
        ),
        _pendingDetailsRoute(pendings),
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
    // The details opened on the tap; the broadcast opens nothing more.
    expect(pendings, hasLength(1));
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
        GoRoute(path: '/', builder: (_, _) => const SendView()),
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
    expect(find.byType(SendSucessView), findsNothing);
  });

  group('the details open as soon as a plain send is confirmed', () {
    late List<PendingBroadcast> pendings;
    late List<String> pendingUris;
    late List<String> opened;

    GoRouter router() => GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, _) => const SendView()),
        GoRoute(
          name: TransactionsRoute.pendingTransactionDetails.name,
          path: TransactionsRoute.pendingTransactionDetails.path,
          builder: (_, routeState) {
            pendings.add(routeState.extra as PendingBroadcast);
            pendingUris.add(routeState.uri.toString());
            return const Scaffold(body: Text('Pending details'));
          },
        ),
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

    Future<(StreamController<SendState>, SendState, Completer<void>)> confirm(
      WidgetTester tester, {
      bool animations = true,
      SendState? failingOnTap,
    }) async {
      pendings = [];
      pendingUris = [];
      opened = [];
      final updates = StreamController<SendState>.broadcast();
      addTearDown(updates.close);
      final routes = router();
      addTearDown(routes.dispose);
      final base = state(step: SendStep.confirm)
          .copyWith(sendType: SendType.bitcoin);
      final cubit = await pump(
        tester,
        base,
        updates: updates.stream,
        router: routes,
        animations: animations,
      );
      final pending = Completer<void>();
      addTearDown(() {
        if (!pending.isCompleted) pending.complete();
      });
      when(cubit.onConfirmTransactionClicked).thenAnswer((_) => pending.future);
      tester.widget<BullButton>(find.byType(BullButton)).onPressed();
      // A failure can land in the same frame as the tap.
      if (failingOnTap != null) updates.add(failingOnTap);
      await tester.pump();
      return (updates, base, pending);
    }

    testWidgets('they open on the tap and receive the broadcast transaction', (
      tester,
    ) async {
      final (updates, base, _) = await confirm(tester);

      // Before any building, signing or broadcasting state arrives.
      await tester.pumpAndSettle();
      expect(pendings, hasLength(1));
      expect(find.text('Pending details'), findsOneWidget);
      // The details show what the review proved until the wallet loads it.
      final announced = pendings.single;
      expect(announced.walletId, base.selectedWallet?.id);
      expect(announced.isLiquid, isFalse);
      expect(announced.amountSat, base.reviewedAmountSat);
      expect(announced.feeSat, base.absoluteFees);
      expect(announced.recipient, base.reviewedRecipient);

      expect(pendings.single.stage.value, PendingBroadcastStage.signing);
      updates.add(
        base.copyWith(step: SendStep.sending, broadcastingTransaction: true),
      );
      await tester.pumpAndSettle();
      expect(pendings, hasLength(1));
      expect(pendingUris.single, isNot(contains('view=details')));
      expect(pendings.single.txId.value, isNull);
      // The request went out: the details may now be left.
      expect(pendings.single.stage.value, PendingBroadcastStage.sending);
      expect(find.text('Pending details'), findsOneWidget);

      updates.add(base.copyWith(step: SendStep.sending, txId: 'broadcast-tx'));
      await tester.pumpAndSettle();
      // The open details continue with the transaction: never a second page.
      expect(pendings.single.txId.value, 'broadcast-tx');
      expect(pendings, hasLength(1));
      expect(opened, isEmpty);
      expect(find.text('Pending details'), findsOneWidget);
    });

    testWidgets('a failed broadcast closes them, back to the review', (
      tester,
    ) async {
      final (updates, base, _) = await confirm(tester);
      updates.add(
        base.copyWith(step: SendStep.sending, broadcastingTransaction: true),
      );
      await tester.pumpAndSettle();
      expect(find.text('Pending details'), findsOneWidget);

      updates.add(
        base.copyWith(
          failure: const SendTransactionConfirmationFailure(
            isBroadcastFailure: true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // The details close themselves on this, back to the review.
      expect(pendings.single.stage.value, PendingBroadcastStage.failed);
      expect(pendings.single.txId.value, isNull);
      expect(opened, isEmpty);
    });

    testWidgets('a failure before the broadcast closes them too', (
      tester,
    ) async {
      final (updates, base, _) = await confirm(tester);
      await tester.pumpAndSettle();
      expect(find.text('Pending details'), findsOneWidget);

      updates.add(
        base.copyWith(
          failure: const SendTransactionConfirmationFailure(
            logMessage: 'signing failed',
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(pendings.single.stage.value, PendingBroadcastStage.failed);
      expect(opened, isEmpty);
    });

    testWidgets('a failure in the same frame as the tap fails them', (
      tester,
    ) async {
      final failed = state(step: SendStep.confirm).copyWith(
        sendType: SendType.bitcoin,
        failure: const SendTransactionConfirmationFailure(
          logMessage: 'build failed',
        ),
      );
      await confirm(tester, failingOnTap: failed);
      await tester.pumpAndSettle();

      expect(pendings, hasLength(1));
      expect(pendings.single.stage.value, PendingBroadcastStage.failed);
    });

    testWidgets('a failure while the send is still sending fails them', (
      tester,
    ) async {
      final (updates, base, _) = await confirm(tester);
      await tester.pumpAndSettle();

      updates.add(
        base.copyWith(
          step: SendStep.sending,
          failure: const SendTransactionConfirmationFailure(
            logMessage: 'payin not persisted',
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(pendings.single.stage.value, PendingBroadcastStage.failed);
    });

    testWidgets('finishing before anything went out fails them', (
      tester,
    ) async {
      final (_, _, pending) = await confirm(tester);
      await tester.pumpAndSettle();

      // A stale or abandoned build: no receipt, no failure, no request.
      pending.complete();
      await tester.pumpAndSettle();

      expect(pendings.single.stage.value, PendingBroadcastStage.failed);
    });

    testWidgets('finishing after the request went out keeps them waiting', (
      tester,
    ) async {
      final (updates, base, pending) = await confirm(tester);
      await tester.pumpAndSettle();
      updates.add(
        base.copyWith(step: SendStep.sending, broadcastingTransaction: true),
      );
      await tester.pumpAndSettle();

      // The request reaches the network: the wallet will show the payment.
      pending.complete();
      await tester.pumpAndSettle();

      expect(pendings.single.stage.value, PendingBroadcastStage.sending);
    });

    testWidgets('without animations they open on the details view', (
      tester,
    ) async {
      final (updates, base, _) = await confirm(tester, animations: false);

      updates.add(
        base.copyWith(step: SendStep.sending, broadcastingTransaction: true),
      );
      await tester.pumpAndSettle();

      expect(pendingUris.single, contains('view=details'));
    });
  });

  testWidgets('Bitcoin broadcast and confirmation navigate only once', (
    tester,
  ) async {
    final updates = StreamController<SendState>.broadcast();
    addTearDown(updates.close);
    final opened = <String>[];
    final pendings = <PendingBroadcast>[];
    final pendingUris = <Uri>[];
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, _) => const SendView()),
        _pendingDetailsRoute(pendings, pendingUris),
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
    expect(pendings, hasLength(1));
    expect(pendingUris.single.queryParameters['view'], isNull);
    expect(pendings.single.txId.value, 'broadcast-tx');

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
    // The confirmation opens nothing more: the details already show it.
    expect(pendings, hasLength(1));
    expect(opened, isEmpty);
    pending.complete();
    await tester.pumpAndSettle();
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
    expect(find.text('−80,000'), findsOneWidget);
    expect(find.text('−80,200 SATS', findRichText: true), findsOneWidget);
  });
  testWidgets('mono Total uses the real current preset preview size', (
    tester,
  ) async {
    await pump(tester, state(step: SendStep.address));
    await tester.tap(find.bySemanticsLabel('Advanced settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('CUSTOM'));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('Total (sats)'));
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
    final cubit = await pump(tester, state(step: SendStep.address));
    await tester.tap(find.bySemanticsLabel('Advanced settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('CUSTOM'));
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
    final cubit = await pump(tester, state(step: SendStep.address, max: true));
    await tester.tap(find.bySemanticsLabel('Advanced settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('CUSTOM'));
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
        await pump(tester, value, settle: false);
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
    final initial = state(step: SendStep.address)
        .copyWith(feePreviewCache: BitcoinFeePreviewCache.empty);
    await pump(tester, initial, updates: updates.stream);
    await tester.tap(find.bySemanticsLabel('Advanced settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('CUSTOM'));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('Total (sats)'));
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
