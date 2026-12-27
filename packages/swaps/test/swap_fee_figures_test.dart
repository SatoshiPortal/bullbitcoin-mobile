import 'package:primitives/primitives.dart';
import 'package:swaps/src/domain/entities/swap.dart';
import 'package:test/test.dart';

const _thousandSatInvoice =
    'lnbc10u1p59tufasp53yuqahahgct058zglxvhezp9nyz5fvt2kn2lsl6mg9qgsts8c72spp56hym2dpcyy0878h7q5h4t30cwclp9vd0tqpn4dns0a3mmspzkh9qdqqxqyp2xqcqz95rzjqg2n4jluz7ty6mn96krzje43zm7ylttjvcxcccg99tmm30s6lm4d6zzxeyqq28qqqqqqqqqqqqqqq9gq2y9qyysgqpmw883kkclyxpr2u8mg9pl47909yhtt83pjvt3qz3s9puyf39vdp4ar7zu47r4mfawkc2s99vm292udx9n3s5fnrjyngnsxkxn2l60qpn65s0t';

const _millionSatInvoiceWithEmptyFeatureField =
    'lnbc10m1p45n5sqdq8w3jhxaqpp5wtxkappzcsrlkmgfs6g0zyct0hkhashh7hsaxz7e65slq9fkx7fssp5qurswpc8qurswpc8qurswpc8qurswpc8qurswpc8qurswpc8qurs9qrsgqcqzys9qq04n08puy7q2fyfr3v0ljycqmfl9t26a7h4vr4f43l6dj9v3vsc353dda548nxzxrs8w6jpd608e750e3hu5w5mryt84k2cl7upl9xwcq2ul4kx';

void main() {
  Swap chain({
    int? expectedOnchainAmount,
    int boltzFee = 250,
    int? refundFee,
  }) => Swap.chain(
    id: 'chain',
    keyIndex: 0,
    type: SwapType.liquidToBitcoin,
    status: SwapStatus.pending,
    network: LiquidNetwork.mainnet,
    creationTime: DateTime.utc(2026),
    sendWalletId: 'w',
    paymentAddress: 'lq1lockup',
    paymentAmount: 100_000,
    expectedOnchainAmount: expectedOnchainAmount,
    fees: SwapFees(
      boltzFee: boltzFee,
      lockupFee: 30,
      claimFee: 400,
      refundFee: refundFee,
      serverNetworkFees: 600,
    ),
  );

  Swap reverse({int? expectedOnchainAmount, int boltzFee = 3}) =>
      Swap.lnReceive(
        id: 'reverse',
        keyIndex: 0,
        type: SwapType.lightningToLiquid,
        status: SwapStatus.pending,
        network: LiquidNetwork.mainnet,
        creationTime: DateTime.utc(2026),
        receiveWalletId: 'w',
        invoice: _thousandSatInvoice,
        expectedOnchainAmount: expectedOnchainAmount,
        fees: SwapFees(boltzFee: boltzFee, lockupFee: 20, claimFee: 15),
      );

  group('chain swap', () {
    test('the receive amount is what the provider committed to deliver', () {
      expect(chain(expectedOnchainAmount: 99_150).receieveAmount, 98_750);
    });

    test('a committed amount far below the fee table decides the figures', () {
      final swap = chain(expectedOnchainAmount: 1_000);

      expect(swap.receieveAmount, 600);
      expect(swap.totalFeesSat, 99_430);
      expect(swap.getFeeAsPercentOfAmount(), closeTo(99.43, 0.001));
      expect(swap.showFeeWarning(), isTrue);
    });

    test('an honest swap shows no warning', () {
      final swap = chain(expectedOnchainAmount: 99_150);

      expect(swap.totalFeesSat, 1_280);
      expect(swap.showFeeWarning(), isFalse);
      expect(swap.isProviderFeeHigh, isFalse);
    });

    test('without a committed amount the fee table is used', () {
      final swap = chain();

      expect(swap.receieveAmount, 98_750);
      expect(swap.totalFeesSat, 1_280);
    });

    test('a refund fee replaces the claim fee', () {
      expect(
        chain(expectedOnchainAmount: 99_150, refundFee: 100).totalFeesSat,
        980,
      );
    });
  });

  group('reverse swap', () {
    test('the receive amount is what the provider committed to deliver', () {
      expect(reverse(expectedOnchainAmount: 977).receieveAmount, 962);
    });

    test('a committed amount far below the fee table raises the warning', () {
      final swap = reverse(expectedOnchainAmount: 100);

      expect(swap.receieveAmount, 85);
      expect(swap.totalFeesSat, 915);
      expect(swap.showFeeWarning(), isTrue);
    });
  });

  group('an invoice carrying a second, empty feature field', () {
    test('reads as its full amount', () {
      expect(
        Swap.invoiceAmountSat(_millionSatInvoiceWithEmptyFeatureField),
        1_000_000,
      );
    });

    test('raises the warning when the provider commits to far less', () {
      final swap = Swap.lnReceive(
        id: 'reverse',
        keyIndex: 0,
        type: SwapType.lightningToLiquid,
        status: SwapStatus.pending,
        network: LiquidNetwork.mainnet,
        creationTime: DateTime.utc(2026),
        receiveWalletId: 'w',
        invoice: _millionSatInvoiceWithEmptyFeatureField,
        expectedOnchainAmount: 999,
        fees: const SwapFees(boltzFee: 0, lockupFee: 999_000, claimFee: 0),
      );

      expect(swap.totalFeesSat, 999_001);
      expect(swap.showFeeWarning(), isTrue);
    });
  });

  group('provider fee', () {
    test('exactly 1.5% is not high', () {
      expect(chain(boltzFee: 1_500).isProviderFeeHigh, isFalse);
    });

    test('above 1.5% is high', () {
      final swap = chain(boltzFee: 1_501);

      expect(swap.isProviderFeeHigh, isTrue);
      expect(swap.providerFeePercent, 1.5);
    });

    test('a rate providers charge today, 1%, is not high', () {
      expect(chain(boltzFee: 1_000).isProviderFeeHigh, isFalse);
    });

    test('the limit holds to the sat on small amounts', () {
      expect(reverse(boltzFee: 15).isProviderFeeHigh, isFalse);
      expect(reverse(boltzFee: 16).isProviderFeeHigh, isTrue);
    });

    test('a swap without stored fees is not flagged', () {
      final swap = Swap.chain(
        id: 'chain',
        keyIndex: 0,
        type: SwapType.liquidToBitcoin,
        status: SwapStatus.pending,
        network: LiquidNetwork.mainnet,
        creationTime: DateTime.utc(2026),
        sendWalletId: 'w',
        paymentAddress: 'lq1lockup',
        paymentAmount: 100_000,
      );

      expect(swap.isProviderFeeHigh, isFalse);
      expect(swap.totalFeesSat, isNull);
    });
  });
}
