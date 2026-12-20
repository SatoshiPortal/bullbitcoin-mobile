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
    'logs enum-like tokens verbatim and redacts free-form values to length',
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

      expect(
        UnknownServerValues.report('test status E', 'PENDING_REVIEW_V2'),
        isTrue,
      );
      expect(
        UnknownServerValues.report(
          'test status F',
          'https://secret.example/pay?id=42',
        ),
        isTrue,
      );
      await log.flush();

      final persisted = (await log.readLogs()).join('\n');
      expect(
        persisted,
        contains('Unknown test status E from the exchange (PENDING_REVIEW_V2)'),
      );
      expect(
        persisted,
        contains('Unknown test status F from the exchange (length=32)'),
      );
      expect(persisted, isNot(contains('https://secret.example')));
    },
  );
}
