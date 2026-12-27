// Regression guard for https://github.com/SatoshiPortal/bullbitcoin-mobile/issues/2611.
// The native SDK must only start after startup consent is known and enabled.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Security audit #2611 native Sentry consent', () {
    test('foreground cannot activate SDK before migration and wizard apply', () {
      final source = File('lib/init.dart').readAsStringSync();
      final migrationFailure = source.indexOf('if (admittedInventory case Err');
      final applyFailure = source.indexOf('if (applied case Err');
      final activate = source.indexOf('await Report.startAtBoot(');

      expect(migrationFailure, greaterThanOrEqualTo(0));
      expect(applyFailure, greaterThan(migrationFailure));
      expect(activate, greaterThan(applyFailure));
      expect(source, isNot(contains('await Report.init(')));
      final activation = source.substring(activate);
      expect(activation, contains('vetoed: reportingVetoed,'));
      expect(
        activation,
        matches(
          RegExp(
            r'await settings\.fetch\(\)[\s\S]*?value\.isErrorReportingEnabled',
          ),
        ),
      );
    });

    test('the Flutter SDK owns native initialization and shutdown', () {
      final source = File('packages/bull_reporting/lib/src/report.dart')
          .readAsStringSync();

      expect(source, contains('await SentryFlutter.init('));
      expect(source, contains('options.autoInitializeNativeSdk = true;'));
      expect(source, contains('sdkForTesting?.close ?? Sentry.close'));
    });
  });
}
