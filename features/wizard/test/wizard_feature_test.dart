import 'package:bull_ui/bull_ui.dart' show BullListRow, BullSwitch;
import 'package:exchange/exchange.dart';
import 'package:flutter/services.dart' show MethodChannel;
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:preferences/preferences.dart';
import 'package:primitives/primitives.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wizard/src/data/datasource/wizard_local_datasource.dart';
import 'package:wizard/src/data/repository/wizard_repository_impl.dart';
import 'package:wizard/wizard.dart';

import 'test_branding.dart';
import 'wizard_test_support.dart';

class _MockPreferences extends Mock implements Preferences {}

Exchange _exchange() => Exchange.open(
  mainnetEndpoint: Uri.https('mainnet.invalid'),
  testnetEndpoint: Uri.https('testnet.invalid'),
  readSession: () async => const Err(ExchangeNotAuthenticatedFailure()),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('plugins.flutter.io/path_provider');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  setUp(() => messenger.setMockMethodCallHandler(channel, (_) async => null));
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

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
      await openSetup(tester);
      final reports = find.descendant(
        of: find.ancestor(
          of: find.text('Crash reports'),
          matching: find.byType(BullListRow),
        ),
        matching: find.byType(BullSwitch),
      );
      expect(tester.widget<BullSwitch>(reports).value, isTrue);
      await tester.ensureVisible(reports);
      await tester.tap(reports);
      await tester.pumpAndSettle();
      await tester.tap(find.text('SKIP'));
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
        (await WizardRepositoryImpl(
          WizardLocalDatasourceImpl(),
        ).readPending())?.reportingConsent,
        isFalse,
      );
    },
  );

  test(
    'an unreadable pending journal fails closed even if wizard is complete',
    () async {
      SharedPreferences.setMockInitialValues({
        'wizard_completed_version': kCurrentWizardVersion,
        'wizard_pending_payload': false,
      });
      final preferences = _MockPreferences();
      final applied = await WizardFeature.mount().applyPendingChoices(
        preferences: preferences,
        exchange: _exchange(),
      );
      expect(applied, isA<Err<bool, WizardFailure>>());
      verifyZeroInteractions(preferences);
    },
  );
}
