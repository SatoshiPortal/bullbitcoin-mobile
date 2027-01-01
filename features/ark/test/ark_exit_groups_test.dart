import 'package:ark/ark.dart';
import 'package:bull_ark/src/domain/ark_exit_groups.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';

import 'ark_operations_test.dart' show account;

void main() {
  ArkExit exit(String id, ArkExitStatus status, int sats, {int? claimable}) =>
      ArkExit(
        id: id,
        amount: Sats.fromInt(sats),
        status: status,
        claimableHeight: claimable,
        transactions: [
          ArkExitTransaction(
            txid: 'tx-$id',
            status: claimable == null
                ? ArkExitTransactionStatus.waiting
                : ArkExitTransactionStatus.confirmed,
          ),
        ],
      );

  ArkExitGroup group(List<ArkExit> exits) => arkExitGroups(
    ArkSnapshot(
      account: account(),
      revision: 1,
      observedAt: DateTime.utc(2026),
      exitDetails: exits,
      operations: [
        ArkOperation(
          id: 'start',
          kind: ArkOperationKind.emergencyExit,
          status: ArkOperationStatus.pending,
          chainSource: Uri.parse('http://localhost:3000'),
          configGeneration: 1,
          actualIds: [for (final e in exits) e.id],
        ),
      ],
    ),
  ).single;

  test('a VTXO spent before its exit completed no longer counts', () {
    final (exit: together, :vtxos) = group([
      exit('a', ArkExitStatus.pending, 1000, claimable: 300),
      exit('spent', ArkExitStatus.failed, 500),
      exit('b', ArkExitStatus.claimable, 2000, claimable: 310),
    ]);
    expect(together.id, 'start');
    expect(together.amount, Sats.fromInt(3000));
    expect(together.status, ArkExitStatus.pending);
    expect(together.claimableHeight, 310);
    expect(together.transactions.map((t) => t.txid), ['tx-a', 'tx-b']);
    expect(vtxos.map((v) => v.id), ['a', 'b']);
  });

  test('an exit with every VTXO spent keeps its amount and fails', () {
    final (exit: together, :vtxos) = group([
      exit('a', ArkExitStatus.failed, 1000),
      exit('b', ArkExitStatus.failed, 2000),
    ]);
    expect(together.status, ArkExitStatus.failed);
    expect(together.amount, Sats.fromInt(3000));
    expect(vtxos, hasLength(2));
  });

  test('an exit is canceled only when payments spent every VTXO', () {
    ArkMovement movement(ArkMovementStatus status) => ArkMovement(
      id: 'exit',
      kind: ArkMovementKind.exit,
      status: status,
      inputVtxoIds: const ['a', 'b'],
    );
    ArkSnapshot snapshot(List<ArkExit> exits) => ArkSnapshot(
      account: account(),
      revision: 1,
      observedAt: DateTime.utc(2026),
      exitDetails: exits,
    );
    final spent = snapshot([
      exit('a', ArkExitStatus.canceled, 1000),
      exit('b', ArkExitStatus.canceled, 2000),
    ]);
    expect(arkExitCanceled(spent, movement(ArkMovementStatus.failed)), isTrue);
    expect(
      arkExitCanceled(spent, movement(ArkMovementStatus.successful)),
      isFalse,
    );
    expect(
      arkExitCanceled(
        snapshot([
          exit('a', ArkExitStatus.canceled, 1000),
          exit('b', ArkExitStatus.failed, 2000),
        ]),
        movement(ArkMovementStatus.failed),
      ),
      isFalse,
    );
    expect(
      arkExitCanceled(snapshot([]), movement(ArkMovementStatus.failed)),
      isFalse,
    );
  });
}
