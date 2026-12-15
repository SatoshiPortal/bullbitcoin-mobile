import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';
import 'package:swap_feature/src/presentation/internal_swap_review.dart';
import 'package:swaps/swaps.dart';

ChainSwap _swap({SwapFees? fees, int? expectedOnchainAmount}) => Swap.chain(
  id: 'swap',
  keyIndex: 0,
  type: SwapType.bitcoinToLiquid,
  status: SwapStatus.pending,
  network: BitcoinNetwork.testnet,
  creationTime: DateTime.utc(2026),
  sendWalletId: 'source',
  receiveWalletId: 'destination',
  paymentAddress: 'fixture',
  paymentAmount: 100000,
  expectedOnchainAmount: expectedOnchainAmount,
  fees: fees,
) as ChainSwap;

void main() {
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
    },
  );

  test('respects the explicit claim quote and the rounded provider fee', () {
    final quote = InternalSwapQuote(
      _swap(
        expectedOnchainAmount: 99400,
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
    expect(quote.totalFee, 291);
  });

  test('does not invent a destination credit or fees without a quote', () {
    final quote = InternalSwapQuote(_swap());
    expect(quote.destinationCredit, isNull);
    expect(quote.totalFee, isNull);
  });
}
