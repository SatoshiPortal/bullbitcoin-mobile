import 'package:fees/fees.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:primitives/primitives.dart';
import 'package:send/src/payment/domain/lightning_max_amount.dart';
import 'package:send/src/payment/domain/send_failure.dart';
import 'package:send/src/payment/domain/usecases/get_lightning_max_amount_usecase.dart';
import 'package:spend/spend.dart';
import 'package:spend/testing.dart';
import 'package:swaps/swaps.dart';

import '../../testing/send_source_fixture.dart';

class _MockGetSwapLimitsAndFeesUsecase extends Mock
    implements GetSwapLimitsAndFeesUsecase {}

/// A wallet of one kind of coin: a payment costs [drainFeeSat] without a
/// change output and [changeFeeSat] with one. A Liquid payment of a fixed
/// amount always has a change output of at least one satoshi; a Bitcoin one
/// drops change it cannot afford.
final class _Wallet extends FakeSpend {
  final int spendableSat;
  final int drainFeeSat;
  static const changeFeeSat = 33;
  final SpendFailure? drainFailure;
  final bool measuresChangeFee;
  final liquidAmountsSat = <int?>[];
  final bitcoinAmountsSat = <int?>[];
  final addresses = <String>{};
  Set<Outpoint>? selectedInputs;
  bool? selectedOnly;

  _Wallet({
    required this.spendableSat,
    this.drainFeeSat = 26,
    this.drainFailure,
    this.measuresChangeFee = true,
  });

  @override
  Future<Result<PreparedLiquidSpend, SpendFailure>> prepareLiquid({
    required String walletId,
    required String address,
    required RelativeFee feeRate,
    int? amountSat,
    bool drain = false,
    Set<Outpoint>? selectedInputs,
  }) async {
    addresses.add(address);
    liquidAmountsSat.add(drain ? null : amountSat);
    this.selectedInputs = selectedInputs;
    if (drain) {
      if (drainFailure case final failure?) return Err(failure);
      return Ok(
        SpendFixtures.preparedLiquid(
          unsignedPset: 'drain',
          fee: Sats.fromInt(drainFeeSat),
          amountSent: Sats.fromInt(spendableSat - drainFeeSat),
        ),
      );
    }
    final amount = amountSat ?? 0;
    // The first fixed build is the fee measurement.
    if (!measuresChangeFee && liquidAmountsSat.length == 2) {
      return const Err(SpendBuildRefusedFailure());
    }
    if (amount + changeFeeSat + 1 > spendableSat) {
      return const Err(SpendInsufficientFundsFailure());
    }
    return Ok(
      SpendFixtures.preparedLiquid(
        unsignedPset: 'fixed',
        fee: Sats.fromInt(changeFeeSat),
        amountSent: Sats.fromInt(amount),
      ),
    );
  }

  @override
  Future<Result<PreparedBitcoinSpend, SpendFailure>> prepareBitcoin({
    required String walletId,
    required List<BitcoinTransactionRecipient> recipients,
    required NetworkFee networkFee,
    Set<Outpoint>? selectedInputs,
    bool selectedOnly = false,
    bool replaceByFee = true,
  }) async {
    final recipient = recipients.single;
    addresses.add(recipient.address);
    bitcoinAmountsSat.add(recipient.amountSat?.value.toInt());
    this.selectedInputs = selectedInputs;
    this.selectedOnly = selectedOnly;
    if (recipient.receivesRemainder) {
      if (drainFailure case final failure?) return Err(failure);
      return Ok(
        SpendFixtures.preparedBitcoin(
          unsignedPsbt: 'drain',
          fee: Sats.fromInt(drainFeeSat),
          recipientAmountsSat: [Sats.fromInt(spendableSat - drainFeeSat)],
        ),
      );
    }
    final amount = recipient.amountSat?.value.toInt() ?? 0;
    if (amount + drainFeeSat > spendableSat) {
      return const Err(SpendInsufficientFundsFailure());
    }
    return Ok(
      SpendFixtures.preparedBitcoin(
        unsignedPsbt: 'fixed',
        fee: Sats.fromInt(spendableSat - amount),
        recipientAmountsSat: [Sats.fromInt(amount)],
      ),
    );
  }
}

