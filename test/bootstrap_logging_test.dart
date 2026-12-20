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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'global unhandled error handler logs only the error type, never raw text',
    () async {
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
          launch: () => throw StateError('sentinel-bootstrap-secret'),
        ),
      );
      await reporter.reported.future.timeout(const Duration(seconds: 5));
      await log.flush();

      final lines = await log.readLogs();
      expect(lines.join('\n'), isNot(contains('sentinel-bootstrap-secret')));
      expect(lines.join('\n'), contains('Global Unhandled Error'));
      expect(lines.join('\n'), contains('StateError'));
      expect(reporter.exceptions, [StateError]);
    },
  );
}
