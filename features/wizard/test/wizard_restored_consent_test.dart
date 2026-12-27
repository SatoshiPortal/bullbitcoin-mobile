import 'package:bull_ui/bull_ui.dart' show BullListRow, BullSwitch;
import 'package:flutter/services.dart' show MethodChannel;
import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wizard/src/data/datasource/wizard_local_datasource.dart';
import 'package:wizard/src/data/repository/wizard_repository_impl.dart';
import 'package:wizard/wizard.dart';

import 'test_branding.dart';
import 'wizard_test_support.dart';

void main() {
  testWidgets('restored opt-out defeats the fresh-install candidate', (
    tester,
  ) async {
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (_) async => null);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    SharedPreferences.setMockInitialValues({'error_reporting_consent': false});
    final wizard = WizardFeature.mount();
    final startup = wizard.runIfNeeded(
      notificationChannelId: 'payments',
      exchangeAllowed: false,
      branding: testBranding,
      mayDefaultConsent: true,
    );
    await tester.pump();
    await tester.pumpAndSettle();
    await openSetup(tester);
    for (final title in ['Crash reports', 'Usage statistics']) {
      final toggle = find.descendant(
        of: find.ancestor(
          of: find.text(title),
          matching: find.byType(BullListRow),
        ),
        matching: find.byType(BullSwitch),
      );
      expect(tester.widget<BullSwitch>(toggle).value, isFalse);
    }
    await tester.tap(find.text('SKIP'));
    await tester.pump();
    expect(await startup, isA<Ok<WizardRun, WizardFailure>>());
    expect(
      (await WizardRepositoryImpl(
        WizardLocalDatasourceImpl(),
      ).readPending())?.reportingConsent,
      isNull,
    );
  });

  test('fresh Android seed_store_type bootstrap claim is not treated as prior preferences', () async {
    SharedPreferences.setMockInitialValues({
      'seed_store_type': '{"storageLibrary":"fss10"}',
    });
    expect(await WizardLocalDatasourceImpl().hasStoredPreferences(), isFalse);
  });
}
