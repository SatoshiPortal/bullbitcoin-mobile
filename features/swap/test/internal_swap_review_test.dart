import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';
import 'package:swap_feature/src/domain/internal_swap_quote.dart';
import 'package:swaps/swaps.dart';

ChainSwap _swap({
  SwapFees? fees,
  int? expectedOnchainAmount,
  SwapType type = SwapType.bitcoinToLiquid,
}) => Swap.chain(
  id: 'swap',
  keyIndex: 0,
  type: type,
  status: SwapStatus.pending,
  network: type == SwapType.bitcoinToLiquid
      ? BitcoinNetwork.testnet
      : LiquidNetwork.testnet,
  creationTime: DateTime.utc(2026),
  sendWalletId: 'source',
  receiveWalletId: 'destination',
  paymentAddress: 'fixture',
  paymentAmount: 100000,
  expectedOnchainAmount: expectedOnchainAmount,
  fees: fees,
) as ChainSwap;

void main() {
  test('same-chain credit is the prepared output, not the full debit', () {
    const quote = InternalSwapQuote.sameChain(principal: 975, lockupFee: 17);
    expect(quote.destinationCredit, 975);
    expect(quote.sourceDebit, 992);
    expect(quote.totalFee, 17);
    expect(quote.adjustment, 0);
  });

  test(
    'separates the source debit from the destination quote and total fees',
    () {
      final quote = InternalSwapQuote(
        _swap(
          fees: const SwapFees(
            lockupFee: 17,
            claimFee: 23,
            serverNetworkFees: 178,
            boltzFee: 250,
          ),
        ),
      );
      expect(quote.sourceDebit, 100017);
      expect(quote.destinationCredit, 99549);
      expect(quote.totalFee, 468);
      expect(quote.serviceFeePercent, isNull);
    },
  );

  for (final type in [SwapType.bitcoinToLiquid, SwapType.liquidToBitcoin]) {
    test(
      '$type reconciles the explicit claim quote and the rounded provider fee',
      () {
        final quote = InternalSwapQuote(
          _swap(
            expectedOnchainAmount: 99400,
            type: type,
            fees: const SwapFees(
              claimFee: 23,
              boltzFee: 249,
              boltzPercent: 0.25001,
            ),
          ),
          preparedLockupFee: 17,
        );
        expect(quote.sourceDebit, 100017);
        expect(quote.destinationCredit, 99377);
        expect(quote.serviceFee, 251);
        expect(quote.serviceFeePercent, 0.25001);
        expect(quote.totalFee, 640);
        expect(quote.adjustment, 349);
        expect(
          (quote.destinationCredit, quote.totalFee),
          (99377, 100017 - 99377),
        );
        expect(
          [
            quote.lockupFee,
            quote.claimFee,
            quote.refundFee,
            quote.serverFee,
            quote.serviceFee,
            quote.adjustment,
          ].nonNulls.fold<int>(0, (sum, fee) => sum + fee),
          quote.totalFee,
        );
      },
    );
  }

  test('does not invent a destination credit or fees without a quote', () {
    final quote = InternalSwapQuote(_swap());
    expect(quote.sourceDebit, isNull);
    expect(quote.destinationCredit, isNull);
    expect(quote.totalFee, isNull);
  });
}
