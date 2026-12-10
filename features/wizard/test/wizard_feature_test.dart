import 'package:bull_ui/bull_ui.dart' show BullSwitch;
import 'package:material_ui/material_ui.dart' show ListTile;
import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wizard/wizard.dart';

import 'test_branding.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a completed wizard does not render again', () async {
    SharedPreferences.setMockInitialValues({'wizard_completed_version': 1});
    final wizard = WizardFeature.mount();
    expect(
      await wizard.runIfNeeded(
        notificationChannelId: 'payments',
        exchangeAllowed: false,
        branding: testBranding,
      ),
      isA<Ok<WizardRun, WizardFailure>>().having(
        (result) => result.value,
        'run',
        WizardRun.skipped,
      ),
    );
  });

  testWidgets(
    'an existing reporting opt-in is shown and can be withdrawn before startup',
    (tester) async {
      SharedPreferences.setMockInitialValues({'error_reporting_consent': true});
      final wizard = WizardFeature.mount();
      final startup = wizard.runIfNeeded(
        notificationChannelId: 'payments',
        exchangeAllowed: false,
        branding: testBranding,
      );
      await tester.pump();
      await tester.pumpAndSettle();
      for (var step = 0; step < 2; step++) {
        await tester.tap(find.text('Next'));
        await tester.pumpAndSettle();
      }
      final reports = find.descendant(
        of: find.ancestor(
          of: find.text('Send error reports'),
          matching: find.byType(ListTile),
        ),
        matching: find.byType(BullSwitch),
      );
      expect(tester.widget<BullSwitch>(reports).value, isTrue);
      await tester.ensureVisible(reports);
      await tester.tap(reports);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Skip'));
      await tester.pump();
      expect(
        await startup,
        isA<Ok<WizardRun, WizardFailure>>().having(
          (result) => result.value,
          'run',
          WizardRun.completed,
        ),
      );
      expect(
        await wizard.readReportingConsent(),
        isA<Ok<bool?, WizardFailure>>().having(
          (r) => r.value,
          'consent',
          false,
        ),
      );
    },
  );

  for (final consent in [null, false, true]) {
    test('preserves pending reporting consent $consent before init', () async {
      SharedPreferences.setMockInitialValues({
        'wizard_pending_version': 1,
        'wizard_pending_currency': 'CAD',
        'wizard_pending_error_reporting': ?consent,
      });
      expect(
        await WizardFeature.mount().readReportingConsent(),
        isA<Ok<bool?, WizardFailure>>().having(
          (result) => result.value,
          'consent',
          consent,
        ),
      );
    });
  }
}
