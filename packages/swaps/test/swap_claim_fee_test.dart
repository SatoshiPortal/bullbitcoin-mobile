import 'package:fees/fees.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:primitives/primitives.dart';
import 'package:swaps/src/data/swap_claim_fee.dart';

class _Fees extends Mock implements Fees {}

void main() {
  test('the swap claim and refund fee callback uses Electrum', () async {
    final fees = _Fees();
    const network = BitcoinNetwork.mainnet;
    const rate = NetworkFeeRelayPolicy.minRelay;
    when(() => fees.estimate(network))
        .thenAnswer((_) async => const Err(FeeEstimateUnavailableFailure()));
    when(() => fees.estimate(network, source: FeeSource.electrum)).thenAnswer(
      (_) async => const Ok(
        FeeOptions(fastest: rate, economic: rate, slow: rate, minRelay: rate),
      ),
    );

    expect(
      await electrumSwapClaimFee(fees)(
        environment: NetworkEnv.mainnet,
        isLiquid: false,
        txSize: 200,
      ),
      20,
    );
    verify(() => fees.estimate(network, source: FeeSource.electrum)).called(1);
  });
}
