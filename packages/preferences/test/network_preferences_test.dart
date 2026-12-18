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

  Future<void> saveSettings(
    bool superuser,
    bool experimental, {
    String environment = 'testnet',
    String bitcoinUnit = 'sats',
  }) => database.customStatement(
    'INSERT INTO settings (id, environment, bitcoin_unit, language, '
    'currency, hide_amounts, is_superuser, is_dev_mode_enabled) '
    "VALUES (1, ?, ?, 'unitedStatesEnglish', 'USD', 0, ?, ?)",
    [environment, bitcoinUnit, superuser, experimental],
  );

  for (final (superuser, experimental) in [
    (false, false),
    (false, true),
    (true, false),
    (true, true),
  ]) {
    test('wallet worker fetch is read-only with superuser=$superuser '
        'and experimental=$experimental', () async {
      await saveSettings(superuser, experimental);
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

  test('unknown unauthorized network falls back without a write', () async {
    await saveSettings(false, true, environment: 'unknown');
    await database.customStatement('PRAGMA query_only = ON');

    expect(
      await preferences.fetch(),
      isA<Ok<SettingsEntity, PreferencesFailure>>()
          .having(
            (r) => r.value.environment,
            'environment',
            Environment.mainnet,
          )
          .having((r) => r.value.isDevModeEnabled, 'Experimental', isFalse),
    );
    final row = await database
        .customSelect(
          'SELECT environment, is_dev_mode_enabled FROM settings WHERE id = 1',
        )
        .getSingle();
    expect(row.read<String>('environment'), 'unknown');
    expect(row.read<int>('is_dev_mode_enabled'), 1);
  });

  test('an authorized but unknown network is invalid', () async {
    await saveSettings(true, true, environment: 'unknown');

    expect(
      await preferences.fetch(),
      isA<Err<SettingsEntity, PreferencesFailure>>().having(
        (r) => r.failure,
        'failure',
        isA<PreferencesInvalidFailure>(),
      ),
    );
  });

  for (final authorized in [false, true]) {
    test(
      'an unknown bitcoin unit is invalid with authorization=$authorized',
      () async {
        await saveSettings(authorized, authorized, bitcoinUnit: 'unknown');

        expect(
          await preferences.fetch(),
          isA<Err<SettingsEntity, PreferencesFailure>>().having(
            (r) => r.failure,
            'failure',
            isA<PreferencesInvalidFailure>(),
          ),
        );
      },
    );
  }

  for (final grantExperimental in [false, true]) {
    test('an already granted flag preserves testnet '
        'when granting Experimental=$grantExperimental', () async {
      await saveSettings(true, true);

      final result = grantExperimental
          ? await preferences.setIsDevMode(true)
          : await preferences.setIsSuperuser(true);
      expect(result, isA<Ok>());
      final row = await database.managers.ownerSettings.getSingle();
      expect(row.environment, 'testnet');
      expect(row.isSuperuser, isTrue);
      expect(row.isDevModeEnabled, isTrue);
    });
  }

  test(
    'a network selection cannot commit after authorization was revoked',
    () async {
      await saveSettings(true, true, environment: 'mainnet');
      expect(
        await preferences.readDeveloperEnvironment(),
        isA<Ok<DeveloperEnvironmentPreferences, PreferencesFailure>>()
            .having((r) => r.value.isSuperuser, 'Superuser', isTrue)
            .having((r) => r.value.isDevModeEnabled, 'Experimental', isTrue),
      );
      expect(await preferences.setIsSuperuser(false), isA<Ok>());

      final events = <Result<Environment, PreferencesFailure>>[];
      final subscription = preferences.environmentChangeStream.listen(
        events.add,
      );
      addTearDown(subscription.cancel);

      expect(
        await preferences.setEnvironment(Environment.testnet),
        isA<Err<void, PreferencesFailure>>().having(
          (r) => r.failure,
          'failure',
          isA<PreferencesEnvironmentUnauthorizedFailure>(),
        ),
      );
      final row = await database.managers.ownerSettings.getSingle();
      expect(row.environment, 'mainnet');
      expect(events, isEmpty);
    },
  );

  test('an authorized selection persists and announces testnet', () async {
    await saveSettings(true, true, environment: 'mainnet');
    final announcement = expectLater(
      preferences.environmentChangeStream,
      emits(
        isA<Ok<Environment, PreferencesFailure>>().having(
          (r) => r.value,
          'environment',
          Environment.testnet,
        ),
      ),
    );

    expect(await preferences.setEnvironment(Environment.testnet), isA<Ok>());
    await announcement;
    final row = await database.managers.ownerSettings.getSingle();
    expect(row.environment, 'testnet');
  });

  test(
    'enabling Experimental does not select a previously blocked network',
    () async {
      await saveSettings(true, false);

      expect(await preferences.setIsDevMode(true), isA<Ok>());
      final row = await database.managers.ownerSettings.getSingle();
      expect(row.environment, 'mainnet');
      expect(row.isDevModeEnabled, isTrue);
    },
  );

  test(
    'unlocking superuser does not select a previously blocked network',
    () async {
      await saveSettings(false, true);

      expect(await preferences.setIsSuperuser(true), isA<Ok>());
      final row = await database.managers.ownerSettings.getSingle();
      expect(row.environment, 'mainnet');
      expect(row.isSuperuser, isTrue);
      expect(row.isDevModeEnabled, isFalse);
    },
  );
}
