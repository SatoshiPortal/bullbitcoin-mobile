import 'package:flutter_test/flutter_test.dart';
import 'package:legacy_rescue/src/data/legacy_store_claim.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the record is the one the native inspection reads back', () async {
    SharedPreferences.setMockInitialValues({'wizard_version': 1});

    expect(await const SharedPreferencesLegacyStoreClaim().record(), isTrue);

    final preferences = await SharedPreferences.getInstance();
    expect(
      preferences.getString('seed_store_type'),
      '{"storageLibrary":"fss10"}',
    );
    expect(preferences.getInt('wizard_version'), 1);
  });
}
