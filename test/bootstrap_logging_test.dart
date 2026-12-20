import 'dart:async';
import 'dart:io';

import 'package:bb_mobile/bootstrap.dart';
import 'package:bull_logger/bull_logger.dart';
import 'package:flutter_test/flutter_test.dart';

class _Reporter implements LoggerReporter {
  final exceptions = <Object>[];
  final reported = Completer<void>();

  @override
  void reportError({
    String? message,
    required Object exception,
    required StackTrace stackTrace,
    required ReportCategory category,
  }) {
    exceptions.add(exception);
    if (!reported.isCompleted) reported.complete();
  }

  @override
  Future<void> reportShout({
    required String message,
    Object? exception,
    StackTrace? stackTrace,
    ReportCategory? category,
  }) async {}
}

Future<(List<String>, _Reporter)> _runGlobalHandler(Object thrown) async {
  final directory = await Directory.systemTemp.createTemp(
    'bootstrap-log-test-',
  );
  final reporter = _Reporter();
  addTearDown(() async {
    await log.flush();
    log = Logger.replace(directory: Directory.current);
    await directory.delete(recursive: true);
  });

  log = Logger.replace(directory: directory, reporter: reporter);
  unawaited(
    startAppWith(
      admit: () async => false,
      prepare: () async => true,
      launch: () => throw thrown,
    ),
  );
  await reporter.reported.future.timeout(const Duration(seconds: 5));
  await log.flush();
  return (await log.readLogs(), reporter);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'global handler persists the type, reports the original error',
    () async {
      final thrown = StateError('sentinel-bootstrap-secret');

      final (lines, reporter) = await _runGlobalHandler(thrown);

      expect(lines.join('\n'), isNot(contains('sentinel-bootstrap-secret')));
      expect(lines.join('\n'), contains('Global Unhandled Error'));
      expect(lines.join('\n'), contains('StateError'));
      expect(reporter.exceptions.single, same(thrown));
    },
  );

  test('global handler persists a thrown String as its type only', () async {
    final (lines, _) = await _runGlobalHandler('sentinel-thrown-string');

    expect(lines.join('\n'), isNot(contains('sentinel-thrown-string')));
    expect(lines.join('\n'), contains('Global Unhandled Error'));
    expect(lines.join('\n'), contains('String'));
  });
}
