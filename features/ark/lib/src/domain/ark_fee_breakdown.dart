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
