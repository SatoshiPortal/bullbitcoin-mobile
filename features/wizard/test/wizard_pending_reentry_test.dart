import 'package:bull_ui/bull_ui.dart' show BullSwitch;
import 'package:flutter/services.dart' show MethodChannel;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show ListTile;
import 'package:primitives/primitives.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wizard/src/data/datasource/wizard_local_datasource.dart';
import 'package:wizard/src/data/repository/wizard_repository_impl.dart';
import 'package:wizard/src/domain/entity/wizard_choices.dart';
import 'package:wizard/wizard.dart';

import 'test_branding.dart';
import 'wizard_test_support.dart';

void main() {
  testWidgets(
    're-entry preserves a saved opt-out and the other pending choices on Skip',
    (tester) async {
      const channel = MethodChannel('plugins.flutter.io/path_provider');
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (_) async => null);
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      SharedPreferences.setMockInitialValues({
        'error_reporting_consent': true,
        'wizard_pending_version': kCurrentWizardVersion,
        'wizard_pending_error_reporting': false,
        'wizard_pending_currency': 'CAD',
      });
      final wizard = WizardFeature.mount();
      final startup = wizard.runIfNeeded(
        notificationChannelId: 'payments',
        exchangeAllowed: false,
        branding: testBranding,
      );
      await tester.pumpAndSettle();
      await openSetup(tester);
      final reports = find.descendant(
        of: find.ancestor(
          of: find.text('Crash reports'),
          matching: find.byType(ListTile),
        ),
        matching: find.byType(BullSwitch),
      );
      expect(tester.widget<BullSwitch>(reports).value, isFalse);
      expect(find.text('CAD'), findsWidgets);
      await tester.tap(find.text('SKIP'));
      await tester.pumpAndSettle();
      expect(await startup, isA<Ok<WizardRun, WizardFailure>>());
      final pending = await WizardRepositoryImpl(WizardLocalDatasourceImpl())
          .readPending();
      expect(pending?.touched, {
        WizardField.reportingConsent,
        WizardField.defaultCurrency,
      });
      expect(pending?.reportingConsent, isFalse);
      expect(pending?.defaultCurrency, 'CAD');
    },
  );
}
