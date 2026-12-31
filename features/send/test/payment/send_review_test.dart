import 'package:send_pages/send_pages.dart'
    show PaymentReviewPage, SendLocalizations;
import 'package:bull_payjoin/bull_payjoin.dart';
import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart';
import 'package:satoshifier/payment_request.dart';
import 'package:send/src/payment/domain/send_review_amounts.dart';
import 'package:send/src/payment/presentation/bloc/send_state.dart';
import 'package:send/src/payment/presentation/send_review.dart';
import 'package:send/src/payment/presentation/send_wallet_view.dart';
import 'package:spend/testing.dart';
import 'package:swaps/order_swaps.dart';
import 'package:swaps/swaps.dart';
import 'package:transactions/transactions.dart';

import 'testing/send_source_fixture.dart';

SendState _payment() => SendState(
  selectedWallet: SendWalletBitcoin(sendSourceFixture(id: 'source')),
  confirmedAmountSat: 100000,
  bitcoinAbsoluteFeesSat: 1240,
);

PayjoinSenderSession _sender() => PayjoinSenderSession(
  status: PayjoinStatus.completed,
  uri: 'bitcoin:fixture?pj=https://example.invalid',
  network: BitcoinNetwork.mainnet,
  walletId: 'source',
  createdAt: DateTime.utc(2026, 1, 1),
  expiresAt: DateTime.utc(2026, 1, 2),
  amount: Sats.fromInt(100000),
  originalTransactionId: 'original',
  transactionId: 'proposal',
);

