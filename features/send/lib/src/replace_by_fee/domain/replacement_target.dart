import 'package:fees/fees.dart';
import 'package:primitives/primitives.dart' show Network;

/// The original payment details needed to review and submit a replacement.
typedef ReplacementTarget = ({
  String walletId,
  String txId,
  Network network,
  int feeSat,
  int vsize,
});

extension ReplacementFeeFloor on ReplacementTarget {
  int feeFloorSatPerKwu(RelativeFee? minRelay) {
    final replacement = NetworkFeeRelayPolicy.minimumReplacementSatPerKwu(
      feeSat: feeSat,
      vsize: vsize,
    );
    final relay =
        minRelay?.satPerKwu ?? NetworkFeeRelayPolicy.minRelaySatPerKwu;
    return replacement >= relay ? replacement : relay;
  }

  RelativeFee prefilledFeeRate(RelativeFee? minRelay) {
    final floor = feeFloorSatPerKwu(minRelay);
    // Round up to a rate that survives display and parsing at two decimals.
    final cents = (floor * 2 + 4) ~/ 5;
    return RelativeFee((cents * 5 + 1) ~/ 2);
  }
}
