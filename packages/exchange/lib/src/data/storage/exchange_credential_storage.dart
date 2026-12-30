import '../../domain/exchange_environment.dart';

import 'dart:io';

import 'package:drift/drift.dart' show Variable;
import 'package:legacy_storage/coordination.dart';
import 'package:legacy_storage/legacy_storage.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/secrets.dart' show DatabaseKeys;

import '../../domain/exchange_basic_auth.dart';
import '../../domain/exchange_failure.dart';
import 'exchange_account_fingerprint.dart';
import 'exchange_database.dart';
import 'exchange_readiness.dart';
import 'exchange_store.dart';

/// Runtime access to the encrypted Exchange store. It exists only after the
/// cutover admitted the owner; it is never created or repaired here, so a
/// missing or unreadable store fails closed instead of starting a new session.
/// Every method throws an [Exception] on a storage error.
abstract interface class ExchangeCredentialStorage {
  /// Opens an admitted store. [admission] keeps the native handle tracked
  /// until [close]; the lifecycle gate frees the family for a later migration
  /// only after that handle is confirmed closed.
  static Future<Result<ExchangeCredentialStorage, ExchangeFailure>> open({
    required File file,
    required RuntimeAdmission admission,
  }) async => _admit(
    await ExchangeStore.open(file: file, admission: admission, existing: true),
  );

  /// Uses the fake keystore of the test isolate.
  static Future<Result<ExchangeCredentialStorage, ExchangeFailure>>
  openForTesting({
    required File file,
    required RuntimeAdmission admission,
    required DatabaseKeys keys,
  }) async => _admit(
    await ExchangeStore.openForTesting(
      file: file,
      admission: admission,
      keys: keys,
      existing: true,
    ),
  );

  /// The stored record exactly as written, or null when none is stored.
  Future<String?> readApiKeyRecord({required ExchangeEnvironment environment});

  /// Replaces the record, or removes it when [record] is null.
  Future<void> writeApiKeyRecord(
    String? record, {
    required ExchangeEnvironment environment,
  });

  Future<ExchangeBasicAuthValues> readBasicAuth();

  Future<void> writeBasicAuth({String? username, String? password});

  /// Basic Auth of Bull Bitcoin's regtest servers, both null when none is set.
  Future<ExchangeBasicAuthValues> readRegtestBasicAuth();

  Future<void> writeRegtestBasicAuth({String? username, String? password});

  /// Confirms the native close or throws, leaving the admission to retain it.
  Future<void> close();
}

Future<Result<ExchangeCredentialStorage, ExchangeFailure>> _admit(
  Result<ExchangeStore, LegacyImportFailure> opened,
) async {
  if (opened case Err()) {
    return const Err(ExchangeCredentialsUnavailableFailure());
  }
  final store = (opened as Ok<ExchangeStore, LegacyImportFailure>).value;
  final readiness = await readExchangeReadiness(store.database);
  final ready =
      readiness is Ok<OwnerReadiness, LegacyImportFailure> &&
      readiness.value != OwnerReadiness.pending;
  if (!ready) {
    try {
      await store.handle.close();
    } on Exception {
      // The admission still owns the unconfirmed native handle.
    }
    return const Err(ExchangeCredentialsUnavailableFailure());
  }
  return Ok(_StoredCredentialStorage(store));
}

/// Internal bridge exposing the single admitted [ExchangeStore] to order-cache
/// storage inside `packages/exchange` without widening the published
/// [ExchangeCredentialStorage] interface.
abstract interface class ExchangeStoreCarrier {
  ExchangeStore get exchangeStore;
}

