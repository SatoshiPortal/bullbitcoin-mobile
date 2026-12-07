import 'package:flutter_test/flutter_test.dart';
import 'package:startup/src/balance_startup_probe.dart';

void main() {
  late int micros;
  late int resident;
  late BalanceStartupProbe probe;

  BalanceStartupProbe build() => BalanceStartupProbe(
    monotonicMicros: () => micros,
    residentBytes: () => resident,
  );

  setUp(() {
    BalanceStartupProbe.reset();
    micros = 0;
    resident = 1000;
    probe = build();
  });

  test('records latency and resident-memory delta from the first success', () {
    probe.arm();
    micros = 250 * 1000;
    resident = 2048;
    probe.completed(true, liquid: false);

    final response = BalanceStartupProbe.response();
    expect(response['armed'], 1);
    expect(response['armRssBytes'], 1000);
    expect(response['bitcoinReadyMs'], 250);
    expect(response['bitcoinReadyRssBytes'], 2048);
    expect(response['bitcoinReadyRssDeltaBytes'], 1048);
    expect(response['retained'], 1);
    expect(response['bitcoinRetained'], 1);
    expect(response.containsKey('liquidReadyMs'), isFalse);
  });

  test('measures each network independently', () {
    probe.arm();
    micros = 40 * 1000;
    probe.completed(true, liquid: false);
    micros = 90 * 1000;
    resident = 1500;
    probe.completed(true, liquid: true);

    final response = BalanceStartupProbe.response();
    expect(response['bitcoinReadyMs'], 40);
    expect(response['liquidReadyMs'], 90);
    expect(response['liquidReadyRssDeltaBytes'], 500);
    expect(response['bitcoinRetained'], 1);
    expect(response['liquidRetained'], 1);
  });

  test('keeps the first success across repeats and rearms', () {
    probe.arm();
    micros = 100 * 1000;
    probe.completed(true, liquid: false);

    micros = 500 * 1000;
    resident = 4096;
    probe.arm();
    micros = 510 * 1000;
    probe.completed(true, liquid: false);

    final response = BalanceStartupProbe.response();
    expect(response['armed'], 2);
    expect(response['armRssBytes'], 4096);
    expect(response['bitcoinReadyMs'], 100);
    expect(response['bitcoinReadyRssBytes'], 1000);
    expect(response['bitcoinReadyRssDeltaBytes'], 0);
    expect(response['retained'], 2);
    expect(response['bitcoinRetained'], 2);
  });

  test('records nothing for a refused attempt', () {
    probe.arm();
    micros = 10 * 1000;
    probe.completed(false, liquid: false);

    final response = BalanceStartupProbe.response();
    expect(response['attempted'], isNull);
    expect(response['refused'], 1);
    expect(response['retained'], isNull);
    expect(response.containsKey('bitcoinReadyMs'), isFalse);
    expect(response.containsKey('bitcoinReadyRssBytes'), isFalse);
  });

  test('records no readiness before arm', () {
    probe.completed(true, liquid: true);

    final response = BalanceStartupProbe.response();
    expect(response['liquidRetained'], 1);
    expect(response['armRssBytes'], isNull);
    expect(response.containsKey('liquidReadyMs'), isFalse);
    expect(response.containsKey('liquidReadyRssDeltaBytes'), isFalse);
  });

  test('publishes integer scalars only, plus the held flag', () {
    probe.arm();
    micros = 7 * 1000;
    probe.completed(true, liquid: false);
    probe.completed(true, liquid: true);

    final response = BalanceStartupProbe.response();
    for (final MapEntry(key: key, value: value) in response.entries) {
      if (key == 'held') {
        expect(value, isA<bool>(), reason: key);
      } else {
        expect(value, isA<int>(), reason: key);
      }
    }
  });

  test('reset clears counters and measurements', () {
    probe.arm();
    probe.completed(true, liquid: false);
    BalanceStartupProbe.reset();

    expect(BalanceStartupProbe.response().keys, ['held']);
  });
}
