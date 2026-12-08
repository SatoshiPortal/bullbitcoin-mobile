import 'dart:async';

import 'package:exchange/exchange.dart';
import 'package:exchange/testing.dart';
import 'package:test/test.dart';

const _main = ExchangeSession(
  environment: ExchangeEnvironment.mainnet,
  epoch: 1,
  sessionId: 'a',
);
const _test = ExchangeSession(
  environment: ExchangeEnvironment.testnet,
  epoch: 2,
  sessionId: 'b',
);

/// The gate's answer in these tests: the write's value, or the refusal.
Object _refused(WriteGateRefusal refusal) => refusal;

void main() {
  test('a write runs when the gate is free and releases it', () async {
    final gate = ExchangeWriteGate();
    final answer = await gate.run(
      _main,
      FinancialWriteKind.orderConfirm,
      () async => 'done',
      refused: _refused,
    );
    expect(answer, 'done');
    expect(gate.inFlight(ExchangeEnvironment.mainnet), isNull);
  });

  test(
    'a second write while one is in flight is refused, not queued',
    () async {
      final gate = ExchangeWriteGate();
      final first = Completer<String>();
      final running = gate.run(
        _main,
        FinancialWriteKind.orderCreate,
        () => first.future,
        refused: _refused,
      );
      var secondSent = false;
      final second = await gate.run(_main, FinancialWriteKind.payin, () async {
        secondSent = true;
        return 'second';
      }, refused: _refused);
      expect(secondSent, isFalse);
      expect(second, const WriteGateBusy(FinancialWriteKind.orderCreate));
      expect(
        gate.inFlight(ExchangeEnvironment.mainnet),
        FinancialWriteKind.orderCreate,
      );

      first.complete('first');
      expect((await running), 'first');
      expect(gate.inFlight(ExchangeEnvironment.mainnet), isNull);
      final third = await gate.run(
        _main,
        FinancialWriteKind.payin,
        () async => 'third',
        refused: _refused,
      );
      expect(third, isA<String>());
    },
  );

  test('the other environment is another account', () async {
    final gate = ExchangeWriteGate();
    final first = Completer<String>();
    final running = gate.run(
      _main,
      FinancialWriteKind.orderCreate,
      () => first.future,
      refused: _refused,
    );
    final other = await gate.run(
      _test,
      FinancialWriteKind.withdrawal,
      () async => 'other',
      refused: _refused,
    );
    expect(other, 'other');
    first.complete('first');
    await running;
  });

  test('a write that throws releases the gate', () async {
    final gate = ExchangeWriteGate();
    await expectLater(
      gate.run<Object>(
        _main,
        FinancialWriteKind.preferenceWrite,
        () async => throw StateError('bug'),
        refused: _refused,
      ),
      throwsStateError,
    );
    expect(gate.inFlight(ExchangeEnvironment.mainnet), isNull);
  });

  test('Exchange shares one gate across its flows', () {
    final exchange = exchangeForTesting();
    expect(identical(exchange.writeGate, exchange.writeGate), isTrue);
  });
}
