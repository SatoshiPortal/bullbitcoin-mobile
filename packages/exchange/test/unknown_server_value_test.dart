import 'dart:io';

import 'package:bull_logger/bull_logger.dart';
import 'package:exchange/src/data/unknown_server_value.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('each unknown value of a kind is reported once', () {
    expect(UnknownServerValues.report('test status A', 'NEW'), isTrue);
    expect(UnknownServerValues.report('test status A', 'NEW'), isFalse);
    expect(UnknownServerValues.report('test status A', 'OTHER'), isTrue);
    expect(UnknownServerValues.report('test status B', 'NEW'), isTrue);
  });

  test('a missing value is reported once per kind', () {
    expect(UnknownServerValues.report('test status C', null), isTrue);
    expect(UnknownServerValues.report('test status C', null), isFalse);
  });

  test(
    'long values are cut, so two long values with the same start are one',
    () {
      final start = 'X' * 40;
      expect(UnknownServerValues.report('test status D', '${start}1'), isTrue);
      expect(UnknownServerValues.report('test status D', '${start}2'), isFalse);
    },
  );

  test(
    'logs only kind and length, never sentinel or enum-like values',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'unknown-server-value-log-',
      );
      addTearDown(() async {
        await log.flush();
        log = Logger.replace(directory: Directory.current);
        await directory.delete(recursive: true);
      });
      log = Logger.replace(directory: directory);

      const sentinels = <(String, String)>[
        (
          'sentinel txid',
          '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef',
        ),
        ('sentinel address', 'bc1qw508d6qejxtdg4y5r3zarvary0c5xw7kv8f3t4'),
        ('sentinel iban', 'DE89370400440532013000'),
        ('sentinel amount', '0.00123'),
        ('sentinel numeric id', '98765432101234'),
        ('sentinel uuid', '550e8400-e29b-41d4-a716-446655440000'),
        ('sentinel order id', 'order-sentinel-987654321'),
        ('sentinel ip', '192.0.2.42'),
        ('sentinel enum', 'FUNDS_RECEIVED'),
      ];

      for (final (kind, value) in sentinels) {
        expect(UnknownServerValues.report(kind, value), isTrue);
      }
      await log.flush();

      final persisted = (await log.readLogs()).join('\n');
      for (final (kind, value) in sentinels) {
        expect(
          persisted,
          contains('Unknown $kind from the exchange (length=${value.length})'),
        );
        expect(persisted, isNot(contains(value)));
      }
    },
  );
}
