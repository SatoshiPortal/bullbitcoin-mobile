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
  test('a VTXO the server paid out is shown where it expired', () {
    ArkVtxo vtxo(String id, int expiry, ArkExpiryPayout? payout) => ArkVtxo(
      id: id,
      amount: Sats.fromInt(1000),
      expiryHeight: expiry,
      state: payout == null ? ArkVtxoState.spendable : ArkVtxoState.spent,
      payout: payout,
    );
    final observedAt = DateTime.utc(2026, 11, 16, 12);
    ArkMovement paid(String id, Duration ago) => ArkMovement(
      id: id,
      kind: ArkMovementKind.payment,
      status: ArkMovementStatus.successful,
      createdAt: observedAt.subtract(ago),
    );
    ArkSnapshot observed(int? tipHeight) => ArkSnapshot(
      account: ArkAccountId(
        parent: Fingerprint('12345678'),
        network: BitcoinNetwork.regtest,
        serverIdentity: 'test-server',
      ),
      revision: 1,
      observedAt: observedAt,
      tipHeight: tipHeight,
      vtxos: [
        vtxo('held', 400, null),
        vtxo('paid', 294, ArkExpiryPayout.paid),
        vtxo('pending', 299, ArkExpiryPayout.pending),
        vtxo('none', 150, ArkExpiryPayout.forfeited),
      ],
      movements: [
        paid('new', const Duration(minutes: 30)),
        paid('old', const Duration(hours: 2)),
      ],
    );
    final shown = observed(300).shownMovements;
    expect(shown.map((m) => m.id), [
      'expiry-payout:pending',
      'new',
      'expiry-payout:paid',
      'old',
      'expiry-payout:none',
    ]);
    expect(shown.map((m) => m.status), [
      ArkMovementStatus.pending,
      ArkMovementStatus.successful,
      ArkMovementStatus.successful,
      ArkMovementStatus.successful,
      ArkMovementStatus.failed,
    ]);
    final payout = shown[2];
    expect(payout.kind, ArkMovementKind.expiryPayout);
    expect(payout.direction, ArkMovementDirection.outgoing);
    expect(payout.amount, Sats.fromInt(1000));
    expect(payout.inputVtxoIds, ['paid']);
    // Six blocks after its expiry, at ten minutes a block.
    expect(payout.createdAt, observedAt.subtract(const Duration(hours: 1)));
    // Without a chain tip nothing dates a payout: it is listed last.
    final undated = observed(null).shownMovements;
    expect(undated.map((m) => m.id).take(2), ['new', 'old']);
    expect(undated.skip(2).every((m) => m.createdAt == null), true);
    expect(observed(300).movements.length, 2);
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