void main() {
  const rate = RelativeFee(25);
  const percent = 0.1;
  const minerFees = 19;
  late _MockGetSwapLimitsAndFeesUsecase limitsAndFees;

  int ceiling(int invoiceSat) => submarineLockupCeilingSat(
    invoiceSat: invoiceSat,
    feePercent: percent,
    minerFeesSat: minerFees,
  );

  void stubSwap({int min = 1000, int max = 25000000}) {
    for (final type in [
      SwapType.liquidToLightning,
      SwapType.bitcoinToLightning,
    ]) {
      when(() => limitsAndFees.execute(type)).thenAnswer(
        (_) async => Ok((
          SwapLimits(min: min, max: max),
          const SwapFees(
            boltzPercent: percent,
            lockupFee: minerFees,
            claimFee: minerFees,
          ),
        )),
      );
    }
  }

  setUp(() {
    limitsAndFees = _MockGetSwapLimitsAndFeesUsecase();
    stubSwap();
  });

  final liquid = sendSourceFixture(
    id: 'liquid',
    network: LiquidNetwork.mainnet,
  );
  final bitcoin = sendSourceFixture(id: 'bitcoin');

  group('from Liquid', () {
    test('leaves only the change satoshi and the swap rounding', () async {
      final wallet = _Wallet(spendableSat: 499278);

      final result = await GetLightningMaxAmountUsecase(
        wallet,
        limitsAndFees,
      ).execute(wallet: liquid, networkFee: rate);

      final invoiceSat = (result as Ok<int, SendFailure>).value;
      final leftSat = 499278 - ceiling(invoiceSat) - 33;
      expect(leftSat, inInclusiveRange(1, 2));
      // One satoshi more would not leave the change output its satoshi.
      expect(499278 - ceiling(invoiceSat + 1) - 33, lessThan(1));
      // The answer was built, at its ceiling, before being returned.
      expect(wallet.liquidAmountsSat.last, ceiling(invoiceSat));
      expect(wallet.addresses, {
        boltzLockupEstimateAddress(LiquidNetwork.mainnet),
      });
    });

    test(
      'falls back to the payment it built when the fee is unmeasured',
      () async {
        final wallet = _Wallet(spendableSat: 499278, measuresChangeFee: false);

        final result = await GetLightningMaxAmountUsecase(
          wallet,
          limitsAndFees,
        ).execute(wallet: liquid, networkFee: rate);

        final invoiceSat = (result as Ok<int, SendFailure>).value;
        expect(ceiling(invoiceSat), lessThanOrEqualTo(499278 - 2 * 26 - 1));
        expect(ceiling(invoiceSat + 1), greaterThan(499278 - 2 * 26 - 1));
      },
    );

    test('spends only the selected coins', () async {
      const outpoint = (txId: 'selected', vout: 0);
      final wallet = _Wallet(spendableSat: 75000);

      final result = await GetLightningMaxAmountUsecase(wallet, limitsAndFees)
          .execute(
            wallet: liquid,
            networkFee: rate,
            selectedInputs: {outpoint},
            selectedOnly: true,
          );

      expect(result, isA<Ok<int, SendFailure>>());
      expect(wallet.selectedInputs, {outpoint});
    });

    test('needs a fee rate', () async {
      final result = await GetLightningMaxAmountUsecase(
        _Wallet(spendableSat: 499278),
        limitsAndFees,
      ).execute(wallet: liquid, networkFee: const AbsoluteFee(100));

      expect(
        (result as Err<int, SendFailure>).failure,
        isA<SendFeesUnavailableFailure>(),
      );
    });

    test('a wallet that cannot pay the fees has nothing to send', () async {
      final result = await GetLightningMaxAmountUsecase(
        _Wallet(spendableSat: 50),
        limitsAndFees,
      ).execute(wallet: liquid, networkFee: rate);

      expect(
        (result as Err<int, SendFailure>).failure,
        isA<SendInsufficientBalanceFailure>(),
      );
    });
  });

  group('from Bitcoin', () {
    test('locks everything the drain leaves, with no change', () async {
      final wallet = _Wallet(spendableSat: 2000000, drainFeeSat: 450);

      final result = await GetLightningMaxAmountUsecase(
        wallet,
        limitsAndFees,
      ).execute(wallet: bitcoin, networkFee: rate);

      final invoiceSat = (result as Ok<int, SendFailure>).value;
      expect(2000000 - 450 - ceiling(invoiceSat), inInclusiveRange(0, 1));
      expect(wallet.bitcoinAmountsSat, [null, ceiling(invoiceSat)]);
      expect(wallet.addresses, {
        boltzLockupEstimateAddress(BitcoinNetwork.mainnet),
      });
      expect(wallet.liquidAmountsSat, isEmpty);
    });

    test('passes the coin selection of the payment', () async {
      const outpoint = (txId: 'selected', vout: 1);
      final wallet = _Wallet(spendableSat: 2000000, drainFeeSat: 450);

      final result = await GetLightningMaxAmountUsecase(wallet, limitsAndFees)
          .execute(
            wallet: bitcoin,
            networkFee: rate,
            selectedInputs: {outpoint},
            selectedOnly: true,
          );

      expect(result, isA<Ok<int, SendFailure>>());
      expect(wallet.selectedInputs, {outpoint});
      expect(wallet.selectedOnly, isTrue);
    });
  });

  test('stops at what the recipient and the swap accept', () async {
    Future<int> most({int? recipientMaximumSat}) async {
      final result =
          await GetLightningMaxAmountUsecase(
            _Wallet(spendableSat: 50000000),
            limitsAndFees,
          ).execute(
            wallet: liquid,
            networkFee: rate,
            recipientMaximumSat: recipientMaximumSat,
          );
      return (result as Ok<int, SendFailure>).value;
    }

    expect(await most(), 25000000);
    expect(await most(recipientMaximumSat: 100000), 100000);
  });

  test('reports the minimum a small wallet cannot reach', () async {
    Future<SendFailure> failure({int recipientMinimumSat = 1}) async {
      final result =
          await GetLightningMaxAmountUsecase(
            _Wallet(spendableSat: 900),
            limitsAndFees,
          ).execute(
            wallet: liquid,
            networkFee: rate,
            recipientMinimumSat: recipientMinimumSat,
          );
      return (result as Err<int, SendFailure>).failure;
    }

    expect(
      await failure(),
      isA<SendAmountOutOfBoundsFailure>().having(
        (failure) => failure.minimumSat,
        'minimumSat',
        BigInt.from(1000),
      ),
    );
    expect(
      await failure(recipientMinimumSat: 5000),
      isA<SendAmountOutOfBoundsFailure>().having(
        (failure) => failure.minimumSat,
        'minimumSat',
        BigInt.from(5000),
      ),
    );
  });

  test('a wallet without spendable coins is short of balance', () async {
    final result = await GetLightningMaxAmountUsecase(
      _Wallet(
        spendableSat: 0,
        drainFailure: const SpendNoSpendableInputsFailure(),
      ),
      limitsAndFees,
    ).execute(wallet: bitcoin, networkFee: rate);

    expect(
      (result as Err<int, SendFailure>).failure,
      isA<SendInsufficientBalanceFailure>(),
    );
  });

  test('a swap provider that does not answer builds nothing', () async {
    when(() => limitsAndFees.execute(SwapType.liquidToLightning))
        .thenAnswer((_) async => const Err(SwapsBoltzUnavailableFailure()));
    final wallet = _Wallet(spendableSat: 499278);

    final result = await GetLightningMaxAmountUsecase(
      wallet,
      limitsAndFees,
    ).execute(wallet: liquid, networkFee: rate);

    expect(
      (result as Err<int, SendFailure>).failure,
      isA<SendSwapCreationFailure>(),
    );
    expect(wallet.liquidAmountsSat, isEmpty);
  });

  test('a network Boltz does not serve has no route', () async {
    final result =
        await GetLightningMaxAmountUsecase(
          _Wallet(spendableSat: 499278),
          limitsAndFees,
        ).execute(
          wallet: sendSourceFixture(network: BitcoinNetwork.signet),
          networkFee: rate,
        );

    expect(
      (result as Err<int, SendFailure>).failure,
      isA<SendSwapRouteUnavailableFailure>(),
    );
  });
}
