import 'package:bull_payjoin/bull_payjoin.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';
import 'package:satoshifier/payment_request.dart';
import 'package:send/src/payment/domain/send_review_amounts.dart';
import 'package:send/src/payment/presentation/bloc/send_state.dart';
import 'package:send/src/payment/presentation/send_review.dart';
import 'package:send/src/payment/presentation/send_wallet_view.dart';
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
    },
  );
}
