import 'dart:io';

import 'package:bull_logger/bull_logger.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:satoshifier/src/bbqr.dart';

void main() {
  test('an undecodable hex payload keeps its text out of the logs', () async {
    final directory = await Directory.systemTemp.createTemp('bbqr-log-');
    addTearDown(() async {
      await log.flush();
      await directory.delete(recursive: true);
    });
    log = Logger.replace(directory: directory);

    final (tx, _) = await Bbqr().scanTransaction('zz-sentinel-payload');

    expect(tx, isNull);
    final lines = await log.readLogs();
    expect(
      lines.where((line) => line.contains('Failed to decode the scanned')),
      isNotEmpty,
    );
    for (final line in lines) {
      expect(line, isNot(contains('sentinel-payload')));
    }
  });
}
