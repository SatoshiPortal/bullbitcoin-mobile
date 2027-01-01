import 'package:ark/ark.dart';

/// Native movements that count as a received payment: successful, incoming,
/// and classified by subsystem and type as an Ark or Lightning receive. Board,
/// renewal, exit and outgoing movements never qualify. Direction does not
/// identify a sender, so a self-send is announced like any other reception.
bool isIncomingPayment(ArkMovement movement) =>
    movement.status == ArkMovementStatus.successful &&
    movement.direction == ArkMovementDirection.incoming &&
    movement.positiveEffectiveAmount &&
    movement.amount != null &&
    movement.amount?.value != BigInt.zero &&
    (movement.kind == ArkMovementKind.payment ||
        movement.kind == ArkMovementKind.lightningReceive);

/// The payment [destination] is waiting for, among what arrived since [seen]. A Lightning movement does not name its invoice, so the amount tells it from another one's.
ArkMovement? arkPaymentFor(
  ArkReceiveDestination destination,
  List<ArkMovement> movements, {
  required Set<String> seen,
}) {
  final invoice = destination.kind == ArkDestinationKind.bolt11;
  for (final movement in movements) {
    if (!isIncomingPayment(movement) || seen.contains(movement.id)) continue;
    if (invoice
        ? movement.kind == ArkMovementKind.lightningReceive &&
              movement.amount == destination.net
        : movement.kind == ArkMovementKind.payment) {
      return movement;
    }
  }
  return null;
}
