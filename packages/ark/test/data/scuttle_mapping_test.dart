import 'package:ark/ark.dart';
import 'package:ark/src/data/ark_native_session.dart';
import 'package:ark/src/data/ark_codec.dart';
import 'package:ark/src/data/scuttle_mapping.dart';
import 'package:ark/src/rust/api/payments.dart';
import 'package:ark/src/rust/api/wallet.dart';
import 'package:primitives/primitives.dart';
import 'package:test/test.dart';

ScuttleMovement _movement({
  int id = 1,
  String subsystem = 'bark.arkoor',
  String kind = 'send',
  ScuttleMovementStatus status = ScuttleMovementStatus.successful,
  int effective = -1000,
  int? intended,
  int fee = 3,
  int? completedAt,
  String? offboardTxid,
  String? sentTo,
  String? receivedOn,
  String? paymentHash,
  String? paymentPreimage,
  String? boardTxid,
  int? boardNetworkFee,
  List<String> inputs = const [],
  List<String> outputs = const [],
}) => ScuttleMovement(
  id: id,
  subsystem: subsystem,
  kind: kind,
  status: status,
  intendedSats: intended ?? effective,
  effectiveSats: effective,
  feeSats: BigInt.from(fee),
  createdAt: 1700000000,
  updatedAt: 1700000001,
  completedAt: completedAt,
  offboardTxid: offboardTxid,
  sentTo: sentTo,
  receivedOn: receivedOn,
  paymentHash: paymentHash,
  paymentPreimage: paymentPreimage,
  boardTxid: boardTxid,
  boardNetworkFeeSats: boardNetworkFee == null
      ? null
      : BigInt.from(boardNetworkFee),
  inputVtxoIds: inputs,
  outputVtxoIds: outputs,
);

ScuttleMovement _bitcoin(
  ScuttleMovementStatus status, {
  String kind = 'send_onchain',
}) => _movement(
  subsystem: 'bark.offboard',
  kind: kind,
  status: status,
  inputs: const ['a', 'b', 'made-on-the-way'],
);

ScuttleVtxo _vtxo(String id, ScuttleVtxoState state) => ScuttleVtxo(
  id: id,
  chainAnchor: '$id-anchor',
  amountSats: BigInt.from(1000),
  expiryHeight: 500,
  state: state,
  refreshMissed: false,
  exitWeightWu: BigInt.zero,
);

ArkVtxo _arkVtxo(String id) => ArkVtxo(
  id: id,
  amount: Sats.fromInt(1000),
  expiryHeight: 500,
  state: ArkVtxoState.spendable,
);

ScuttleFeeEstimate _estimate({
  int gross = 1010,
  int fee = 10,
  int net = 1000,
  List<String> ids = const ['a'],
}) => ScuttleFeeEstimate(
  grossSats: BigInt.from(gross),
  feeSats: BigInt.from(fee),
  netSats: BigInt.from(net),
  vtxoIds: ids,
);

Matcher _reason(ArkFailureReason reason) => throwsA(
  isA<ArkBoundaryException>().having(
    (e) => e.failure,
    'failure',
    isA<ArkValidationFailure>().having((f) => f.reason, 'reason', reason),
  ),
);

