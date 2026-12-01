import 'package:flutter_test/flutter_test.dart';
import 'package:preferences/testing.dart';

import '../../../support/preferences_database.dart';

void main() {
  test(
    'RecoverBull reads historical owner permission as a URL fallback',
    () async {
      final owner = await createPreferencesDatabase();
      addTearDown(owner.close);
      await owner.customStatement('INSERT INTO recoverbull VALUES (1, 0)');
      final settings = PreferencesTesting.fromDao(PreferencesDao(owner));
      addTearDown(settings.close);
      final preferences = settings.recoverBull;
      final server = Uri.parse('http://legacy.example');
      final seeded =
          (await preferences.read(
            server: server,
            inheritsHistoricalConsent: true,
          )).fold(
            (value) => value,
            (failure) => throw Exception('Preferences read failed'),
          );
      expect(seeded, isFalse);
      await owner.customStatement(
        'UPDATE recoverbull SET is_permission_granted = 1 WHERE id = 1',
      );
      expect(
        (await preferences.read(
          server: server,
          inheritsHistoricalConsent: true,
        )).fold(
          (value) => value,
          (failure) => throw Exception('Preferences read failed'),
        ),
        isTrue,
      );
    },
  );
}
