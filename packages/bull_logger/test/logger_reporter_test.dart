import 'dart:async';
import 'dart:io';

import 'package:bull_logger/bull_logger.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

final class _LeakyError implements Exception {
  final String text;

  _LeakyError(this.text);

  @override
  String toString() => 'LeakyError: $text';
}

final class _Reporter implements LoggerReporter {
  final List<String> calls = [];
  final List<String?> errorMessages = [];
  final List<Object> exceptions = [];
  final List<Object?> shoutExceptions = [];
  final Completer<void> shoutCompletion = Completer<void>();

  @override
  void reportError({
    String? message,
    required Object exception,
    required StackTrace stackTrace,
    required ReportCategory category,
  }) {
    calls.add('error:$message');
    errorMessages.add(message);
    exceptions.add(exception);
  }

  @override
  Future<void> reportShout({
    required String message,
    Object? exception,
    StackTrace? stackTrace,
    ReportCategory? category,
  }) async {
    calls.add('shout:$message');
    shoutExceptions.add(exception);
    await shoutCompletion.future;
  }
}

void main() {
  for (final background in [false, true]) {
    final mode = background ? 'background' : 'foreground';
    test(
      '$mode setup persists support levels and reports severe and shout',
      () async {
        final directory = await Directory.systemTemp.createTemp(
          'logger-levels-',
        );
        addTearDown(() async {
          await log.flush();
          await directory.delete(recursive: true);
        });
        final reporter = _Reporter();
        reporter.shoutCompletion.complete();
        await initializeLogging(
          directory: directory,
          background: background,
          reporter: reporter,
        );

        log.info('route-info');
        log.fine('route-fine');
        log.finer('route-finer');
        log.finest('route-finest');
        log.config('route-config');
        log.warning('route-warning');
        expect(reporter.calls, isEmpty);

        log.severe(
          message: 'route-severe',
          error: StateError('sentinel-failure'),
          trace: StackTrace.current,
        );
        await log.shout(message: 'route-shout');

        final rows = (await log.readLogs()).map((line) => line.split('\t'));
        final routes = {
          for (final row in rows)
            if (row[2].startsWith('route-')) row[2]: row[1],
        };
        expect(routes, {
          'route-fine': 'FINE',
          'route-finer': 'FINER',
          'route-finest': 'FINEST',
          'route-config': 'CONFIG',
          'route-warning': 'WARNING',
          'route-severe': 'SEVERE',
          'route-shout': 'SHOUT',
        });
        expect(reporter.calls, ['error:route-severe', 'shout:route-shout']);
      },
    );
  }

  test(
    'severe and shout remain local when no reporter is configured',
    () async {
      final directory = await Directory.systemTemp.createTemp('logger-local-');
      addTearDown(() async {
        await log.flush();
        await directory.delete(recursive: true);
      });
      log = Logger.replace(directory: directory);

      log.severe(
        message: 'local-severe',
        error: StateError('sentinel-failure'),
        trace: StackTrace.current,
      );
      await log.shout(message: 'local-shout');

      final messages = (await log.readLogs()).map(
        (line) => line.split('\t')[2],
      );
      expect(messages, containsAll(['local-severe', 'local-shout']));
    },
  );

  test(
    'reentrant severe and shout persist without invoking the reporter',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'logger-reentrant-',
      );
      final previousDebugPrint = debugPrint;
      addTearDown(() async {
        debugPrint = previousDebugPrint;
        await log.flush();
        await directory.delete(recursive: true);
      });
      final reporter = _Reporter();
      log = Logger.replace(directory: directory, reporter: reporter);
      var reentered = false;
      debugPrint = (message, {wrapWidth}) {
        if (reentered || message?.contains('reentrant-trigger') != true) return;
        reentered = true;
        log.severe(
          message: 'reentrant-severe',
          error: StateError('sentinel-failure'),
          trace: StackTrace.current,
        );
        unawaited(log.shout(message: 'reentrant-shout'));
      };

      log.info('reentrant-trigger');
      await Future<void>.delayed(Duration.zero);

      expect(reentered, isTrue);
      expect(reporter.calls, isEmpty);
      final messages = (await log.readLogs()).map(
        (line) => line.split('\t')[2],
      );
      expect(messages, containsAll(['reentrant-severe', 'reentrant-shout']));
      expect(messages, isNot(contains('reentrant-trigger')));
    },
  );

  test(
    'recoverable diagnostics persist safe cause types without reporting',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'logger-recoverable-',
      );
      addTearDown(() async {
        await log.flush();
        await directory.delete(recursive: true);
      });
      final reporter = _Reporter();
      log = Logger.replace(directory: directory, reporter: reporter);
      log.warning('credential unavailable', error: FormatException);
      log.info('credential retry', error: FormatException);
      log.fine('credential recovered');
      final rows = (await log.readLogs())
          .map((line) => line.split('\t'))
          .toList();
      expect(rows.map((row) => row[1]), ['WARNING', 'FINE']);
      expect(rows.first[3], contains('FormatException'));
      expect(reporter.calls, isEmpty);
    },
  );

  test('keeps a labelled request id and redacts other long tokens', () async {
    final directory = await Directory.systemTemp.createTemp('logger-request-');
    addTearDown(() async {
      await log.flush();
      await directory.delete(recursive: true);
    });
    log = Logger.replace(directory: directory);
    const hex = '60bc664d1f3a4c0e9b7d2a5e8c1f4b3d';

    log.warning('order refused requestId=$hex:0 key $hex');
    log.warning('swap refused requestId=mobile-$hex serverRequestId=$hex:1');
    log.warning('unlabelled $hex:0');
    log.warning('too long requestId=$hex$hex$hex$hex end');
    log.warning('joined requestId=abc:$hex$hex end');
    log.warning('sentence requestId=$hex:0. Next');
    log.warning('wrapped', error: 'failed requestId=$hex$hex');

    final messages = (await log.readLogs())
        .map((line) => line.split('\t')[2])
        .toList();
    expect(messages, [
      'order refused requestId=$hex:0 key [REDACTED]',
      'swap refused requestId=mobile-$hex serverRequestId=$hex:1',
      'unlabelled [REDACTED]:0',
      'too long requestId=[REDACTED] end',
      'joined requestId=abc:[REDACTED] end',
      'sentence requestId=$hex:0. Next',
      'wrapped',
    ]);
    final lines = await log.readLogs();
    expect(lines.last.split('\t')[3], 'failed requestId=[REDACTED]');
  });

  test('reports errors immediately and awaits shout reporting', () async {
    final directory = await Directory.systemTemp.createTemp('logger-reporter-');
    addTearDown(() async {
      await log.flush();
      await directory.delete(recursive: true);
    });
    final reporter = _Reporter();
    log = Logger.replace(directory: directory, reporter: reporter);

    log.severe(
      message: 'broken',
      error: StateError('failure'),
      trace: StackTrace.current,
    );
    expect(reporter.calls, ['error:broken']);

    final shout = log.shout(message: 'milestone');
    expect(reporter.calls, ['error:broken', 'shout:milestone']);
    var completed = false;
    shout.then((_) => completed = true);
    await Future<void>.delayed(Duration.zero);
    expect(completed, isFalse);
    reporter.shoutCompletion.complete();
    await shout;
    expect(completed, isTrue);
  });

  test(
    'severe without a message persists the error type, not its text',
    () async {
      final directory = await Directory.systemTemp.createTemp('logger-nomsg-');
      addTearDown(() async {
        await log.flush();
        await directory.delete(recursive: true);
      });
      final reporter = _Reporter();
      log = Logger.replace(directory: directory, reporter: reporter);

      final error = StateError('sentinel-no-message');
      log.severe(error: error, trace: StackTrace.current);

      final rows = (await log.readLogs())
          .map((line) => line.split('\t'))
          .toList();
      expect(rows.single[2], 'StateError');
      expect(rows.single[3], 'StateError');
      expect(reporter.errorMessages, [null]);
      expect(reporter.exceptions.single, same(error));
    },
  );

  test('reentrant severe without a message persists the error type', () async {
    final directory = await Directory.systemTemp.createTemp(
      'logger-reentrant-nomsg-',
    );
    final previousDebugPrint = debugPrint;
    addTearDown(() async {
      debugPrint = previousDebugPrint;
      await log.flush();
      await directory.delete(recursive: true);
    });
    final reporter = _Reporter();
    log = Logger.replace(directory: directory, reporter: reporter);
    var reentered = false;
    debugPrint = (message, {wrapWidth}) {
      if (reentered || message?.contains('reentrant-trigger') != true) return;
      reentered = true;
      log.severe(
        error: StateError('sentinel-no-message'),
        trace: StackTrace.current,
      );
    };

    log.info('reentrant-trigger');
    await Future<void>.delayed(Duration.zero);

    expect(reentered, isTrue);
    expect(reporter.calls, isEmpty);
    final rows = (await log.readLogs())
        .map((line) => line.split('\t'))
        .toList();
    expect(rows.single[2], 'StateError');
    expect(rows.single[3], 'StateError');
  });

  test('severe and shout persist only the error type, reporter gets the '
      'original object', () async {
    final directory = await Directory.systemTemp.createTemp('logger-safe-');
    addTearDown(() async {
      await log.flush();
      await directory.delete(recursive: true);
    });
    final reporter = _Reporter();
    reporter.shoutCompletion.complete();
    log = Logger.replace(directory: directory, reporter: reporter);

    final error = _LeakyError('sentinel-leak');
    log.severe(message: 'safe-severe', error: error, trace: StackTrace.current);
    await log.shout(message: 'safe-shout', error: error);
    log.severe(
      message: 'safe-string',
      error: const LogLabel('code=7'),
      trace: StackTrace.current,
    );
    log.severe(
      message: 'safe-type',
      error: FormatException,
      trace: StackTrace.current,
    );

    final rows = (await log.readLogs())
        .map((line) => line.split('\t'))
        .where((row) => row[2].startsWith('safe-'))
        .toList();
    expect(rows.map((row) => row[3]), [
      '_LeakyError',
      '_LeakyError',
      'code=7',
      'FormatException',
    ]);
    for (final row in rows) {
      expect(row.join('\t'), isNot(contains('sentinel-leak')));
    }
    expect(reporter.exceptions.first, same(error));
    expect(reporter.shoutExceptions.single, same(error));
  });

  test('reentrant severe and shout persist only the error type', () async {
    final directory = await Directory.systemTemp.createTemp('logger-re-safe-');
    final previousDebugPrint = debugPrint;
    addTearDown(() async {
      debugPrint = previousDebugPrint;
      await log.flush();
      await directory.delete(recursive: true);
    });
    log = Logger.replace(directory: directory, reporter: _Reporter());
    var reentered = false;
    debugPrint = (message, {wrapWidth}) {
      if (reentered || message?.contains('reentrant-trigger') != true) return;
      reentered = true;
      final error = _LeakyError('sentinel-leak');
      log.severe(message: 're-severe', error: error, trace: StackTrace.current);
      unawaited(log.shout(message: 're-shout', error: error));
    };

    log.info('reentrant-trigger');
    await Future<void>.delayed(Duration.zero);

    final rows = (await log.readLogs()).map((l) => l.split('\t')).toList();
    expect(rows.map((row) => row[3]), ['_LeakyError', '_LeakyError']);
    expect(
      rows.map((row) => row.join()).join(),
      isNot(contains('sentinel-leak')),
    );
  });

  test('internal logger failures emit only the error type and errno', () async {
    final directory = await Directory.systemTemp.createTemp('logger-internal-');
    final previousDebugPrint = debugPrint;
    final printed = <String>[];
    addTearDown(() async {
      debugPrint = previousDebugPrint;
      await directory.delete(recursive: true);
    });
    debugPrint = (message, {wrapWidth}) => printed.add(message ?? '');
    log = Logger.replace(directory: directory);
    // A directory in place of the log file makes creating it fail with a
    // FileSystemException that quotes the path. The log file is the blocked
    // target, so the failure row cannot be persisted: this test observes the
    // debug output instead.
    final blocked = Directory('${directory.path}/sentinel-internal');
    final name = log.logsFile.uri.pathSegments.last;
    await Directory('${blocked.path}/$name').create(recursive: true);
    log = Logger.replace(directory: blocked);

    await log.ensureLogsExist(writeDiagnosticContext: false);
    // A later line makes the logger open its sink on the blocked path, and the
    // pending queue and sink failures are reported through debugPrint too.
    log.warning('probe');
    await Future<void>.delayed(const Duration(milliseconds: 50));
    await log.flush();
    await Future<void>.delayed(const Duration(milliseconds: 50));

    // Nothing printed anywhere may quote the path or the OS message.
    for (final line in printed) {
      expect(line, isNot(contains('sentinel-internal')));
      expect(line, isNot(contains('Cannot create file')));
      expect(line, isNot(contains('Cannot open file')));
    }
    final emitted = printed.where(
      (line) =>
          line.contains('[REENTRANT]') || line.contains('[Logger internal]'),
    );
    expect(emitted.where((line) => line.contains('[REENTRANT]')), isNotEmpty);
    expect(
      emitted.where((line) => line.contains('[Logger internal]')),
      isNotEmpty,
    );
    for (final line in emitted) {
      expect(line, isNot(contains('sentinel-internal')));
      expect(line, isNot(contains('Cannot create file')));
      expect(line, contains('FileSystemException errno='));
    }
  });

  test('a thrown String persists as its type, a LogLabel verbatim', () async {
    final directory = await Directory.systemTemp.createTemp('log-label-test-');
    final reporter = _LabelReporter();
    final logger = Logger.replace(directory: directory, reporter: reporter);
    addTearDown(() => directory.delete(recursive: true));

    logger.severe(
      message: 'thrown',
      error: 'sentinel-thrown-string',
      trace: StackTrace.current,
    );
    logger.severe(
      message: 'labelled',
      error: const LogLabel('storage'),
      trace: StackTrace.current,
    );
    await logger.flush();

    final text = (await logger.readLogs()).join('\n');
    expect(text, isNot(contains('sentinel-thrown-string')));
    expect(text, contains('String'));
    expect(text, contains('storage'));
    expect(reporter.exceptions.first, 'sentinel-thrown-string');
  });
}

class _LabelReporter implements LoggerReporter {
  final exceptions = <Object>[];

  @override
  void reportError({
    String? message,
    required Object exception,
    required StackTrace stackTrace,
    required ReportCategory category,
  }) => exceptions.add(exception);

  @override
  Future<void> reportShout({
    required String message,
    Object? exception,
    StackTrace? stackTrace,
    ReportCategory? category,
  }) async {}
}