void main() {
  Future<void> pumpFacts(
    WidgetTester tester,
    SendState state, {
    bool hidden = false,
  }) => tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.themeData(AppThemeType.light),
      localizationsDelegates: [
        SendLocalizations.delegate,
        bullUiLocalizationsDelegate,
        ...SendLocalizations.localizationsDelegates,
      ],
      home: Scaffold(
        body: BullAmountScope(
          snapshot: BullAmountSnapshot(
            unit: BitcoinUnit.sats,
            hideAmounts: hidden,
            isReady: true,
          ),
          writeUnit: (_) async => false,
          child: Builder(
            builder: (context) => PaymentReviewPage(
              data: SendReview(context, state).data(),
              unit: BitcoinUnit.sats,
              loading: false,
              working: false,
              warnings: SendReview(context, state).warnings(),
              onBack: () {},
              footer: const SizedBox.shrink(),
            ),
          ),
        ),
      ),
    ),
  );

  testWidgets(
    'Payjoin facts disclose the prepared outputs and hide estimate markers in privacy mode',
    (tester) async {
      final state = _payment().copyWith(
        payjoinGloballyEnabled: true,
        bitcoinPreparation: SpendFixtures.preparedBitcoin(
          unsignedPsbt: 'fixture',
          fee: Sats.fromInt(1240),
          totalOutputsSat: 130000,
        ),
        paymentRequest: const PaymentRequest.bip21(
          network: BitcoinNetwork.mainnet,
          uri: 'bitcoin:fixture?pj=https://example.invalid',
          address: 'fixture',
          pj: 'https://example.invalid',
        ),
      );
      await pumpFacts(tester, state);
      expect(find.text('Total outputs'), findsOneWidget);
      expect(find.text('130,000 SATS', findRichText: true), findsOneWidget);
      expect(find.text('≈ −101,240 SATS', findRichText: true), findsOneWidget);
      await pumpFacts(tester, state, hidden: true);
      expect(
        find.textContaining(RegExp('≈|−'), findRichText: true),
        findsNothing,
      );
      await pumpFacts(tester, state.copyWith(payjoinOptedOut: true));
      expect(find.text('Total outputs'), findsNothing);
      expect(find.text('−101,240 SATS', findRichText: true), findsOneWidget);
    },
  );

  final now = DateTime.utc(2026);
  final chain = Swap.chain(
    id: 'chain-reference-with-all-characters',
    keyIndex: 0,
    type: SwapType.bitcoinToLiquid,
    status: SwapStatus.pending,
    network: BitcoinNetwork.mainnet,
    creationTime: now,
    sendWalletId: 'source',
    paymentAddress: 'fixture',
    paymentAmount: 100000,
  ) as ChainSwap;
  final lightning = Swap.lnSend(
    id: 'lightning-reference-with-all-characters',
    keyIndex: 0,
    type: SwapType.bitcoinToLightning,
    status: SwapStatus.pending,
    network: BitcoinNetwork.mainnet,
    creationTime: now,
    sendWalletId: 'source',
    invoice: 'test-invoice',
    paymentAddress: 'fixture',
    paymentAmount: 100000,
  ) as LnSendSwap;
  const orderNumber = 1234567890123456;
  final order = OrderSwapRecord(
    localId: 'local-reference',
    purpose: OrderSwapPurpose.sendLightning,
    network: BitcoinNetwork.mainnet,
    inNetwork: OrderSwapNetwork.bitcoin,
    outNetwork: OrderSwapNetwork.lightning,
    isInAmountFixed: true,
    requestedAmountSat: BigInt.from(100000),
    destination: 'test-invoice',
    fallback: 'fixture',
    createdAt: now,
    localStatus: OrderSwapLocalStatus.creating,
    order: OrderSwap(
      orderId: 'order',
      orderNumber: orderNumber,
      inNetwork: OrderSwapNetwork.bitcoin,
      outNetwork: OrderSwapNetwork.lightning,
      payinAmountSat: BigInt.from(100000),
      payoutAmountSat: BigInt.from(99900),
      payinCurrency: 'BTC',
      payoutCurrency: 'BTC',
      payinMethod: 'bitcoin',
      payoutMethod: 'lightning',
      orderType: 'swap',
      orderStatus: 'pending',
      payinStatus: 'pending',
      payoutStatus: 'pending',
      messageCode: '',
      createdAt: now,
      confirmationDeadline: now.add(const Duration(minutes: 10)),
    ),
  );
  for (final (state, label, reference) in [
    (_payment().copyWith(chainSwap: chain), 'Transfer ID', chain.id),
    (_payment().copyWith(lightningSwap: lightning), 'Swap ID', lightning.id),
    (
      _payment().copyWith(lightningOrder: order),
      'Order number',
      '$orderNumber',
    ),
  ]) {
    testWidgets('$label copies the entire reference', (tester) async {
      String? copied;
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.arguments case {'text': final String value}
            when call.method == 'Clipboard.setData') {
          copied = value;
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      await pumpFacts(tester, state);
      expect(find.text(label), findsOneWidget);
      await tester.longPress(find.bySemanticsLabel('$label, $reference'));
      expect(copied, reference);
      expect(find.byType(BullValueSheet), findsNothing);
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
    });
  }

  for (final fee in <int?>[null, 17]) {
    test('max-send review projects all prepared recipients with fee $fee', () {
      final amounts = SendReviewAmounts.payment(
        reviewedAmount: 100,
        recipientCount: 2,
        preparedRecipientAmounts: [300, 500],
        amountUnavailable: false,
        networkFee: fee,
      );
      expect(amounts.recipient, 800);
      expect(amounts.debit, fee == null ? null : 817);
    });
  }

  for (final enabled in [false, true]) {
    test(
      'Payjoin $enabled distinguishes outputs with change from sender debit',
      () {
        final amounts = SendReviewAmounts.payment(
          reviewedAmount: 500,
          recipientCount: 1,
          preparedRecipientAmounts: [500],
          amountUnavailable: false,
          networkFee: 17,
          preparedOutputTotal: 800,
          willAttemptPayjoin: enabled,
        );
        expect(amounts.recipient, 500);
        expect(amounts.debit, 517);
        expect(amounts.estimated, enabled);
        expect(amounts.preparedOutputTotal, enabled ? 800 : null);
      },
    );
  }

  test(
    'original Payjoin fallback is exact and uses the original network fee',
    () {
      final session = PayjoinSenderSession(
        status: PayjoinStatus.completed,
        uri: 'bitcoin:fixture?pj=https://example.invalid',
        network: BitcoinNetwork.mainnet,
        walletId: 'source',
        createdAt: DateTime.utc(2026, 1, 1),
        expiresAt: DateTime.utc(2026, 1, 2),
        amount: Sats.fromInt(100000),
        originalTransactionId: 'original',
        transactionId: 'original',
      );
      final review = _payment().copyWith(payjoinSender: session).reviewAmounts;
      expect(review.estimated, isFalse);
      expect(review.debit, 101240);
      expect(review.components, [(kind: ReviewFeeKind.network, sats: 1240)]);
    },
  );

  test('standard review separates the recipient from the wallet debit', () {
    final review = _payment().reviewAmounts;
    expect(review.recipient, 100000);
    expect(review.debit, 101240);
    expect(review.fee, 1240);
    expect(review.estimated, isFalse);
  });

  test(
    'Payjoin displays the original fee as an estimate before negotiation',
    () {
      final review = _payment()
          .copyWith(
            payjoinGloballyEnabled: true,
            paymentRequest: const PaymentRequest.bip21(
              network: BitcoinNetwork.mainnet,
              uri: 'bitcoin:fixture?pj=https://example.invalid',
              address: 'fixture',
              pj: 'https://example.invalid',
            ),
          )
          .reviewAmounts;
      expect(review.debit, 101240);
      expect(review.estimated, isTrue);
      expect(review.components, [(kind: ReviewFeeKind.original, sats: 1240)]);
    },
  );

  test('settled Payjoin uses only the matching wallet share', () {
    final base = _payment().copyWith(payjoinSender: _sender());
    expect(base.reviewAmounts.fee, isNull);
    const observed = WalletTransaction(
      walletId: 'source',
      network: BitcoinNetwork.mainnet,
      direction: WalletTransactionDirection.outgoing,
      status: WalletTransactionStatus.pending,
      txId: 'proposal',
      amountSat: 99600,
      feeSat: 1100,
      vsize: 200,
      inputs: [],
      outputs: [],
      isRbf: false,
    );
    final result = base.copyWith(walletTransaction: observed).reviewAmounts;
    expect(result.recipient, 100000);
    expect(result.debit, 100700);
    expect(result.estimated, isFalse);
    expect(result.components, [(kind: ReviewFeeKind.sender, sats: 700)]);
    expect(
      base
          .copyWith(walletTransaction: observed.copyWith(walletId: 'other'))
          .reviewAmounts
          .fee,
      isNull,
    );
  });

  test(
    'a chain swap does not subtract the source fee from the quote twice',
    () {
      final chain = Swap.chain(
        id: 'chain-swap',
        keyIndex: 0,
        type: SwapType.bitcoinToLiquid,
        status: SwapStatus.pending,
        network: BitcoinNetwork.mainnet,
        creationTime: DateTime.utc(2026),
        sendWalletId: 'source',
        paymentAddress: 'fixture',
        paymentAmount: 100000,
        fees: const SwapFees(
          claimFee: 23,
          serverNetworkFees: 178,
          boltzFee: 250,
        ),
      ) as ChainSwap;
      final review = _payment()
          .copyWith(chainSwap: chain, bitcoinAbsoluteFeesSat: 17)
          .reviewAmounts;
      expect(review.recipient, 99549);
      expect(review.debit, 100017);
      expect(review.fee, 468);
      expect(review.components, [
        (kind: ReviewFeeKind.lockup, sats: 17),
        (kind: ReviewFeeKind.claim, sats: 23),
        (kind: ReviewFeeKind.server, sats: 178),
        (kind: ReviewFeeKind.service, sats: 250),
      ]);
      expect(review.providerFeePercent, isNull);
    },
  );

  group('the provider rate of a swap review', () {
    test('is the rate the swap carries beside its service fee', () {
      final review = SendReviewAmounts.swap(
        credit: 99549,
        funding: 100000,
        networkFee: 17,
        fees: const SwapFees(claimFee: 23, serverNetworkFees: 178),
        providerPercent: 0.25,
      );
      expect(review.components.last, (kind: ReviewFeeKind.service, sats: 250));
      expect(review.providerFeePercent, 0.25);
    });

    test('is unknown without a rate, a service fee or an itemised quote', () {
      expect(
        SendReviewAmounts.swap(
          credit: 99549,
          funding: 100000,
          networkFee: 17,
        ).providerFeePercent,
        isNull,
      );
      expect(
        SendReviewAmounts.swap(
          credit: 100000,
          funding: 100000,
          networkFee: 17,
          providerPercent: 0.25,
        ).providerFeePercent,
        isNull,
      );
      expect(
        SendReviewAmounts.swap(
          credit: 99900,
          funding: 100000,
          networkFee: 17,
          fees: const SwapFees(claimFee: 23, serverNetworkFees: 178),
          providerPercent: 0.25,
        ).providerFeePercent,
        isNull,
      );
    });

    test('comes from the Boltz swap, never from an order', () {
      expect(
        _payment()
            .copyWith(
              chainSwap: chain.copyWith(
                fees: const SwapFees(boltzPercent: 0.25, claimFee: 23),
              ),
              bitcoinAbsoluteFeesSat: 17,
            )
            .reviewAmounts
            .providerFeePercent,
        0.25,
      );
      expect(
        _payment()
            .copyWith(
              chainSwap: chain.copyWith(
                fees: const SwapFees(boltzPercent: 0.25, claimFee: 23),
              ),
              lightningOrder: order,
              bitcoinAbsoluteFeesSat: 17,
            )
            .reviewAmounts
            .providerFeePercent,
        isNull,
      );
    });
  });
}
