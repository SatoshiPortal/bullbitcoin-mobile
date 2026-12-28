import 'package:ark/ark.dart';
import 'package:bull_ark/src/domain/ark_expiry_warning.dart';
import 'package:bull_ark/src/domain/ark_failure.dart';
import 'package:bull_ark/src/domain/repositories/ark_reminder_repository.dart';
import 'package:bull_ark/src/domain/usecases/update_ark_expiry_warning_usecase.dart';
import 'package:primitives/primitives.dart';
import 'package:test/test.dart';

import 'ark_operations_test.dart' show account;

final class Reminders implements ArkReminderRepository {
  final calls =
      <
        ({
          ArkAccountId account,
          ArkExpiryWarning? warning,
          bool empty,
          int revision,
          ArkReminderPolicyEvidence? evidence,
        })
      >[];
  @override
  Future<Result<void, ArkFailure>> reconcile({
    required ArkAccountId account,
    required ArkExpiryWarning? warning,
    required bool authoritativeEmpty,
    required int revision,
    required int tipHeight,
    ArkReminderPolicyEvidence? policyEvidence,
  }) async {
    calls.add((
      account: account,
      warning: warning,
      empty: authoritativeEmpty,
      revision: revision,
      evidence: policyEvidence,
    ));
    return const Ok(null);
  }
}

ArkVtxo vtxo(
  String id,
  int expiry, {
  bool delegated = false,
  bool scheduled = false,
  ArkVtxoState state = ArkVtxoState.spendable,
}) => ArkVtxo(
  id: id,
  amount: Sats.fromInt(1000),
  expiryHeight: expiry,
  state: state,
  pendingRound: delegated,
  refreshScheduled: scheduled,
);
ArkSnapshot observed({
  bool stale = false,
  int? tip = 100,
  int revision = 5,
  ArkAccountId? owner,
  List<ArkMovement> movements = const [],
  List<ArkVtxo> vtxos = const [],
  List<ArkPendingBoard> boards = const [],
  List<ArkOperation> operations = const [],
  ArkRenewalStatus renewal = ArkRenewalStatus.current,
  ArkObligationStatus obligations = ArkObligationStatus.present,
  ArkRecoveryStatus recovery = ArkRecoveryStatus.complete,
}) => ArkSnapshot(
  account: owner ?? account(),
  revision: revision,
  observedAt: DateTime.utc(2026, 11, 16),
  tipHeight: tip,
  stale: stale,
  vtxoCompleteness: ArkSectionCompleteness.complete,
  vtxos: vtxos,
  movements: movements,
  pendingBoards: boards,
  operations: operations,
  renewal: renewal,
  obligations: obligations,
  recovery: recovery,
);

