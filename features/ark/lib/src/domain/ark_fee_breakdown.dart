import 'package:ark/ark.dart';
import 'package:primitives/primitives.dart';

enum ArkFeeKind { network, boarding, transaction }

typedef ArkFeeComponent = ({ArkFeeKind kind, Sats amount});

final class ArkFeeBreakdown {
  final List<ArkFeeComponent> components;

  ArkFeeBreakdown(List<ArkFeeComponent> components)
    : components = List.unmodifiable(
        components.where((component) => component.amount.value > BigInt.zero),
      );

  /// A unilateral exit's mining fees are not recorded on its movement.
  static ArkFeeBreakdown? forMovement(
    ArkMovement movement, {
    required bool incoming,
  }) {
    final fee = movement.fee;
    if (movement.kind == ArkMovementKind.board) {
      if (movement.isUnfundedBoard || fee == null) return null;
      final breakdown = ArkFeeBreakdown([
        if (movement.networkFee case final network?)
          (kind: ArkFeeKind.network, amount: network),
        (kind: ArkFeeKind.boarding, amount: fee),
      ]);
      return breakdown.components.isEmpty ? null : breakdown;
    }
    if (incoming ||
        movement.kind == ArkMovementKind.exit ||
        fee == null ||
        fee.value == BigInt.zero) {
      return null;
    }
    return ArkFeeBreakdown([(kind: ArkFeeKind.transaction, amount: fee)]);
  }

  Sats get total => Sats(
    components.fold(BigInt.zero, (sum, line) => sum + line.amount.value),
  );
}
