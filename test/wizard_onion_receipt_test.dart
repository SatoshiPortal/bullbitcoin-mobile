import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';
import 'package:wizard/wizard.dart';

final class _RefusingWrites extends InMemorySharedPreferencesStore {
  _RefusingWrites(super.data) : super.withData();

  @override
  Future<bool> setValue(String valueType, String key, Object value) async =>
      false;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'a refused acknowledgement leaves both stored onion receipts intact',
    () async {
      const electrum = 'electrum.onion:50001';
      const mempool = 'mempool.onion';
      SharedPreferences.setMockInitialValues({
        'wizard_pending_version': 1,
        'wizard_pending_electrum_url': electrum,
        'wizard_pending_electrum_ssl': false,
        'wizard_pending_mempool_url': mempool,
        'wizard_pending_mempool_ssl': true,
      });
      final storage = SharedPreferencesStorePlatform.instance;
      final rejecting = _RefusingWrites(await storage.getAll());
      SharedPreferencesStorePlatform.instance = rejecting;
      addTearDown(() => SharedPreferences.setMockInitialValues({}));
      final wizard = WizardFeature.mount();
      expect(
        await wizard.updatePendingServer(electrum: true, choice: null),
        isFalse,
      );
      await (await SharedPreferences.getInstance()).reload();
      final reopened = await WizardFeature.mount().readPendingOnions();
      expect(
        reopened,
        isA<
              Ok<
                ({WizardServerChoice? electrum, WizardServerChoice? mempool}),
                WizardFailure
              >
            >()
            .having(
              (result) => result.value.electrum?.url,
              'Electrum',
              electrum,
            )
            .having((result) => result.value.mempool?.url, 'Mempool', mempool)
            .having(
              (result) => result.value.mempool?.enableSsl,
              'Mempool TLS',
              isTrue,
            ),
      );
    },
  );
}