final class _StoredCredentialStorage
    implements ExchangeCredentialStorage, ExchangeStoreCarrier {
  static const _settingsRow = 1;
  final ExchangeStore _store;

  const _StoredCredentialStorage(this._store);

  @override
  ExchangeStore get exchangeStore => _store;

  ExchangeDatabase get _db => _store.database;

  @override
  Future<String?> readApiKeyRecord({
    required ExchangeEnvironment environment,
  }) async {
    if (environment == ExchangeEnvironment.regtest) {
      return _readRegtest(_regtestApiKey);
    }
    final row = await _db
        .customSelect(
          'SELECT encoded_record FROM exchange_api_credentials '
          'WHERE environment = ?',
          variables: [Variable<String>(environment.name)],
        )
        .getSingleOrNull();
    if (row == null) throw const ExchangeStoreInvariantException();
    return row.readNullable<String>('encoded_record');
  }

  @override
  Future<void> writeApiKeyRecord(
    String? record, {
    required ExchangeEnvironment environment,
  }) async {
    final env = environment.name;
    await _db.transaction(() async {
      if (environment == ExchangeEnvironment.regtest) {
        // Most installs never use regtest: signing out leaves no trace of it.
        if (record == null && await _readRegtest(_regtestApiKey) == null) {
          return;
        }
        await _writeRegtest(_regtestApiKey, record);
      } else {
        final changed = await _db.customUpdate(
          'UPDATE exchange_api_credentials SET encoded_record = ? '
          'WHERE environment = ?',
          variables: [Variable<String>(record), Variable<String>(env)],
        );
        if (changed != 1) throw const ExchangeStoreInvariantException();
      }

      final existingCacheTables = await _existingCacheTables();
      if (existingCacheTables.isEmpty) {
        // Intermediate develop v1 DB without cache tables: nothing to wipe.
        return;
      }

      const wipeTargets = <String>[
        'exchange_order_cache',
        'exchange_limit_order_cache',
        'exchange_order_sync_state',
        'exchange_order_guards',
      ];
      for (final table in wipeTargets) {
        if (existingCacheTables.contains(table)) {
          await _db.customUpdate(
            'DELETE FROM $table WHERE environment = ?',
            variables: [Variable<String>(env)],
          );
        }
      }

      if (existingCacheTables.contains('exchange_cache_owner')) {
        final fingerprint = fingerprintOfCredentialRecord(record);
        await _db.customStatement(
          'INSERT INTO exchange_cache_owner '
          '(environment, owner_generation, account_fingerprint) '
          'VALUES (?, 1, ?) '
          'ON CONFLICT(environment) DO UPDATE SET '
          'owner_generation = owner_generation + 1, '
          'account_fingerprint = excluded.account_fingerprint',
          [env, fingerprint],
        );
      }
    });
  }

  Future<Set<String>> _existingCacheTables() async {
    final placeholders = List.filled(
      ExchangeDatabase.cacheTableNames.length,
      '?',
    ).join(', ');
    final rows = await _db
        .customSelect(
          "SELECT name FROM sqlite_master WHERE type = 'table' "
          'AND name IN ($placeholders)',
          variables: [
            for (final name in ExchangeDatabase.cacheTableNames)
              Variable<String>(name),
          ],
        )
        .get();
    return {for (final row in rows) row.read<String>('name')};
  }

  @override
  Future<ExchangeBasicAuthValues> readBasicAuth() async {
    final row = await _db
        .customSelect(
          'SELECT username, password FROM exchange_basic_auth '
          'WHERE settings_id = ?',
          variables: [const Variable<int>(_settingsRow)],
        )
        .getSingleOrNull();
    if (row == null) throw const ExchangeStoreInvariantException();
    return (
      username: row.readNullable<String>('username'),
      password: row.readNullable<String>('password'),
    );
  }

  @override
  Future<void> writeBasicAuth({String? username, String? password}) async {
    final changed = await _db.customUpdate(
      'UPDATE exchange_basic_auth SET username = ?, password = ? '
      'WHERE settings_id = ?',
      variables: [
        Variable<String>(username),
        Variable<String>(password),
        const Variable<int>(_settingsRow),
      ],
    );
    if (changed != 1) throw const ExchangeStoreInvariantException();
  }

  static const _regtestApiKey = 'api_key';
  static const _regtestUsername = 'username';
  static const _regtestPassword = 'password';

  @override
  Future<ExchangeBasicAuthValues> readRegtestBasicAuth() async => (
    username: await _readRegtest(_regtestUsername),
    password: await _readRegtest(_regtestPassword),
  );

  @override
  Future<void> writeRegtestBasicAuth({String? username, String? password}) =>
      _db.transaction(() async {
        await _writeRegtest(_regtestUsername, username);
        await _writeRegtest(_regtestPassword, password);
      });

  /// Outside the published schema, so an earlier app keeps opening this store.
  static const _createRegtestAccess =
      'CREATE TABLE IF NOT EXISTS exchange_regtest_access '
      '(name TEXT NOT NULL PRIMARY KEY, value TEXT NOT NULL)';

  Future<String?> _readRegtest(String name) async {
    final table = await _db
        .customSelect(
          "SELECT 1 FROM sqlite_master WHERE type = 'table' "
          "AND name = 'exchange_regtest_access'",
        )
        .getSingleOrNull();
    if (table == null) return null;
    final row = await _db
        .customSelect(
          'SELECT value FROM exchange_regtest_access WHERE name = ?',
          variables: [Variable<String>(name)],
        )
        .getSingleOrNull();
    return row?.read<String>('value');
  }

  Future<void> _writeRegtest(String name, String? value) async {
    await _db.customStatement(_createRegtestAccess);
    await _db.customStatement(
      'DELETE FROM exchange_regtest_access WHERE name = ?',
      [name],
    );
    if (value == null) return;
    await _db.customStatement(
      'INSERT INTO exchange_regtest_access (name, value) VALUES (?, ?)',
      [name, value],
    );
  }

  @override
  Future<void> close() => _store.handle.close();
}

/// The store lacks a row that admission guarantees.
final class ExchangeStoreInvariantException implements Exception {
  const ExchangeStoreInvariantException();
}
