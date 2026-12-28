import 'package:ark/ark.dart';
import 'package:primitives/primitives.dart';
import 'package:test/test.dart';

ArkMovement movement({
  ArkMovementKind kind = ArkMovementKind.board,
  ArkMovementStatus status = ArkMovementStatus.failed,
  Sats? amount,
}) => ArkMovement(id: 'm', kind: kind, status: status, amount: amount);

void main() {
  test('a Board left before its funding was signed is not shown', () {
    ArkVtxo vtxo(String id, ArkVtxoState state) => ArkVtxo(
      id: id,
      amount: Sats.fromInt(1000),
      expiryHeight: 200,
      state: state,
    );
    ArkMovement made(String id, ArkMovementKind kind) => ArkMovement(
      id: id,
      kind: kind,
      status: ArkMovementStatus.pending,
      inputVtxoIds: const [],
      outputVtxoIds: [id],
    );
    final snapshot = ArkSnapshot(
      account: ArkAccountId(
        parent: Fingerprint('12345678'),
        network: BitcoinNetwork.regtest,
        serverIdentity: 'test-server',
      ),
      revision: 1,
      observedAt: DateTime.utc(2026, 11, 16),
      vtxos: [
        vtxo('left', ArkVtxoState.abandonedBoard),
        vtxo('funded', ArkVtxoState.locked),
      ],
      movements: [
        made('left', ArkMovementKind.board),
        made('funded', ArkMovementKind.board),
        made('other', ArkMovementKind.payment),
      ],
    );
    expect(snapshot.shownMovements.map((m) => m.id), ['funded', 'other']);
  });
  test('a failed Board that moved nothing is unfunded', () {
    expect(movement(amount: Sats.zero).isUnfundedBoard, true);
  });

  test('a Board whose amount reached Ark is never unfunded', () {
    expect(movement(amount: Sats.fromInt(19670)).isUnfundedBoard, false);
  });

  test('an unknown amount is never assumed to be zero', () {
    expect(movement().isUnfundedBoard, false);
  });

  test('only a failed Board can be unfunded', () {
    for (final status in ArkMovementStatus.values) {
      if (status == ArkMovementStatus.failed) continue;
      expect(
        movement(status: status, amount: Sats.zero).isUnfundedBoard,
        false,
        reason: status.name,
      );
    }
    for (final kind in ArkMovementKind.values) {
      if (kind == ArkMovementKind.board) continue;
      expect(
        movement(kind: kind, amount: Sats.zero).isUnfundedBoard,
        false,
        reason: kind.name,
      );
    }
  });
}