void main() {
  test(
    'an on-chain send keeps its outgoing principal and fee across settlement',
    () {
      for (final status in [
        ScuttleMovementStatus.pending,
        ScuttleMovementStatus.successful,
      ]) {
        final projected = projectScuttleMovement(
          _movement(
            subsystem: 'bark.offboard',
            kind: 'send_onchain',
            status: status,
            intended: -7000,
            effective: -7521,
            fee: 521,
            sentTo: 'bitcoin-recipient',
          ),
        );
        expect(projected.direction, ArkMovementDirection.outgoing);
        expect(projected.amount, Sats.fromInt(7000));
        expect(projected.fee, Sats.fromInt(521));
        final reread = movementFromJson(movementToJson(projected));
        expect(reread.sentTo, ['bitcoin-recipient']);
        expect(
          reread.pendingRecipientAmount,
          status == ScuttleMovementStatus.pending ? Sats.fromInt(7000) : null,
        );
      }
    },
  );

  test('a Lightning receive keeps its invoice, hash and preimage', () {
    final projected = projectScuttleMovement(
      _movement(
        subsystem: 'bark.lightning_receive',
        kind: 'receive',
        effective: 2000,
        fee: 0,
        receivedOn: 'lnbcrt20u1invoice',
        paymentHash: 'hash',
        paymentPreimage: 'preimage',
      ),
    );
    final reread = movementFromJson(movementToJson(projected));
    expect(reread.kind, ArkMovementKind.lightningReceive);
    expect(reread.receivedOn, ['lnbcrt20u1invoice']);
    expect((reread.paymentHash, reread.paymentPreimage), ('hash', 'preimage'));
  });

  test('signed effective amounts survive projection and persistence', () {
    for (final (subsystem, amount, expected) in [
      ('bark.arkoor', 1000, true),
      ('bark.arkoor', 0, false),
      ('bark.arkoor', -1000, false),
      ('bark.lightning_receive', 1000, true),
      ('bark.lightning_receive', 0, false),
      ('bark.lightning_receive', -1000, false),
    ]) {
      final projected = projectScuttleMovement(
        _movement(subsystem: subsystem, kind: 'receive', effective: amount),
      );
      expect(projected.direction, ArkMovementDirection.incoming);
      expect(projected.amount?.value, BigInt.from(amount.abs()));
      final encoded = movementToJson(projected);
      expect(encoded['positiveEffectiveAmount'], expected);
      expect(
        movementToJson(movementFromJson(encoded))['positiveEffectiveAmount'],
        expected,
      );
      encoded.remove('positiveEffectiveAmount');
      expect(
        movementToJson(movementFromJson(encoded))['positiveEffectiveAmount'],
        false,
      );
    }
    final outgoing = projectScuttleMovement(_movement(effective: -1000));
    expect(outgoing.direction, ArkMovementDirection.outgoing);
    expect(outgoing.amount?.value, BigInt.from(1000));
  });

  test('a movement names the VTXOs it consumed and gave', () {
    final payment = projectScuttleMovement(
      _movement(inputs: ['spent'], outputs: ['change']),
    );
    expect(payment.inputVtxoIds, ['spent']);
    expect(payment.outputVtxoIds, ['change']);
  });

  test('movement subsystems map like Bark', () {
    expect(scuttleMovementKind('bark.board'), ArkMovementKind.board);
    expect(scuttleMovementKind('bark.round'), ArkMovementKind.renewal);
    expect(scuttleMovementKind('bark.exit'), ArkMovementKind.exit);
    for (final name in [
      'bark.arkoor',
      'bark.offboard',
      'bark.lightning_send',
    ]) {
      expect(scuttleMovementKind(name), ArkMovementKind.payment);
    }
    expect(
      scuttleMovementKind('bark.lightning_receive'),
      ArkMovementKind.lightningReceive,
    );
    expect(scuttleMovementKind('other'), ArkMovementKind.unknown);
  });

  test('movement statuses fold canceled into failed', () {
    expect(
      scuttleMovementStatus(ScuttleMovementStatus.canceled),
      ArkMovementStatus.failed,
    );
    expect(
      scuttleMovementStatus(ScuttleMovementStatus.pending),
      ArkMovementStatus.pending,
    );
  });

  test('native payment direction survives projection and persistence', () {
    final incoming = projectScuttleMovement(
      _movement(kind: 'receive', effective: 1000),
    );
    expect(incoming.id, '1');
    expect(incoming.direction, ArkMovementDirection.incoming);
    expect(
      movementFromJson(movementToJson(incoming)).direction,
      ArkMovementDirection.incoming,
    );
    expect(
      projectScuttleMovement(_movement()).direction,
      ArkMovementDirection.outgoing,
    );
    expect(
      projectScuttleMovement(
        _movement(subsystem: 'bark.board', kind: 'board', effective: 1000),
      ).direction,
      ArkMovementDirection.unknown,
    );
    expect(
      projectScuttleMovement(
        _movement(
          subsystem: 'bark.lightning_receive',
          kind: 'receive',
          effective: 1000,
        ),
      ).direction,
      ArkMovementDirection.incoming,
    );
    final legacy = movementToJson(incoming)..remove('direction');
    expect(movementFromJson(legacy).direction, ArkMovementDirection.unknown);
  });

  test('only receive types of Ark and Lightning project as incoming', () {
    for (final (subsystem, kind) in [
      ('bark.board', 'board'),
      ('bark.round', 'refresh'),
      ('bark.exit', 'start'),
      ('bark.offboard', 'receive'),
      ('bark.lightning_send', 'receive'),
      ('bark.arkoor', 'send'),
      ('bark.lightning_receive', 'send'),
      ('unknown.subsystem', 'receive'),
    ]) {
      expect(
        projectScuttleMovement(
          _movement(subsystem: subsystem, kind: kind, effective: 1000),
        ).direction,
        isNot(ArkMovementDirection.incoming),
        reason: '$subsystem/$kind',
      );
    }
  });

  test('a movement projects absolute amounts and UTC seconds', () {
    final projected = projectScuttleMovement(
      _movement(completedAt: 1700000002),
    );
    expect(projected.id, '1');
    expect(projected.amount, Sats.fromInt(1000));
    expect(projected.fee, Sats.fromInt(3));
    expect(
      projected.createdAt,
      DateTime.fromMillisecondsSinceEpoch(1700000000000, isUtc: true),
    );
    expect(projected.completedAt?.millisecondsSinceEpoch, 1700000002000);
    expect(projectScuttleMovement(_movement()).completedAt, isNull);
  });

  test('offboard history keeps the confirmed Bitcoin transaction ID', () {
    final txid = 'ab' * 32;
    final movement = projectScuttleMovement(
      _movement(
        subsystem: 'bark.offboard',
        kind: 'send_onchain',
        offboardTxid: txid,
      ),
    );
    expect(movement.kind, ArkMovementKind.payment);
    expect(movement.transactionId, txid);
    expect(projectScuttleMovement(_movement()).transactionId, isNull);
  });

  test('a Board keeps its funding transaction and both fees', () {
    final movement = projectScuttleMovement(
      _movement(
        subsystem: 'bark.board',
        kind: 'board',
        effective: 59880,
        fee: 120,
        boardTxid: 'cd' * 32,
        boardNetworkFee: 17,
      ),
    );
    expect(movement.kind, ArkMovementKind.board);
    expect(movement.transactionId, 'cd' * 32);
    expect(movement.networkFee, Sats.fromInt(17));
    expect(movement.boardTotal, Sats.fromInt(60017));
    // The saved history keeps them.
    final saved = movementFromJson(movementToJson(movement));
    expect(saved.boardTotal, Sats.fromInt(60017));
    expect(saved.transactionId, 'cd' * 32);
    expect(projectScuttleMovement(_movement()).networkFee, isNull);
    expect(projectScuttleMovement(_movement()).boardTotal, isNull);
  });

  test('payment reconciliation never turns a failed movement into failed', () {
    expect(
      scuttlePaymentMovementOutcome(ScuttleMovementStatus.successful),
      ArkOperationStatus.succeeded,
    );
    expect(
      scuttlePaymentMovementOutcome(ScuttleMovementStatus.failed),
      ArkOperationStatus.outcomeUnknown,
    );
    expect(
      scuttlePaymentMovementOutcome(ScuttleMovementStatus.pending),
      ArkOperationStatus.pending,
    );
    expect(
      scuttleLightningSendOutcome(ScuttleLightningSendStatus.paid),
      ArkOperationStatus.succeeded,
    );
    expect(
      scuttleLightningSendOutcome(ScuttleLightningSendStatus.inProgress),
      ArkOperationStatus.pending,
    );
    expect(
      scuttleLightningSendOutcome(ScuttleLightningSendStatus.failed),
      ArkOperationStatus.failed,
    );
    expect(
      scuttleLightningSendOutcome(ScuttleLightningSendStatus.unknown),
      ArkOperationStatus.outcomeUnknown,
    );
  });

  test('references separate movement ids from payment hashes', () {
    expect(isScuttleMovementReference('42'), isTrue);
    expect(isScuttleMovementReference('ab' * 32), isFalse);
    expect(isScuttleMovementReference('1' * 64), isFalse);
  });

  group('payment request validation', () {
    final destination = ArkPaymentDestination(
      kind: ArkDestinationKind.bolt11,
      value: 'lnbcrt1',
    );
    final amount = Sats.fromInt(1000);

    test('accepts a valid option of the requested kind', () {
      final parsed = ScuttlePaymentRequest(
        amountSats: BigInt.from(1000),
        options: const [
          ScuttlePaymentOption(kind: ScuttlePaymentKind.bolt11, valid: true),
        ],
      );
      expect(
        validateScuttlePaymentRequest(destination, amount, parsed),
        ScuttlePaymentKind.bolt11,
      );
    });

    test('rejects another kind, a flagged option or another amount', () {
      for (final parsed in [
        const ScuttlePaymentRequest(
          options: [
            ScuttlePaymentOption(kind: ScuttlePaymentKind.ark, valid: true),
          ],
        ),
        const ScuttlePaymentRequest(
          options: [
            ScuttlePaymentOption(kind: ScuttlePaymentKind.bolt11, valid: false),
          ],
        ),
        ScuttlePaymentRequest(
          amountSats: BigInt.from(999),
          options: const [
            ScuttlePaymentOption(kind: ScuttlePaymentKind.bolt11, valid: true),
          ],
        ),
      ]) {
        expect(
          () => validateScuttlePaymentRequest(destination, amount, parsed),
          _reason(ArkFailureReason.validation),
        );
      }
    });
  });

  group('estimate validation', () {
    test('returns the spent VTXOs of an eligible estimate', () {
      expect(
        validateScuttleEstimate(
          estimate: _estimate(),
          tip: 100,
          vtxos: [_arkVtxo('a')],
          spendable: Sats.fromInt(5000),
        ),
        ['a'],
      );
    });

    test('rejects an ineligible, unknown or empty selection', () {
      for (final ids in [
        ['missing'],
        <String>[],
        ['a', 'a'],
      ]) {
        expect(
          () => validateScuttleEstimate(
            estimate: _estimate(ids: ids),
            tip: 100,
            vtxos: [_arkVtxo('a')],
            spendable: Sats.fromInt(5000),
          ),
          _reason(ArkFailureReason.invalidSelection),
        );
      }
      expect(
        () => validateScuttleEstimate(
          estimate: _estimate(),
          tip: 500,
          vtxos: [_arkVtxo('a')],
          spendable: Sats.fromInt(5000),
        ),
        _reason(ArkFailureReason.invalidSelection),
      );
    });

    test('an amount nothing can cover is insufficient funds', () {
      expect(
        () => validateScuttleEstimate(
          estimate: _estimate(ids: const []),
          tip: 100,
          vtxos: const [],
          spendable: Sats.fromInt(1009),
        ),
        throwsA(
          isA<ArkBoundaryException>().having(
            (e) => e.failure,
            'failure',
            isA<ArkInsufficientFundsFailure>(),
          ),
        ),
      );
    });

    test('a renewal must spend exactly the requested VTXOs', () {
      expect(
        () => validateScuttleEstimate(
          estimate: _estimate(ids: ['a', 'b']),
          tip: 100,
          vtxos: [_arkVtxo('a'), _arkVtxo('b')],
          spendable: Sats.fromInt(5000),
          renewalIds: ['a'],
        ),
        _reason(ArkFailureReason.invalidSelection),
      );
    });

    test('rejects a non-positive net and insufficient funds', () {
      expect(
        () => validateScuttleEstimate(
          estimate: _estimate(net: 0),
          tip: 100,
          vtxos: [_arkVtxo('a')],
          spendable: Sats.fromInt(5000),
        ),
        _reason(ArkFailureReason.validation),
      );
      expect(
        () => validateScuttleEstimate(
          estimate: _estimate(),
          tip: 100,
          vtxos: [_arkVtxo('a')],
          spendable: Sats.fromInt(1009),
        ),
        throwsA(
          isA<ArkBoundaryException>().having(
            (e) => e.failure,
            'failure',
            isA<ArkInsufficientFundsFailure>(),
          ),
        ),
      );
      expect(
        () => validateScuttleEstimate(
          estimate: _estimate(),
          tip: 100,
          vtxos: [_arkVtxo('a')],
          spendable: null,
        ),
        throwsA(isA<ArkBoundaryException>()),
      );
    });
  });

  test('dust is below 330 sats', () {
    expect(isScuttleDust(BigInt.from(329)), isTrue);
    expect(isScuttleDust(BigInt.from(330)), isFalse);
  });

  test('a refresh scheduled for later does not put its inputs in a round', () {
    ScuttleRoundState state(String input, {int? scheduledHeight}) =>
        ScuttleRoundState(
          id: 1,
          flow: ScuttleRoundFlow.delegatedPending,
          inputVtxoIds: [input],
          inputSats: BigInt.from(1000),
          pendingSats: BigInt.zero,
          scheduledHeight: scheduledHeight,
        );
    expect(
      scuttleRoundInputs([state('waiting', scheduledHeight: 900), state('in')]),
      {'in'},
    );
  });

  test('a renewal is due only once the time has come with none scheduled', () {
    ArkRenewalStatus status({
      required int blocksLeft,
      List<ScuttleRoundState> rounds = const [],
      ArkVtxoState state = ArkVtxoState.spendable,
    }) => scuttleRenewalStatus(
      [
        ArkVtxo(
          id: 'a',
          amount: Sats.fromInt(1000),
          expiryHeight: 1000 + blocksLeft,
          state: state,
        ),
      ],
      rounds,
      1000,
    );
    ScuttleRoundState round({int? scheduledHeight, String input = 'a'}) =>
        ScuttleRoundState(
          id: 1,
          flow: ScuttleRoundFlow.delegatedPending,
          scheduledHeight: scheduledHeight,
          inputVtxoIds: [input],
          inputSats: BigInt.from(1000),
          pendingSats: BigInt.from(1000),
        );

    expect(status(blocksLeft: 1007), ArkRenewalStatus.current);
    expect(status(blocksLeft: 144), ArkRenewalStatus.current);
    expect(status(blocksLeft: 143), ArkRenewalStatus.due);
    expect(
      status(blocksLeft: 143, rounds: [round(scheduledHeight: 999)]),
      ArkRenewalStatus.current,
      reason: 'the server renews it in one of its next rounds',
    );
    expect(
      status(
        blocksLeft: 143,
        rounds: [round(scheduledHeight: 999, input: 'b')],
      ),
      ArkRenewalStatus.due,
    );
    expect(
      status(blocksLeft: 143, rounds: [round()]),
      ArkRenewalStatus.delegated,
    );
    expect(
      status(blocksLeft: 143, state: ArkVtxoState.spent),
      ArkRenewalStatus.current,
    );
  });

  test('a VTXO counts as scheduled only while the server can still refresh '
      'it', () {
    List<String> scheduled({
      int? height = 900,
      ArkVtxoState other = ArkVtxoState.spendable,
      bool missed = false,
    }) => [
      for (final v in markScuttleScheduledRefreshes(
        [
          ArkVtxo(
            id: 'a',
            amount: Sats.fromInt(1000),
            expiryHeight: 1044,
            state: ArkVtxoState.spendable,
            refreshMissed: missed,
          ),
          ArkVtxo(
            id: 'b',
            amount: Sats.fromInt(1000),
            expiryHeight: 1044,
            state: other,
          ),
          ArkVtxo(
            id: 'c',
            amount: Sats.fromInt(1000),
            expiryHeight: 1044,
            state: ArkVtxoState.spendable,
          ),
        ],
        [
          ScuttleRoundState(
            id: 1,
            flow: ScuttleRoundFlow.delegatedPending,
            scheduledHeight: height,
            inputVtxoIds: ['a', 'b'],
            inputSats: BigInt.from(2000),
            pendingSats: BigInt.zero,
          ),
        ],
      ))
        if (v.refreshScheduled) v.id,
    ];

    expect(scheduled(), ['a', 'b']);
    expect(scheduled(height: null), ['a', 'b'], reason: 'the next round');
    expect(
      scheduled(other: ArkVtxoState.spent),
      isEmpty,
      reason: 'the server drops a refresh that lost an input',
    );
    expect(scheduled(missed: true), ['b']);
  });

  group('renewal reconciliation', () {
    final done = _movement(subsystem: 'bark.round', kind: 'refresh');
    ScuttleRoundState round(int id) => ScuttleRoundState(
      id: id,
      flow: ScuttleRoundFlow.ongoing,
      inputVtxoIds: const ['a'],
      inputSats: BigInt.from(1000),
      pendingSats: BigInt.from(990),
    );

    ArkOperationStatus? outcome({
      String? reference = '7',
      List<ScuttleRoundState> rounds = const [],
      ScuttleVtxoState state = ScuttleVtxoState.spent,
      List<ScuttleMovement>? history,
    }) => scuttleRenewalOutcome(
      reference: reference,
      actualIds: const ['a'],
      rounds: rounds,
      vtxos: [_vtxo('a', state)],
      history: history ?? [done],
    );

    test('succeeds once the round is gone, inputs are spent and recorded', () {
      expect(outcome(), ArkOperationStatus.succeeded);
    });

    test('is no proof while the round is pending or inputs are live', () {
      expect(outcome(rounds: [round(7)]), isNull);
      expect(outcome(state: ScuttleVtxoState.spendable), isNull);
      expect(outcome(history: []), isNull);
      expect(
        outcome(
          history: [
            _movement(
              subsystem: 'bark.round',
              kind: 'refresh',
              status: ScuttleMovementStatus.failed,
            ),
          ],
        ),
        isNull,
      );
    });

    test('fails once the library recorded its round as failed', () {
      ScuttleMovement refresh(
        ScuttleMovementStatus status, [
        List<String> inputs = const ['a', 'b'],
      ]) => _movement(
        subsystem: 'bark.round',
        kind: 'refresh',
        status: status,
        inputs: inputs,
      );
      final failed = refresh(ScuttleMovementStatus.failed);

      for (final state in [
        ScuttleVtxoState.spent,
        ScuttleVtxoState.spendable,
      ]) {
        expect(
          outcome(state: state, history: [failed]),
          ArkOperationStatus.failed,
        );
      }
      expect(
        outcome(
          history: [
            failed,
            refresh(ScuttleMovementStatus.successful, const ['c']),
          ],
        ),
        ArkOperationStatus.failed,
        reason: 'the success of another refresh is not its own',
      );
      expect(outcome(rounds: [round(7)], history: [failed]), isNull);
      expect(
        outcome(
          history: [failed, refresh(ScuttleMovementStatus.pending)],
          state: ScuttleVtxoState.spendable,
        ),
        isNull,
      );
    });

    test('needs a round id', () {
      expect(outcome(reference: null), isNull);
      expect(outcome(reference: 'x'), isNull);
    });
  });

  group('a payment without a stored reference', () {
    ArkOperationStatus? outcome(
      List<ScuttleMovement> history, [
      List<String> ids = const ['a', 'b'],
    ]) => scuttleUnreferencedPaymentOutcome(ids, history);

    test('is the payment that used its VTXOs', () {
      for (final kind in ['send', 'send_onchain']) {
        expect(
          outcome([_bitcoin(ScuttleMovementStatus.pending, kind: kind)]),
          ArkOperationStatus.pending,
        );
        expect(
          outcome([_bitcoin(ScuttleMovementStatus.successful, kind: kind)]),
          ArkOperationStatus.succeeded,
        );
      }
    });

    test('stays unknown when history does not prove it', () {
      expect(outcome([]), isNull);
      expect(outcome([_bitcoin(ScuttleMovementStatus.pending)], []), isNull);
      expect(
        outcome([_bitcoin(ScuttleMovementStatus.pending)], ['a', 'other']),
        isNull,
      );
      expect(
        outcome([_bitcoin(ScuttleMovementStatus.pending, kind: 'refresh')]),
        isNull,
      );
    });

    test('is never failed by an earlier payment that gave them back', () {
      final failed = _bitcoin(ScuttleMovementStatus.failed);
      expect(outcome([failed]), isNull);
      expect(
        outcome([failed, _bitcoin(ScuttleMovementStatus.pending)]),
        ArkOperationStatus.pending,
      );
    });
  });

  test('a Board under the minimum once its fee is taken is refused', () {
    ArkValidationFailure? check(int net, {int? minimum = 20000}) =>
        scuttleBoardBelowMinimum(
          net: BigInt.from(net),
          fee: BigInt.from(40),
          minimum: minimum == null ? null : BigInt.from(minimum),
        );
    expect(check(19960)?.reason, ArkFailureReason.belowMinimum);
    expect(check(19960)?.minimum, Sats.fromInt(20041));
    expect(check(20000), isNull);
    expect(check(19960, minimum: null), isNull);
  });
}
