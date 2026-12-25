// Security audit reproducer for https://github.com/SatoshiPortal/bullbitcoin-mobile/issues/2643
// Finding: consent copy promises anonymized reporting without describing the
// transaction-related metadata retained by navigation breadcrumbs.
// Regression test for the fix.

import 'dart:convert';
import 'dart:io';

import 'package:bb_mobile/localizations.dart' show AppLocalizations;
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Security audit #2643 error-reporting consent copy', () {
    test('copy precisely describes minimized metadata', () {
      for (final locale in AppLocalizations.supportedLocales) {
        final file = File(
          'features/settings/pages/lib/l10n/settings_$locale.arb',
        );
        final arb = jsonDecode(file.readAsStringSync()) as Map<String, Object?>;
        final copy = arb['errorReportingProgramDescriptionP2'];
        expect(
          copy,
          isA<String>().having(
            (text) => text.trim(),
            'consent copy',
            isNotEmpty,
          ),
          reason: file.path,
        );
        if (locale.toString() == 'en') {
          expect(
            copy,
            contains('minimized error reports containing app version'),
          );
          expect(
            copy,
            contains('Wallet and transaction payloads are removed.'),
          );
        }
      }
    });
  });
}
