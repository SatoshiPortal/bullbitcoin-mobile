import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:preferences/preferences.dart';
import 'package:preferences/testing.dart';
import 'package:primitives/primitives.dart';

void main() {
  late PreferencesDatabase database;
  late Preferences preferences;

  setUp(() {
    database = PreferencesDatabase(NativeDatabase.memory());
    preferences = PreferencesTesting.fromDao(PreferencesDao(database));
    addTearDown(() async {
      await preferences.close();
      await database.close();
    });
  });

  Future<void> saveTestnet(bool superuser, bool experimental) =>
      database.customStatement(
        'INSERT INTO settings (id, environment, bitcoin_unit, language, '
        'currency, hide_amounts, is_superuser, is_dev_mode_enabled) '
        "VALUES (1, 'testnet', 'sats', 'unitedStatesEnglish', 'USD', 0, ?, ?)",
        [superuser, experimental],
      );

  for (final (superuser, experimental) in [
    (false, false),
    (false, true),
    (true, false),
    (true, true),
  ]) {
    test('wallet worker fetch is read-only with superuser=$superuser '
        'and experimental=$experimental', () async {
      await saveTestnet(superuser, experimental);
      await database.customStatement('PRAGMA query_only = ON');

      // WorkManager loads the same aggregate through Preferences.fetch().
      final result = await preferences.fetch();

      expect(
        result,
        isA<Ok<SettingsEntity, PreferencesFailure>>()
            .having(
              (r) => r.value.environment,
              'effective environment',
              superuser && experimental
                  ? Environment.testnet
                  : Environment.mainnet,
            )
            .having(
              (r) => r.value.isDevModeEnabled,
              'effective Experimental flag',
              superuser && experimental,
            ),
      );
      final row = await database
          .customSelect(
            'SELECT environment, is_superuser, is_dev_mode_enabled '
            'FROM settings WHERE id = 1',
          )
          .getSingle();
      expect(row.read<String>('environment'), 'testnet');
      expect(row.read<int>('is_superuser'), superuser ? 1 : 0);
      expect(row.read<int>('is_dev_mode_enabled'), experimental ? 1 : 0);
    });
  }

  test(
    'enabling Experimental does not select a previously blocked network',
    () async {
      await saveTestnet(true, false);

      expect(await preferences.setIsDevMode(true), isA<Ok>());
      final row = await database.managers.ownerSettings.getSingle();
      expect(row.environment, 'mainnet');
      expect(row.isDevModeEnabled, isTrue);
    },
  );

  test(
    'unlocking superuser does not select a previously blocked network',
    () async {
      await saveTestnet(false, true);

      expect(await preferences.setIsSuperuser(true), isA<Ok>());
      final row = await database.managers.ownerSettings.getSingle();
      expect(row.environment, 'mainnet');
      expect(row.isSuperuser, isTrue);
      expect(row.isDevModeEnabled, isFalse);
    },
  );
}