void main() {
  test('a VTXO that was spent, exited or paid out raises no alarm later', () {
    final vtxos = [
      vtxo('paid', 200, state: ArkVtxoState.spent),
      vtxo('exited', 200, state: ArkVtxoState.exited),
      vtxo('unknown', 300, state: ArkVtxoState.unknown),
    ];
    final warning = ArkExpiryWarning.fromSnapshot(observed(vtxos: vtxos));
    expect(warning?.retiredKeys, {'vtxo:paid', 'vtxo:exited'});
    expect(warning?.expiries, {'vtxo:unknown': 300});

    final old = ArkExpiryWarning.fromSnapshot(
      observed(vtxos: vtxos, stale: true),
    );
    expect(old?.retiredKeys, isEmpty);
  });
  test('abandoned board presence cannot prove linked retirement', () {
    final abandoned = ArkVtxo(
      id: 'old',
      amount: Sats.fromInt(1000),
      expiryHeight: 200,
      state: ArkVtxoState.abandonedBoard,
    );
    final warning = ArkExpiryWarning.fromSnapshot(
      observed(
        vtxos: [abandoned, vtxo('replacement', 500)],
        movements: [
          ArkMovement(
            id: 'renewal',
            kind: ArkMovementKind.renewal,
            status: ArkMovementStatus.successful,
            inputVtxoIds: ['old'],
            outputVtxoIds: ['replacement'],
          ),
        ],
      ),
    );
    expect(warning?.expiries, {'vtxo:replacement': 500});
    expect(warning?.retiredKeys, isNot(contains('vtxo:old')));
  });

  test(
    'abandoned board creates no deadline and is not empty evidence',
    () async {
      final abandoned = ArkVtxo(
        id: 'abandoned',
        amount: Sats.fromInt(1000),
        expiryHeight: 200,
        state: ArkVtxoState.abandonedBoard,
      );
      final snapshot = observed(vtxos: [abandoned]);
      expect(ArkExpiryWarning.fromSnapshot(snapshot), isNull);
      final repository = Reminders();
      expect(
        await UpdateArkExpiryWarningUsecase(repository).execute(snapshot),
        isA<Ok>(),
      );
      expect(repository.calls.single.warning, isNull);
      expect(repository.calls.single.empty, isFalse);
      expect(
        repository.calls.single.evidence?.vtxoKeys,
        isNot(contains('vtxo:abandoned')),
      );
    },
  );

  test(
    'earliest expiry schedules a24h margin from observed height and time',
    () {
      final warning = ArkExpiryWarning.fromSnapshot(
        observed(vtxos: [vtxo('later', 900), vtxo('first', 388)]),
      );
      expect(warning?.notifyAt, DateTime.utc(2026, 11, 17));
      expect(warning?.expiries, {'vtxo:later': 900, 'vtxo:first': 388});
    },
  );
  test('only a VTXO without a scheduled refresh is warned about', () {
    final warning = ArkExpiryWarning.fromSnapshot(
      observed(vtxos: [vtxo('booked', 300, scheduled: true), vtxo('not', 388)]),
    );
    expect(warning?.expiries, {'vtxo:not': 388});
    expect(warning?.retiredKeys, {'vtxo:booked'});
    expect(warning?.notifyAt, DateTime.utc(2026, 11, 17));
  });
  test('a scheduled refresh read from an old observation retires nothing', () {
    final warning = ArkExpiryWarning.fromSnapshot(
      observed(stale: true, vtxos: [vtxo('booked', 300, scheduled: true)]),
    );
    expect(warning, isNull);
  });
  test('unknown height never fabricates a schedule', () {
    expect(
      ArkExpiryWarning.fromSnapshot(
        observed(tip: null, vtxos: [vtxo('id', 200)]),
      ),
      isNull,
    );
  });
  test(
    'known expiry is admitted despite unrelated stale observation',
    () async {
      final repository = Reminders();
      await UpdateArkExpiryWarningUsecase(repository)
          .execute(observed(stale: true, vtxos: [vtxo('known', 200)]));
      expect(repository.calls.single.warning?.expiries, {'vtxo:known': 200});
      expect(repository.calls.single.empty, false);
    },
  );
  test(
    'known expiry is admitted from incomplete inventory without cancellation',
    () async {
      final repository = Reminders();
      await UpdateArkExpiryWarningUsecase(repository).execute(
        ArkSnapshot(
          account: account(),
          revision: 6,
          observedAt: DateTime.utc(2026, 11, 16),
          tipHeight: 100,
          stale: true,
          vtxoCompleteness: ArkSectionCompleteness.incomplete,
          vtxos: [vtxo('known', 200)],
        ),
      );
      expect(repository.calls.single.warning?.expiries, {'vtxo:known': 200});
      expect(repository.calls.single.empty, false);
    },
  );
  test('unknown board expiry cannot suppress another known expiry', () {
    final warning = ArkExpiryWarning.fromSnapshot(
      observed(
        vtxos: [vtxo('known', 200)],
        boards: [
          ArkPendingBoard(
            vtxoId: 'unknown',
            fundingTxid: 'tx',
            amount: Sats.fromInt(1),
          ),
        ],
      ),
    );
    expect(warning?.expiries, {'vtxo:known': 200});
  });
  test('unknown board operation cannot suppress another known expiry', () {
    final warning = ArkExpiryWarning.fromSnapshot(
      observed(
        vtxos: [vtxo('known', 200)],
        operations: [
          ArkOperation(
            id: 'unknown',
            kind: ArkOperationKind.board,
            status: ArkOperationStatus.outcomeUnknown,
            chainSource: Uri.parse('https://example.com'),
            configGeneration: 1,
          ),
        ],
      ),
    );
    expect(warning?.expiries, {'vtxo:known': 200});
  });
  test('delegated renewal retains old input expiry and warning', () async {
    final repository = Reminders();
    final usecase = UpdateArkExpiryWarningUsecase(repository);
    await usecase.execute(
      observed(
        vtxos: [vtxo('old', 200, delegated: true)],
        renewal: ArkRenewalStatus.delegated,
      ),
    );
    expect(repository.calls.single.warning?.expiries, {'vtxo:old': 200});
    expect(repository.calls.single.empty, false);
  });
  test('empty stale/unknown/delegated observations cannot cancel', () async {
    final repository = Reminders();
    final usecase = UpdateArkExpiryWarningUsecase(repository);
    for (final state in [
      observed(stale: true),
      observed(tip: null),
      observed(recovery: ArkRecoveryStatus.unknown),
      observed(
        renewal: ArkRenewalStatus.delegated,
        obligations: ArkObligationStatus.none,
      ),
    ]) {
      await usecase.execute(state);
    }
    expect(repository.calls, hasLength(3));
    expect(repository.calls.every((c) => !c.empty && c.warning == null), true);
  });
  test(
    'positive raw empty VTXOs permits VTXO cancel despite pending board',
    () async {
      final repository = Reminders();
      await UpdateArkExpiryWarningUsecase(repository).execute(
        observed(
          obligations: ArkObligationStatus.none,
          boards: [
            ArkPendingBoard(
              vtxoId: 'pending',
              fundingTxid: 'tx',
              amount: Sats.fromInt(1),
            ),
          ],
        ),
      );
      expect(repository.calls.single.empty, true);
      expect(repository.calls.single.warning, isNull);
    },
  );
  test(
    'positive raw empty VTXOs permits VTXO cancel despite funding obligation',
    () async {
      final repository = Reminders();
      await UpdateArkExpiryWarningUsecase(repository).execute(
        observed(
          obligations: ArkObligationStatus.none,
          operations: [
            ArkOperation(
              id: 'unknown',
              kind: ArkOperationKind.board,
              status: ArkOperationStatus.outcomeUnknown,
              chainSource: Uri.parse('https://example.com'),
              configGeneration: 1,
            ),
          ],
        ),
      );
      expect(repository.calls.single.empty, true);
      expect(repository.calls.single.warning, isNull);
    },
  );
  test(
    'only fresh completed empty inventory authorizes cancellation',
    () async {
      final repository = Reminders();
      await UpdateArkExpiryWarningUsecase(repository)
          .execute(observed(obligations: ArkObligationStatus.none));
      expect(repository.calls.single.empty, true);
      expect(repository.calls.single.warning, isNull);
    },
  );
  test('same VTXOs do not become replacement when observation time moves', () {
    final first = ArkExpiryWarning.fromSnapshot(
      observed(vtxos: [vtxo('old', 200)]),
    );
    final next = ArkExpiryWarning.fromSnapshot(
      observed(tip: 110, vtxos: [vtxo('old', 200)]),
    );
    if (first == null || next == null) {
      fail('Expected complete warning evidence');
    }
    expect(first.sameInputs(next), true);
  });
  test('unconfirmed board expiry does not create a warning', () {
    final warning = ArkExpiryWarning.fromSnapshot(
      observed(
        boards: [
          ArkPendingBoard(
            vtxoId: 'board-1',
            fundingTxid: 'public-txid',
            amount: Sats.fromInt(5000),
            expiryHeight: 110,
          ),
        ],
      ),
    );
    expect(warning, isNull);
  });
  test('prepared funding expiry does not create a warning', () {
    final warning = ArkExpiryWarning.fromSnapshot(
      observed(
        operations: [
          ArkOperation(
            id: 'funding-1',
            kind: ArkOperationKind.board,
            status: ArkOperationStatus.prepared,
            boardFunding: ArkBoardFundingDetails(
              address: 'public-funding-address',
              keypairIndex: 1,
              expiryHeight: 110,
            ),
            chainSource: Uri.parse('https://example.com'),
            configGeneration: 1,
          ),
        ],
      ),
    );
    expect(warning, isNull);
  });
}
