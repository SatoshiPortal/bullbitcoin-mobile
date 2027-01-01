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
  test('a Board shows the address its funding went to', () {
    final snapshot = ArkSnapshot(
      account: ArkAccountId(
        parent: Fingerprint('12345678'),
        network: BitcoinNetwork.regtest,
        serverIdentity: 'test-server',
      ),
      revision: 1,
      observedAt: DateTime.utc(2026, 11, 16),
      operations: [
        ArkOperation(
          id: 'board',
          kind: ArkOperationKind.board,
          status: ArkOperationStatus.succeeded,
          chainSource: Uri.parse('http://esplora.example'),
          configGeneration: 1,
          nativeReference: 'funding',
          boardFunding: ArkBoardFundingDetails(
            address: 'bcrt1pfunding',
            keypairIndex: 1,
            expiryHeight: 200,
          ),
        ),
      ],
      movements: [
        for (final txid in ['funding', 'another-phone', null])
          ArkMovement(
            id: '$txid',
            kind: ArkMovementKind.board,
            status: ArkMovementStatus.successful,
            amount: Sats.fromInt(59880),
            fee: Sats.fromInt(120),
            networkFee: Sats.fromInt(17),
            transactionId: txid,
          ),
      ],
    );
    final [mine, restored, unknown] = snapshot.shownMovements;
    expect(mine.receivedOn, ['bcrt1pfunding']);
    expect(mine.boardTotal, Sats.fromInt(60017));
    expect(mine.transactionId, 'funding');
    expect(restored.receivedOn, isEmpty);
    expect(unknown.receivedOn, isEmpty);
  });
  test('a pending Board says how many confirmations it has', () {
    ArkSnapshot snapshot({required int? confirmations, int? required = 6}) =>
        ArkSnapshot(
          account: ArkAccountId(
            parent: Fingerprint('12345678'),
            network: BitcoinNetwork.regtest,
            serverIdentity: 'test-server',
          ),
          revision: 1,
          observedAt: DateTime.utc(2026, 11, 16),
          serverInfo: ArkServerInfo(
            publicKey: 'test-server',
            minimumBoard: Sats.fromInt(20000),
            boardConfirmations: required,
          ),
          pendingBoards: [
            ArkPendingBoard(
              vtxoId: 'vtxo',
              fundingTxid: 'funding',
              amount: Sats.fromInt(1000),
              confirmations: confirmations,
            ),
          ],
          movements: [
            for (final (id, status) in [
              ('funding', ArkMovementStatus.pending),
              ('done', ArkMovementStatus.successful),
            ])
              ArkMovement(
                id: id,
                kind: ArkMovementKind.board,
                status: status,
                transactionId: id,
              ),
          ],
        );
    final [pending, done] = snapshot(confirmations: 2).shownMovements;
    expect(pending.confirmations, (current: 2, required: 6));
    expect(done.confirmations, isNull);
    expect(snapshot(confirmations: 9).shownMovements.first.confirmations, (
      current: 6,
      required: 6,
    ));
    for (final unknown in [
      snapshot(confirmations: null),
      snapshot(confirmations: 2, required: null),
      snapshot(confirmations: 0, required: 0),
    ]) {
      expect(unknown.shownMovements.first.confirmations, isNull);
    }
  });
  test('VTXOs exited together are one exit in the history', () {
    ArkMovement exit(String vtxo, ArkMovementStatus status) => ArkMovement(
      id: 'exit-$vtxo',
      kind: ArkMovementKind.exit,
      status: status,
      amount: Sats.fromInt(1000),
      createdAt: DateTime.utc(2026, 11, 16),
      completedAt: status == ArkMovementStatus.successful
          ? DateTime.utc(2026, 11, 17)
          : null,
      inputVtxoIds: [vtxo],
    );
    final snapshot = ArkSnapshot(
      account: ArkAccountId(
        parent: Fingerprint('12345678'),
        network: BitcoinNetwork.regtest,
        serverIdentity: 'test-server',
      ),
      revision: 1,
      observedAt: DateTime.utc(2026, 11, 18),
      operations: [
        ArkOperation(
          id: 'start',
          kind: ArkOperationKind.emergencyExit,
          status: ArkOperationStatus.succeeded,
          chainSource: Uri.parse('http://esplora.example'),
          configGeneration: 1,
          actualIds: const ['a', 'b', 'spent'],
        ),
      ],
      movements: [
        movement(kind: ArkMovementKind.payment),
        exit('a', ArkMovementStatus.successful),
        exit('b', ArkMovementStatus.pending),
        exit('spent', ArkMovementStatus.failed),
        exit('alone', ArkMovementStatus.successful),
      ],
    );
    final [payment, together, alone] = snapshot.shownMovements;
    expect(payment.id, 'm');
    expect(together.id, 'start');
    expect(together.amount, Sats.fromInt(2000));
    expect(together.inputVtxoIds, ['a', 'b', 'spent']);
    expect(together.status, ArkMovementStatus.pending);
    expect(together.completedAt, isNull);
    expect(alone.id, 'exit-alone');
  });
  test('a VTXO the server paid out is shown where it expired', () {
    final observedAt = DateTime.utc(2026, 11, 16, 12);
    ArkVtxo vtxo(String id, ArkExpiryPayout? payout, [Duration? ago]) =>
        ArkVtxo(
          id: id,
          amount: Sats.fromInt(1000),
          expiryHeight: 300,
          state: payout == null ? ArkVtxoState.spendable : ArkVtxoState.spent,
          payout: payout,
          payoutAt: ago == null ? null : observedAt.subtract(ago),
        );
    ArkMovement paid(String id, Duration ago) => ArkMovement(
      id: id,
      kind: ArkMovementKind.payment,
      status: ArkMovementStatus.successful,
      createdAt: observedAt.subtract(ago),
    );
    final snapshot = ArkSnapshot(
      account: ArkAccountId(
        parent: Fingerprint('12345678'),
        network: BitcoinNetwork.regtest,
        serverIdentity: 'test-server',
      ),
      revision: 1,
      observedAt: observedAt,
      tipHeight: 400,
      vtxos: [
        vtxo('held', null),
        vtxo('paid', ArkExpiryPayout.paid, const Duration(hours: 1)),
        vtxo('pending', ArkExpiryPayout.pending, const Duration(minutes: 10)),
        // Nothing dates this one yet: it is listed last.
        vtxo('none', ArkExpiryPayout.forfeited),
      ],
      movements: [
        paid('new', const Duration(minutes: 30)),
        paid('old', const Duration(hours: 2)),
      ],
    );
    final shown = snapshot.shownMovements;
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
    expect(payout.createdAt, observedAt.subtract(const Duration(hours: 1)));
    expect(shown.last.createdAt, isNull);
    expect(snapshot.movements.length, 2);
  });

  test('a payout is never shown before its VTXO was received', () {
    final received = DateTime.utc(2026, 11, 16, 12);
    final snapshot = ArkSnapshot(
      account: ArkAccountId(
        parent: Fingerprint('12345678'),
        network: BitcoinNetwork.regtest,
        serverIdentity: 'test-server',
      ),
      revision: 1,
      observedAt: received.add(const Duration(hours: 1)),
      vtxos: [
        ArkVtxo(
          id: 'quick',
          amount: Sats.fromInt(1000),
          expiryHeight: 300,
          state: ArkVtxoState.spent,
          payout: ArkExpiryPayout.paid,
          payoutAt: received.subtract(const Duration(minutes: 46)),
        ),
      ],
      movements: [
        ArkMovement(
          id: 'receipt',
          kind: ArkMovementKind.payment,
          status: ArkMovementStatus.successful,
          createdAt: received,
          outputVtxoIds: const ['quick'],
        ),
      ],
    );
    final [payout, receipt] = snapshot.shownMovements;
    expect(payout.kind, ArkMovementKind.expiryPayout);
    expect(payout.createdAt, received);
    expect(receipt.id, 'receipt');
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
