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

  RelativeFee prefilledFeeRate(RelativeFee? minRelay) => RelativeFee(
    NetworkFeeRelayPolicy.replacementPrefillSatPerKwu(
      feeSat: feeSat,
      vsize: vsize,
      relayFloorSatPerKwu: minRelay?.satPerKwu,
    ),
  );
}
