import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:preferences/preferences.dart';
import 'package:preferences/testing.dart';
import 'package:primitives/primitives.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late PreferencesDatabase database;
  late Preferences preferences;

  Future<void> settings({
    String environment = 'mainnet',
    bool superuser = false,
    bool developer = false,
  }) async {
    await database.customStatement(
      'INSERT INTO settings (id, environment, bitcoin_unit, language, '
      'currency, hide_amounts, is_superuser, is_dev_mode_enabled) '
      'VALUES (1, ?, ?, ?, ?, 0, ?, ?)',
      [environment, 'sats', 'unitedStatesEnglish', 'USD', superuser, developer],
    );
  }

  setUp(() async {
    database = PreferencesDatabase(NativeDatabase.memory());
    preferences = PreferencesTesting.fromDao(PreferencesDao(database));
  });

  tearDown(() async {
    await database.close();
  });

  const serverA = 'http://a.onion';
  const serverB = 'http://b.onion';

  test('consent for one server never applies to another', () async {
    await settings();
    final uriA = Uri.parse(serverA);
    final uriB = Uri.parse(serverB);
    expect(
      await preferences.recoverBull.setPermission(
        true,
        server: uriA,
        environment: Environment.mainnet,
      ),
      isA<Ok<void, PreferencesFailure>>(),
    );
    expect(
      await preferences.recoverBull.read(
        server: uriA,
        inheritsHistoricalConsent: true,
      ),
      isA<Ok<bool?, PreferencesFailure>>().having((r) => r.value, 'A', true),
    );
    expect(
      await preferences.recoverBull.read(
        server: uriB,
        inheritsHistoricalConsent: false,
      ),
      isA<Ok<bool?, PreferencesFailure>>().having((r) => r.value, 'B', false),
    );
  });

  test('revisions increment per server URL', () async {
    await settings();
    final uriA = Uri.parse(serverA);
    for (var revision = 1; revision <= 3; revision++) {
      expect(
        await preferences.recoverBull.setPermission(
          revision.isOdd,
          server: uriA,
          environment: Environment.mainnet,
        ),
        isA<Ok<void, PreferencesFailure>>(),
      );
      expect(
        await preferences.recoverBull.readState(
          server: uriA,
          inheritsHistoricalConsent: true,
        ),
        isA<Ok<({bool granted, int revision})?, PreferencesFailure>>().having(
          (r) => r.value?.revision,
          'revision',
          revision,
        ),
      );
    }
  });

  test('a custom server never inherits the historical consent', () async {
    await settings();
    await database.customStatement(
      'INSERT INTO recoverbull (id, is_permission_granted) VALUES (1, 1)',
    );
    expect(
      await preferences.recoverBull.read(
        server: Uri.parse(serverA),
        inheritsHistoricalConsent: true,
      ),
      isA<Ok<bool?, PreferencesFailure>>().having(
        (r) => r.value,
        'default fallback',
        true,
      ),
    );
    expect(
      await preferences.recoverBull.read(
        server: Uri.parse(serverB),
        inheritsHistoricalConsent: false,
      ),
      isA<Ok<bool?, PreferencesFailure>>().having(
        (r) => r.value,
        'custom server',
        false,
      ),
    );
  });

  test('an explicit refusal wins over the historical consent', () async {
    await settings();
    await database.customStatement(
      'INSERT INTO recoverbull (id, is_permission_granted) VALUES (1, 1)',
    );
    final server = Uri.parse(serverA);
    expect(
      await preferences.recoverBull.setPermission(
        false,
        server: server,
        environment: Environment.mainnet,
      ),
      isA<Ok<void, PreferencesFailure>>(),
    );
    expect(
      await preferences.recoverBull.read(
        server: server,
        inheritsHistoricalConsent: true,
      ),
      isA<Ok<bool?, PreferencesFailure>>().having(
        (r) => r.value,
        'refusal',
        false,
      ),
    );
  });

  test('regtest consent requires the developer authorization', () async {
    await settings(environment: 'regtest');
    final server = Uri.parse(serverA);
    expect(
      await preferences.recoverBull.setPermission(
        true,
        server: server,
        environment: Environment.regtest,
      ),
      isA<Err<void, PreferencesFailure>>().having(
        (r) => r.failure,
        'failure',
        isA<PreferencesContextChangedFailure>(),
      ),
    );
    await database.close();
    database = PreferencesDatabase(NativeDatabase.memory());
    preferences = PreferencesTesting.fromDao(PreferencesDao(database));
    await settings(environment: 'regtest', superuser: true, developer: true);
    expect(
      await preferences.recoverBull.setPermission(
        true,
        server: server,
        environment: Environment.regtest,
      ),
      isA<Ok<void, PreferencesFailure>>(),
    );
  });

  test('a write for an inactive environment refuses', () async {
    await settings(environment: 'mainnet');
    expect(
      await preferences.recoverBull.setPermission(
        true,
        server: Uri.parse(serverA),
        environment: Environment.testnet,
      ),
      isA<Err<void, PreferencesFailure>>().having(
        (r) => r.failure,
        'failure',
        isA<PreferencesContextChangedFailure>(),
      ),
    );
  });

  test(
    'consent follows the effective network of unauthorized testnet',
    () async {
      await settings(environment: 'testnet');
      final server = Uri.parse(serverA);

      expect(
        await preferences.recoverBull.setPermission(
          true,
          server: server,
          environment: Environment.testnet,
        ),
        isA<Err<void, PreferencesFailure>>().having(
          (r) => r.failure,
          'failure',
          isA<PreferencesContextChangedFailure>(),
        ),
      );
      expect(
        await preferences.recoverBull.setPermission(
          true,
          server: server,
          environment: Environment.mainnet,
        ),
        isA<Ok<void, PreferencesFailure>>(),
      );
    },
  );

  for (final authorized in [false, true]) {
    test('consent for mainnet with an unknown saved network '
        'and authorization=$authorized', () async {
      await settings(
        environment: 'unknown',
        superuser: authorized,
        developer: authorized,
      );

      final result = await preferences.recoverBull.setPermission(
        true,
        server: Uri.parse(serverA),
        environment: Environment.mainnet,
      );

      if (authorized) {
        expect(
          result,
          isA<Err<void, PreferencesFailure>>().having(
            (r) => r.failure,
            'failure',
            isA<PreferencesContextChangedFailure>(),
          ),
        );
      } else {
        expect(result, isA<Ok<void, PreferencesFailure>>());
      }
    });
  }
}
