import 'dart:io';

import 'package:bull_tor/tor.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:preferences/preferences.dart';
import 'package:preferences/testing.dart';
import 'package:primitives/primitives.dart';

const _insertSnowflake =
    'INSERT INTO settings (id, environment, bitcoin_unit, language, currency, '
    'hide_amounts, is_superuser, last_successful_tor_transport) '
    "VALUES (1, 'mainnet', 'sats', 'unitedStatesEnglish', 'USD', 0, 0, 'snowflake')";
final _recordedAt = DateTime.utc(2026, 12, 7, 9, 30, 15, 123);

void main() {
  late File file;

  setUp(() async {
    final directory = await Directory.systemTemp.createTemp('tor-memory-');
    addTearDown(() => directory.delete(recursive: true));
    file = File('${directory.path}/preferences.sqlite');
    await _withPreferences(file, (database, _) async {
      await database.customStatement(_insertSnowflake);
    });
  });

  test('a stored transport can be read without a timestamp', () async {
    await _withPreferences(file, (_, preferences) async {
      final settings = await _fetch(preferences);
      expect(settings.lastSuccessfulTorTransport, TorTransport.snowflake);
      expect(settings.lastSuccessfulTorTransportAt, isNull);
    });
  });

  test('a fresh transport and its UTC instant round-trip together', () async {
    await _withPreferences(file, (_, preferences) async {
      expect(
        await preferences.setLastSuccessfulTorTransport(
          TorTransport.direct,
          recordedAt: _recordedAt,
        ),
        isA<Ok>(),
      );
    });
    await _withPreferences(file, (_, preferences) async {
      final settings = await _fetch(preferences);
      expect(settings.lastSuccessfulTorTransport, TorTransport.direct);
      expect(settings.lastSuccessfulTorTransportAt, _recordedAt);
      expect(settings.lastSuccessfulTorTransportAt?.isUtc, isTrue);
    });
  });
}

Future<T> _withPreferences<T>(
  File file,
  Future<T> Function(PreferencesDatabase, Preferences) run,
) async {
  final database = PreferencesDatabase(NativeDatabase(file));
  final preferences = PreferencesTesting.fromDao(PreferencesDao(database));
  try {
    return await run(database, preferences);
  } finally {
    await preferences.close();
    await database.close();
  }
}

Future<SettingsEntity> _fetch(Preferences preferences) async =>
    switch (await preferences.fetch()) {
      Ok(:final value) => value,
      Err(:final failure) => fail('fetch failed: $failure'),
    };
