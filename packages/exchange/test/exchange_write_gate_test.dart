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

void main() {
  test('a write runs when the gate is free and releases it', () async {
    final gate = ExchangeWriteGate();
    final answer = await gate.run(
      _main,
      FinancialWriteKind.orderConfirm,
      () async => 'done',
    );
    expect((answer as GateAdmitted<String>).result, 'done');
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
      );
      var secondSent = false;
      final second = await gate.run(_main, FinancialWriteKind.payin, () async {
        secondSent = true;
        return 'second';
      });
      expect(secondSent, isFalse);
      expect(
        (second as GateRefused<String>).refusal,
        const WriteGateBusy(FinancialWriteKind.orderCreate),
      );
      expect(
        gate.inFlight(ExchangeEnvironment.mainnet),
        FinancialWriteKind.orderCreate,
      );

      first.complete('first');
      expect((await running as GateAdmitted<String>).result, 'first');
      expect(gate.inFlight(ExchangeEnvironment.mainnet), isNull);
      final third = await gate.run(
        _main,
        FinancialWriteKind.payin,
        () async => 'third',
      );
      expect(third, isA<GateAdmitted<String>>());
    },
  );

  test('the other environment is another account', () async {
    final gate = ExchangeWriteGate();
    final first = Completer<String>();
    final running = gate.run(
      _main,
      FinancialWriteKind.orderCreate,
      () => first.future,
    );
    final other = await gate.run(
      _test,
      FinancialWriteKind.withdrawal,
      () async => 'other',
    );
    expect((other as GateAdmitted<String>).result, 'other');
    first.complete('first');
    await running;
  });

  test('a write that throws releases the gate', () async {
    final gate = ExchangeWriteGate();
    await expectLater(
      gate.run<String>(
        _main,
        FinancialWriteKind.preferenceWrite,
        () async => throw StateError('bug'),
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
