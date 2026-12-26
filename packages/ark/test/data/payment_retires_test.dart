import 'package:ark/ark.dart';
import 'package:ark/src/data/ark_codec.dart';
import 'package:primitives/primitives.dart';
import 'package:test/test.dart';

void main() {
  const input = 'input:0', htlc = 'htlc:0', change = 'change:0';
  ArkVtxo vtxo(String id, ArkVtxoState state) => ArkVtxo(
    id: id,
    amount: Sats.fromInt(10000),
    expiryHeight: 1000,
    state: state,
  );
  bool retires(
    ArkMovementStatus status, {
    ArkVtxoState inputState = ArkVtxoState.spent,
    ArkVtxoState? htlcState = ArkVtxoState.locked,
    ArkVtxoState? changeState = ArkVtxoState.spendable,
  }) => paymentRetires(
    ArkMovement(
      id: '1',
      kind: ArkMovementKind.payment,
      status: status,
      inputVtxoIds: const [input, htlc],
      outputVtxoIds: const [change],
    ),
    input,
    [
      vtxo(input, inputState),
      if (htlcState != null) vtxo(htlc, htlcState),
      if (changeState != null) vtxo(change, changeState),
    ],
  );

  test('a payment in flight accounts for its input', () {
    expect(retires(ArkMovementStatus.pending), isTrue);
  });

  test('not while its amount, its change or the spend is missing', () {
    expect(retires(ArkMovementStatus.pending, htlcState: null), isFalse);
    expect(
      retires(ArkMovementStatus.pending, htlcState: ArkVtxoState.spent),
      isFalse,
    );
    expect(retires(ArkMovementStatus.pending, changeState: null), isFalse);
    expect(
      retires(ArkMovementStatus.pending, inputState: ArkVtxoState.locked),
      isFalse,
    );
  });

  test('a finished payment accounts for its input after its change moved', () {
    for (final state in [
      ArkVtxoState.spendable,
      ArkVtxoState.locked,
      ArkVtxoState.spent,
    ]) {
      expect(retires(ArkMovementStatus.successful, changeState: state), isTrue);
    }
    expect(retires(ArkMovementStatus.successful, changeState: null), isFalse);
    expect(
      retires(ArkMovementStatus.successful, changeState: ArkVtxoState.unknown),
      isFalse,
    );
  });

  test('a failed payment is left to its own rule', () {
    expect(retires(ArkMovementStatus.failed), isFalse);
  });
}
