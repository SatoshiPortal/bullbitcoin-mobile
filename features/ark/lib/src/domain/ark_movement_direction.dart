import 'package:ark/ark.dart';

extension ArkMovementDisplayDirection on ArkMovement {
  ArkMovementDirection get displayDirection => switch (direction) {
    ArkMovementDirection.unknown => switch (kind) {
      ArkMovementKind.board ||
      ArkMovementKind.lightningReceive => ArkMovementDirection.incoming,
      ArkMovementKind.exit => ArkMovementDirection.outgoing,
      ArkMovementKind.payment when sentTo.isNotEmpty =>
        ArkMovementDirection.outgoing,
      _ => ArkMovementDirection.unknown,
    },
    _ => direction,
  };
}
