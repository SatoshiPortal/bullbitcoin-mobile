import 'dart:async';

import 'package:bull_reporting/bull_reporting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:sentry_flutter/sentry_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'Dart options drop logs, metrics, and crash reports without consent',
    () async {
      final options = SentryFlutterOptions();
      const dsn = 'https://public@example.invalid/1';
      Report.configureSentryOptions(options, dsn: dsn);
      final log = SentryLog(
        timestamp: DateTime.utc(2026),
        level: SentryLogLevel.info,
        body: 'test log',
        traceId: SentryId.newId(),
        attributes: {},
      );
      final metric = SentryCounterMetric(
        name: 'test_count',
        value: 1,
        timestamp: DateTime.utc(2026),
        traceId: SentryId.newId(),
      );
      final event = SentryEvent(throwable: Exception('test exception'));

      expect(options.autoInitializeNativeSdk, isTrue);
      expect(options.captureNativeFailedRequests, isFalse);
      expect(options.beforeSendLog, isNotNull);
      expect(options.beforeSendMetric, isNotNull);
      expect(await options.beforeSendLog?.call(log, Hint()), isNull);
      expect(await options.beforeSendMetric?.call(metric, Hint()), isNull);

      Report.consent = false;
      expect(await options.beforeSend?.call(event, Hint()), isNull);
      Report.consent = true;
      expect(await options.beforeSend?.call(event, Hint()), same(event));
      Report.consent = false;
    },
  );

  test(
    'beforeSend drops exception text and platform exception messages',
    () async {
      final options = SentryFlutterOptions();
      Report.configureSentryOptions(
        options,
        dsn: 'https://public@example.invalid/1',
      );
      Report.consent = true;
      addTearDown(() => Report.consent = false);
      final event = SentryEvent(
        exceptions: [
          SentryException(
            type: 'PlatformException',
            value: 'sentinel-value',
            mechanism: Mechanism(
              type: 'platformException',
              data: {'code': 'ERR', 'message': 'sentinel-message'},
            ),
          ),
        ],
      );

      final sent = await options.beforeSend?.call(event, Hint());

      final exception = sent?.exceptions?.single;
      expect(exception?.value, isNull);
      expect(exception?.mechanism?.data, isNot(contains('message')));
      expect(exception?.mechanism?.data['code'], 'ERR');
      expect(sent?.toJson().toString(), isNot(contains('sentinel')));
    },
  );

  test('beforeSend drops JVM exceptions and threads parsed from a '
      'PlatformException', () async {
    final options = SentryFlutterOptions();
    Report.configureSentryOptions(
      options,
      dsn: 'https://public@example.invalid/1',
    );
    Report.consent = true;
    addTearDown(() => Report.consent = false);
    SentryException jvm(String source, int thread) => SentryException(
      // `Could not open /sentinel/x.db` parses to module + type text.
      type: 'sentinel-db',
      value: 'sentinel-value',
      module: 'Could not open /sentinel/x',
      threadId: thread,
      mechanism: Mechanism(type: 'generic', source: source),
      stackTrace: SentryStackTrace(
        frames: [
          SentryStackFrame(
            function: 'sentinel-function',
            module: 'sentinel.module',
            fileName: 'sentinel-file.kt',
            absPath: 'sentinel-file.kt',
          ),
        ],
      ),
    );
    final event = SentryEvent(
      exceptions: [
        SentryException(
          type: 'PlatformException',
          value: 'sentinel-dart',
          mechanism: Mechanism(type: 'platformException'),
        ),
        jvm('stackTrace', 1),
        jvm('details', 2),
        jvm('causes[0]', 3),
        jvm('suppressed[0]', 4),
      ],
      threads: [
        SentryThread(id: 0, name: 'main', crashed: false),
        SentryThread(id: 1, name: 'Android: sentinel-thread-1'),
        SentryThread(id: 2, name: 'sentinel-thread-2'),
        SentryThread(id: 3, name: 'Android: sentinel-thread-3'),
        SentryThread(id: 4, name: 'Android: sentinel-thread-4'),
      ],
    );

    final sent = await options.beforeSend?.call(event, Hint());

    expect(sent?.exceptions?.map((e) => e.type), ['PlatformException']);
    expect(sent?.threads?.map((t) => t.name), ['main']);
    expect(sent?.toJson().toString(), isNot(contains('sentinel')));
  });

  // No SharedPreferences mock is installed, so the boot-mirror write throws
  // (no platform channel) — the failure SettingsRepository swallows.
  test('an opt-out turns the live gate off even when the mirror write '
      'fails', () async {
    Report.consent = true;

    await expectLater(Report.updateConsent(false), throwsA(anything));

    // beforeSend reads this flag, so it must already be off: otherwise the
    // switch reads "off" while events keep going out for the session.
    expect(Report.consent, isFalse);
  });

  group('SDK lifecycle', () {
    const dsn = 'https://public@example.invalid/1';
    late List<String> calls;

    setUp(() {
      calls = [];
      PackageInfo.setMockInitialValues(
        appName: 'Bull test',
        packageName: 'test.bull',
        version: '1.0.0',
        buildNumber: '1',
        buildSignature: '',
      );
      SharedPreferences.setMockInitialValues({'error_reporting_consent': true});
      Report.sdkForTesting = (
        start: (dsn) async => calls.add('start'),
        close: () async => calls.add('close'),
      );
    });

    tearDown(() async {
      await Report.prepareStartupContext();
      Report.sdkForTesting = null;
    });

    test('the display hint cannot activate the SDK', () async {
      await Report.prepareStartupContext();
      expect(await Report.readWizardConsentHint(), isTrue);
      expect(Report.toVersion, '1.0.0+1');
      expect(Report.installUuid, isNotEmpty);
      expect(Report.consent, isFalse);
      expect(calls, isEmpty);
      await Report.startAtBoot(
        dsn: dsn,
        vetoed: false,
        readAuthoritativeConsent: () async => false,
      );
      expect(calls, isEmpty);
      expect(Report.consent, isFalse);
    });

    test('failed authoritative read cannot activate the SDK', () async {
      await Report.prepareStartupContext();
      await Report.startAtBoot(
        dsn: dsn,
        vetoed: false,
        readAuthoritativeConsent: () async => throw Exception('read failed'),
      );
      expect(calls, isEmpty);
      expect(Report.consent, isFalse);
    });

    test(
      'a pending refusal vetoes an affirmative authoritative store',
      () async {
        await Report.prepareStartupContext();
        var reads = 0;
        await Report.startAtBoot(
          dsn: dsn,
          vetoed: true,
          readAuthoritativeConsent: () async {
            reads++;
            return true;
          },
        );
        expect(reads, 0);
        expect(calls, isEmpty);
        expect(Report.consent, isFalse);
      },
    );

    test('only starts once and after an affirmative read resolves', () async {
      await Report.prepareStartupContext();
      final consent = Completer<bool>();
      final starting = Report.startAtBoot(
        dsn: dsn,
        vetoed: false,
        readAuthoritativeConsent: () => consent.future,
      );
      expect(calls, isEmpty);
      expect(Report.consent, isFalse);
      consent.complete(true);
      await starting;
      await Report.startAtBoot(
        dsn: dsn,
        vetoed: false,
        readAuthoritativeConsent: () async => true,
      );
      expect(calls, ['start']);
      expect(Report.consent, isTrue);
    });

    test('runtime withdrawal closes; enabling waits for restart', () async {
      await Report.prepareStartupContext();
      await Report.startAtBoot(
        dsn: dsn,
        vetoed: false,
        readAuthoritativeConsent: () async => true,
      );
      await Report.updateConsent(false);
      expect(calls, ['start', 'close']);
      expect(Report.consent, isFalse);
      await Report.updateConsent(true);
      expect(calls, ['start', 'close']);
      expect(Report.consent, isFalse);
      expect(await Report.readWizardConsentHint(), isTrue);
    });
  });
}
