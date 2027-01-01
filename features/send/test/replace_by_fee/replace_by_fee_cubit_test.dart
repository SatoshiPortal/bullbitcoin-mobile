import 'package:fees/fees.dart';
import 'package:primitives/primitives.dart' show BitcoinNetwork, Err, Ok;
import 'package:send/src/replace_by_fee/domain/replacement_target.dart';
import 'package:send/src/replace_by_fee/domain/bump_fee_usecase.dart';
import 'package:send/src/replace_by_fee/domain/fee_entity.dart';
import 'package:send/src/replace_by_fee/domain/replace_by_fee_failure.dart';
import 'package:send/src/replace_by_fee/presentation/cubit.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockBumpFeeUsecase extends Mock implements BumpFeeUsecase {}

ReplacementTarget _tx() => (
  walletId: 'w1',
  network: BitcoinNetwork.mainnet,
  txId: 'abc',
  feeSat: 200,
  vsize: 140,
);

FeeOptions _fees() => const FeeOptions(
  fastest: RelativeFee(2000), // 8 sat/vB
  economic: RelativeFee(500),
  slow: RelativeFee(250),
  minRelay: RelativeFee(25), // 0.1 sat/vB
);

void main() {
  setUpAll(() {
    registerFallbackValue(const RelativeFee(250));
  });

  late _MockBumpFeeUsecase bumpFee;

  Future<ReplaceByFeeCubit> buildCubit({FeeOptions? fees}) async {
    when(
      () => bumpFee.verifyOriginalTransaction(
        walletId: any(named: 'walletId'),
        txid: any(named: 'txid'),
        network: _tx().network,
      ),
    ).thenAnswer((_) async => const Ok(null));
    when(() => bumpFee.getNetworkFees(_tx().network))
        .thenAnswer((_) async => Ok(fees ?? _fees()));
    final cubit = ReplaceByFeeCubit(
      originalTransaction: _tx(),
      bumpFeeUsecase: bumpFee,
    );
    // init() is async in the constructor — let it settle.
    await Future<void>.delayed(Duration.zero);
    return cubit;
  }

  setUp(() {
    bumpFee = _MockBumpFeeUsecase();
  });

  group('ReplaceByFeeCubit — manipulated transaction guard', () {
    test(
      'failed verification blocks init: failure set, fees never fetched',
      () async {
        when(
          () => bumpFee.verifyOriginalTransaction(
            walletId: any(named: 'walletId'),
            txid: any(named: 'txid'),
            network: _tx().network,
          ),
        ).thenAnswer(
          (_) async => const Err(ReplaceByFeeManipulatedTransactionFailure()),
        );
        final cubit = ReplaceByFeeCubit(
          originalTransaction: _tx(),
          bumpFeeUsecase: bumpFee,
        );
        await Future<void>.delayed(Duration.zero);

        expect(
          cubit.state.failure,
          isA<ReplaceByFeeManipulatedTransactionFailure>(),
        );
        expect(cubit.state.newFeeRate, isNull);
        verifyNever(() => bumpFee.getNetworkFees(_tx().network));
      },
    );
  });

  group('ReplaceByFeeCubit — prefilled bump rate', () {
    test('clears the BDK threshold when fee/vsize is fractional', () async {
      final cubit = await buildCubit();

      // The fixture pays 200 sat over a 140-vbyte transaction. `vsize` is
      // BDK's `Transaction::vsize()` — ceil(weight/4) — so a 140-vbyte tx
      // weighs between 557 and 560 wu, and BDK derives the rate it must beat
      // from that weight, not from vsize. The strictest case is the lightest
      // weight: 200 sat over 557 wu = 359.06 sat/kwu, which BDK floors to 359.
      // A valid replacement must clear that plus the 250 sat/kwu (1 sat/vByte)
      // incremental relay fee, so the prefilled rate has to be >= 609.
      //
      // Computing the original rate as `feeSat / vsize` instead gives
      // 357.14 sat/kwu, and rounding `357.14 + 250` to the nearest sat/kwu
      // rounds *down* to 607 — two steps under the threshold. The user then
      // sees a rate the app itself proposed being rejected as too low.
      const lightestWeightWu = 4 * 140 - 3;
      const strictestOriginalSatPerKwu = 200 * 1000 ~/ lightestWeightWu;
      const incrementalRelaySatPerKwu = 250;

      expect(
        cubit.state.newFeeRate!.feeRate.satPerKwu,
        greaterThanOrEqualTo(
          strictestOriginalSatPerKwu + incrementalRelaySatPerKwu,
        ),
      );
    });

    test('stays valid after the two-decimal input round-trip', () {
      const feeSat = 201;
      const vsize = 140;
      final minimum = NetworkFeeRelayPolicy.minimumReplacementSatPerKwu(
        feeSat: feeSat,
        vsize: vsize,
      );
      final prefill = NetworkFeeRelayPolicy.replacementPrefillSatPerKwu(
        feeSat: feeSat,
        vsize: vsize,
      );
      final displayed = (prefill / 250).toStringAsFixed(2);
      final reparsed = NetworkFee.relativeFromSatPerVbyte(
        double.parse(displayed),
      ).satPerKwu;

      expect(minimum, 611);
      expect(displayed, '2.45');
      expect(reparsed, greaterThanOrEqualTo(minimum));
    });

    test('rounds up above the live relay floor when it is higher', () async {
      const relayFloor = RelativeFee(1001);
      final cubit = await buildCubit(
        fees: _fees().copyWith(minRelay: relayFloor),
      );
      final rate = cubit.state.newFeeRate?.feeRate;
      expect(rate, const RelativeFee(1003));
      final displayed = rate?.satPerVbyte.toStringAsFixed(2);
      expect(displayed, '4.01');
      expect(_tx().feeFloorSatPerKwu(relayFloor), relayFloor.satPerKwu);
      await cubit.close();
    });
  });

  group('ReplaceByFeeCubit — below-floor selection gate', () {
    test('broadcast rejects a preset below the replacement floor', () async {
      final cubit = await buildCubit();
      cubit.onChangeFee(
        const FeeEntity(type: FeeType.fastest, feeRate: RelativeFee(25)),
      );
      await cubit.broadcast();
      expect(cubit.state.failure, isA<ReplaceByFeeFeeRateTooLowFailure>());
      verifyNever(
        () => bumpFee.execute(
          walletId: any(named: 'walletId'),
          txid: any(named: 'txid'),
          newFeeRate: any(named: 'newFeeRate'),
          network: BitcoinNetwork.mainnet,
        ),
      );
    });

    test('broadcast refuses while the custom field is below floor', () async {
      final cubit = await buildCubit();
      // newFeeRate is seeded above floor by init(); the user then types a
      // sub-floor rate, which the widget reports via markCustomFeeBelowFloor.
      cubit.markCustomFeeBelowFloor();

      await cubit.broadcast();

      expect(cubit.state.failure, isA<ReplaceByFeeFeeRateTooLowFailure>());
      verifyNever(
        () => bumpFee.execute(
          walletId: any(named: 'walletId'),
          txid: any(named: 'txid'),
          newFeeRate: any(named: 'newFeeRate'),
          network: BitcoinNetwork.mainnet,
        ),
      );
    });

    test('a valid selection clears the flag and broadcast proceeds', () async {
      final cubit = await buildCubit();
      cubit.markCustomFeeBelowFloor();
      // Re-typing a valid above-floor rate (or tapping Fastest) re-commits.
      cubit.onChangeFee(
        const FeeEntity(type: FeeType.custom, feeRate: RelativeFee(1000)),
      );
      expect(cubit.state.customFeeBelowFloor, isFalse);

      when(
        () => bumpFee.execute(
          walletId: any(named: 'walletId'),
          txid: any(named: 'txid'),
          newFeeRate: any(named: 'newFeeRate'),
          network: BitcoinNetwork.mainnet,
        ),
      ).thenAnswer((_) async => const Ok('txid-1'));

      await cubit.broadcast();

      expect(cubit.state.txid, 'txid-1');
      expect(cubit.state.failure, isNull);
    });
  });
}
