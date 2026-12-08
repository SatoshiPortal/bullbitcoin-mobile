import 'dart:async';

import 'package:exchange/exchange.dart';
import 'package:exchange/steps.dart';
import 'package:test/test.dart';
import 'package:primitives/primitives.dart';

typedef _S = ServerConfirmState<String, String>;
typedef _E = ServerConfirmEvent<String, String>;
typedef _Next = StepNext<_S, ServerConfirmEffect<String>>;

const _policy = ServerConfirmPolicy(writeKind: FinancialWriteKind.orderConfirm);

const _t = 'o1';
const _c = 'confirmed o1';
const _refusal = ExchangeRefusal(apiCode: 'ORDER_EXPIRED');
const _busy = WriteGateBusy(FinancialWriteKind.payin);

const _confirming = ConfirmConfirming<String, String>(_t, 1);
const _gateRefused = ConfirmWriteRefused<String, String>(_t, 1, _busy);
const _confirmed = ConfirmConfirmed<String, String>(_c);
const _failed = ConfirmFailed<String, String>(
  _t,
  1,
  WriteProblemRefused(_refusal),
);
const _verifying = ConfirmVerifying<String, String>(_t, 1);
const _unverified = ConfirmUnverified<String, String>(
  _t,
  1,
  ReadProblemUnreachable(isNetwork: false),
);
const _ended = ConfirmSessionEnded<String, String>();
const _left = ConfirmLeft<String, String>();

const _states = <_S>[
  _confirming,
  _gateRefused,
  _confirmed,
  _failed,
  _verifying,
  _unverified,
  _ended,
  _left,
];

final _events = <_E>[
  const ConfirmAnswered(1, Ok(_c)), // 0
  const ConfirmAnswered(1, Err(ExchangeWriteRefusedFailure(_refusal))), // 1
  const ConfirmAnswered(
    1,
    Err(ExchangeWriteNotSentFailure(ExchangeNotSentReason.signedOut)),
  ), // 2
  const ConfirmAnswered(
    1,
    Err(ExchangeWriteOutcomeUnknownFailure('timeout')),
  ), // 3
  const ConfirmAnswered(
    1,
    Err(ExchangeSessionRejectedFailure(ExchangeSessionRejection.server)),
  ), // 4
  const ConfirmAnswered(1, Err(ExchangeWriteBusyFailure(_busy))), // 5
  const ConfirmAnswered(2, Ok(_c)), // 6
  const ConfirmVerified(1, ConfirmSeenApplied(_c)), // 7
  const ConfirmVerified(1, ConfirmSeenNotApplied()), // 8
  const ConfirmVerified(
    1,
    ConfirmCheckFailed(ReadProblemUnreachable(isNetwork: false)),
  ), // 9
  const ConfirmVerified(1, ConfirmCheckSessionRejected()), // 10
  const ConfirmVerified(2, ConfirmSeenApplied(_c)), // 11
  const ConfirmCommitPressed(), // 12
  const ConfirmRetryPressed(), // 13
  const ConfirmBackPressed(), // 14
];

const _toVerifying = _Next(_verifying, [ConfirmVerify(_t, 1)]);
const _toSecondSend = _Next(ConfirmConfirming(_t, 2), [ConfirmSend(_t, 2)]);

/// The transitions; every (state, event) pair not listed is a stay.
final _table = <_S, Map<int, _Next>>{
  _confirming: {
    0: const _Next(_confirmed),
    1: const _Next(_failed),
    2: const _Next(
      ConfirmFailed(
        _t,
        1,
        WriteProblemNotSent(ExchangeNotSentReason.signedOut),
      ),
    ),
    3: _toVerifying,
    4: const _Next(_ended),
    5: const _Next(_gateRefused),
  },
  _gateRefused: {13: _toSecondSend, 14: const _Next(_left)},
  _confirmed: {},
  _failed: {12: _toSecondSend, 14: const _Next(_left)},
  _verifying: {
    7: const _Next(_confirmed),
    8: const _Next(ConfirmFailed(_t, 1, WriteProblemNotApplied())),
    9: const _Next(_unverified),
    10: const _Next(_ended),
  },
  _unverified: {13: _toVerifying, 14: const _Next(_left)},
  _ended: {},
  _left: {},
};

void main() {
  test('the table has a row for every state', () {
    expect(_table.keys, _states);
  });

  for (final state in _states) {
    for (final (index, event) in _events.indexed) {
      test('$state + ${event.runtimeType} #$index', () {
        final next = state.next(event);
        final expected = _table[state]![index];
        if (expected == null) {
          expect(identical(next.state, state), isTrue, reason: '$next');
          expect(next.effects, isEmpty);
        } else {
          expect(next, expected);
        }
      });
    }
  }

  group('start', () {
    test('the write is sent', () {
      expect(
        serverConfirmStart<String, String>(_t),
        const _Next(_confirming, [ConfirmSend(_t, 1)]),
      );
    });
  });

  test('the confirmed value is a server-confirmed commit', () {
    expect(_confirmed.committed, const ServerConfirmed(_c));
  });

  test('every state is reachable from the start', () {
    final reached = <Type>{};
    final seen = <_S>{};
    var frontier = <_S>[serverConfirmStart<String, String>(_t).state];
    seen.addAll(frontier);
    for (final state in frontier) {
      reached.add(state.runtimeType);
    }
    final events = [
      ..._events,
      const ConfirmAnswered<String, String>(
        2,
        Err(ExchangeWriteBusyFailure(_busy)),
      ),
    ];
    while (frontier.isNotEmpty) {
      final next = <_S>[];
      for (final state in frontier) {
        for (final event in events) {
          final target = state.next(event).state;
          reached.add(target.runtimeType);
          if (seen.add(target)) next.add(target);
        }
      }
      frontier = next;
    }
    expect(reached, {for (final state in _states) state.runtimeType});
  });

  group('runServerConfirm', () {
    const session = ExchangeSession(
      environment: ExchangeEnvironment.testnet,
      epoch: 4,
      sessionId: 'z',
    );

    test('sends through the gate with the policy kind', () async {
      final gate = ExchangeWriteGate();
      FinancialWriteKind? seen;
      final answered = await runServerConfirm<String, String>(
        gate: gate,
        session: session,
        policy: _policy,
        effect: const ConfirmSend(_t, 2),
        confirm: (target) async {
          seen = gate.inFlight(ExchangeEnvironment.testnet);
          return Ok('confirmed $target');
        },
      );
      expect(seen, FinancialWriteKind.orderConfirm);
      expect(
        (const ConfirmConfirming<String, String>(_t, 2)).next(answered),
        const _Next(_confirmed),
      );
    });

    test('a write in flight is an explicit refusal', () async {
      final gate = ExchangeWriteGate();
      final other = Completer<void>();
      final running = gate.run(
        session,
        FinancialWriteKind.accelerate,
        () => other.future,
        refused: (r) => r,
      );
      final answered = await runServerConfirm<String, String>(
        gate: gate,
        session: session,
        policy: _policy,
        effect: const ConfirmSend(_t, 1),
        confirm: (_) async => const Ok(_c),
      );
      expect(
        _confirming.next(answered),
        const _Next(
          ConfirmWriteRefused(
            _t,
            1,
            WriteGateBusy(FinancialWriteKind.accelerate),
          ),
        ),
      );
      other.complete();
      await running;
    });
  });
}
