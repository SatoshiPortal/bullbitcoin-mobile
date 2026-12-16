import 'package:ark/ark.dart';
import 'package:primitives/primitives.dart' show Sats;

extension ArkOperationReviewAmounts on ArkQuote {
  bool get reviewNetIsCredit =>
      net != Sats.zero &&
      switch (kind) {
        ArkOperationKind.claim ||
        ArkOperationKind.emergencyExit ||
        ArkOperationKind.board => true,
        _ => false,
      };

  // An emergency exit's broadcast fee comes from its separate reserve.
  // Do not derive the combined fee from the gross and net of the claim.
  Sats get reviewTotalFee => Sats(fee.value + (claimFee?.value ?? BigInt.zero));
}
