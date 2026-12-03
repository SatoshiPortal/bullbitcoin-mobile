import 'dart:io';
import 'dart:math' as math;

import 'package:bull_logger/bull_logger.dart';
import 'package:drift/drift.dart';
import 'package:legacy_storage/coordination.dart';
import 'package:legacy_storage/legacy_storage.dart';
import 'package:primitives/primitives.dart';
import 'package:sqlite3/sqlite3.dart';

import '../crypto/access_verifier.dart';
import '../domain/domain.dart';
import 'encrypted_database.dart' show databaseFileProblemOf;
import 'inventory_store.dart';
import 'owner_keychain.dart';
import 'secret_repository.dart';
import 'secrets_database.dart';
import 'view_format.dart';
import 'secrets_database.drift.dart';

const defaultViewId = 'all';
const initialCredentialId = 'initial-credential';
const _imported = 'split-v1/secrets';
const _fresh = 'fresh-v1/secrets';
const _importedWithAccess = 'split-v1/secrets/access-v2';
const _freshWithAccess = 'fresh-v1/secrets/access-v2';

/// Receipts a retirement accepts: the source-wallet access policy was evaluated
/// and its result reconciled into the encrypted store. This does not mean a
/// credential was imported: a source with no wallet row imports a clean access
/// state, and the receipt must still not schedule a keychain reconciliation.
const importedWithAccessReceipt = _importedWithAccess;
const freshWithAccessReceipt = _freshWithAccess;

typedef _LegacyAccessSnapshot = ({
  String? pin,
  int failedAttempts,
  int? lockedUntil,
});

/// Foreground participant for the wallet inventory, the derivation registry and
/// the first access view. The receipt commits with all three projections.
final class SecretsImport implements LegacyImportParticipant {
  final File _file;

  SecretsImport({required this._file});

  @override
  String get ownerId => 'secrets';

  /// A refused access throws instead of reading as absent, so the coordinator
  /// reports an I/O failure and never a lost inventory.
  @override
  Future<bool> hasState() async {
    for (final suffix in const [
      '',
      '-wal',
      '-shm',
      '-journal',
      '.retire-pending',
    ]) {
      if (_lengthIfPresent(File('${_file.path}$suffix')) != null) return true;
    }
    return false;
  }

  @override
  Future<Result<PreparedOwner, LegacyImportFailure>> prepare(
    ExclusiveAdmission admission,
    OwnerOrigin origin,
  ) async => (await InventoryStore.open(
    _file,
    admission,
    existing: false,
    adaptEarlyV1: true,
  )).map(_PreparedInventory.new).mapErr(_mapOpenFailure);

  @override
  Future<Result<OwnerReadiness, LegacyImportFailure>> inspect(
    LifecycleAdmission admission,
  ) async {
    final opened = await InventoryStore.open(_file, admission, existing: true);
    switch (opened) {
      case Err(:final failure):
        // The owner is admitted by now: its own data is what failed.
        return Err(_admittedOpenFailure(failure));
      case Ok(:final value):
        try {
          return await readInventoryReadiness(value.database, admitted: true);
        } finally {
          await value.close();
        }
    }
  }

  static LegacyImportFailure _mapOpenFailure(DatabaseOpenFailure failure) =>
      switch (failure) {
        DatabaseNotReady() ||
        DatabaseKeyUnavailable(
          reason: DatabaseKeyProblem.locked,
        ) => const LegacyImportDeferred(),
        _ => const LegacyImportUnavailable(),
      };

  /// Only [inspect] knows the owner was admitted, so only it may say the data
  /// is lost. [prepare] still holds the legacy source and keeps the plain
  /// mapping.
  static LegacyImportFailure _admittedOpenFailure(DatabaseOpenFailure failure) {
    LegacyImportFailure owner(LegacyOwnerFailureCause cause) =>
        LegacyOwnerFailure('secrets', cause);
    return switch (failure) {
      DatabaseKeyUnavailable(reason: DatabaseKeyProblem.locked) => owner(
        LegacyOwnerFailureCause.keystoreLocked,
      ),
      DatabaseKeyUnavailable(
        reason: DatabaseKeyProblem.missing || DatabaseKeyProblem.corrupt,
      ) =>
        owner(LegacyOwnerFailureCause.keyLost),
      DatabaseFileUnavailable(reason: DatabaseFileProblem.unreadable) => owner(
        LegacyOwnerFailureCause.unreadable,
      ),
      DatabaseFileUnavailable(reason: DatabaseFileProblem.missing) => owner(
        LegacyOwnerFailureCause.missingAfterAdmission,
      ),
      DatabaseFileUnavailable(reason: DatabaseFileProblem.schemaMismatch) =>
        owner(LegacyOwnerFailureCause.unsupportedSchema),
      DatabaseFileUnavailable(reason: DatabaseFileProblem.contended) => owner(
        LegacyOwnerFailureCause.contention,
      ),
      _ => _mapOpenFailure(failure),
    };
  }
}

/// [admitted] says the owner already passed admission, so unreadable content
/// is lost data rather than an import that has not finished.
///
/// A terminal receipt is only believed when the layout of the views is one
/// this build supports, so no admission, replay or retirement rests on a
/// receipt over a layout it cannot read. An empty file stays pending.
/// [checkLayout] is false only for the opener, which reports the layout with
/// its own typed failure.
Future<Result<OwnerReadiness, LegacyImportFailure>> readInventoryReadiness(
  SecretsDatabase database, {
  bool admitted = false,
  bool checkLayout = true,
}) async {
  try {
    final rows = await database
        .customSelect('SELECT import_receipt AS receipt FROM access_state')
        .get();
    if (rows.length > 1) return const Err(LegacyImportVerificationFailed());
    final receipt = rows.isEmpty ? null : rows.single.read<String>('receipt');
    final Result<OwnerReadiness, LegacyImportFailure> readiness =
        switch (receipt) {
          null => const Ok<OwnerReadiness, LegacyImportFailure>(
            OwnerReadiness.pending,
          ),
          _imported || _importedWithAccess => const Ok(OwnerReadiness.imported),
          _fresh || _freshWithAccess => const Ok(OwnerReadiness.initialized),
          _ => const Err<OwnerReadiness, LegacyImportFailure>(
            LegacyImportVerificationFailed(),
          ),
        };
    final terminal = switch (readiness) {
      Ok(value: OwnerReadiness.imported || OwnerReadiness.initialized) => true,
      _ => false,
    };
    if (checkLayout &&
        terminal &&
        await checkSupportedViewFormat(database) is Err) {
      return const Err(LegacyImportVerificationFailed());
    }
    return readiness;
  } on SqliteException catch (error) {
    return Err(
      admitted ? _admittedReadFailure(error) : const LegacyImportUnavailable(),
    );
  }
}

// Only a missing path is absent: any other error propagates.
int? _lengthIfPresent(File file) {
  try {
    return file.lengthSync();
  } on PathNotFoundException {
    return null;
  }
}

/// Older versions admitted the inventory while Access still wrote to the
/// keychain. Reconcile access once, before publishing a foreground session.
Future<Result<void, LegacyImportFailure>> reconcileInventoryAccess(
  SecretsDatabase database,
) async {
  try {
    return await database.transaction(() async {
      // Serialize reconciliation with other access writers before reading.
      await database.customStatement(
        'UPDATE access_state SET singleton = singleton WHERE singleton = 1 '
        'AND import_receipt IN (?, ?)',
        [_imported, _fresh],
      );
      final state = await database
          .select(database.accessState)
          .getSingleOrNull();
      if (state == null) return const Err(LegacyImportVerificationFailed());
      final receipt = switch (state.importReceipt) {
        _imported => _importedWithAccess,
        _fresh => _freshWithAccess,
        _importedWithAccess || _freshWithAccess => null,
        _ => throw const _VerificationRejected(),
      };
      if (receipt == null) return const Ok(null);

      final legacy = await _PreparedInventory.readLegacyAccess();
      if (legacy case Err(:final failure)) return Err(failure);
      final snapshot =
          (legacy as Ok<_LegacyAccessSnapshot, LegacyImportFailure>).value;
      var next = state.copyWith(importReceipt: receipt);
      if (snapshot.pin case final String pin) {
        final view = database.select(database.views)
          ..where((row) => row.id.equals(defaultViewId));
        final currentView = await view.getSingleOrNull();
        if (currentView == null) throw const _VerificationRejected();
        // A fresh receipt never imported a credential. Any existing PIN
        // there was explicitly set through the live inventory.
        if (state.importReceipt != _fresh || currentView.credentialId == null) {
          await _writeInitialCredential(database, pin);
          await (database.update(
            database.views,
          )..where((row) => row.id.equals(defaultViewId))).write(
            const ViewsCompanion(credentialId: Value(initialCredentialId)),
          );
          if ((await view.getSingleOrNull())?.credentialId !=
              initialCredentialId) {
            throw const _VerificationRejected();
          }
          final deadline = switch ((state.lockedUntil, snapshot.lockedUntil)) {
            (final int current, final int historical) => math.max(
              current,
              historical,
            ),
            (final current, final historical) => current ?? historical,
          };
          next = next.copyWith(
            failedAttempts: math.max(
              state.failedAttempts,
              snapshot.failedAttempts,
            ),
            lockedUntil: Value(deadline),
          );
        }
      }
      await database.update(database.accessState).replace(next);
      final written = await database
          .select(database.accessState)
          .getSingleOrNull();
      if (written != next) {
        throw const _VerificationRejected();
      }
      return const Ok(null);
    });
  } on _VerificationRejected {
    return const Err(LegacyImportVerificationFailed());
  } on SqliteException catch (error) {
    // Reconciliation runs on an admitted inventory: keep what the engine said.
    return Err(_admittedReadFailure(error));
  }
}

LegacyImportFailure _admittedReadFailure(SqliteException error) =>
    switch (databaseFileProblemOf(error)) {
      DatabaseFileProblem.unreadable => const LegacyOwnerFailure(
        'secrets',
        LegacyOwnerFailureCause.unreadable,
      ),
      DatabaseFileProblem.contended => const LegacyOwnerFailure(
        'secrets',
        LegacyOwnerFailureCause.contention,
      ),
      _ => const LegacyImportUnavailable(),
    };

Future<void> _writeInitialCredential(
  SecretsDatabase database,
  String pin,
) async {
  final salt = AccessVerifier.newSalt();
  final verifier = await AccessVerifier.derive(pin, salt);
  try {
    await database
        .into(database.credentials)
        .insertOnConflictUpdate(
          CredentialsCompanion.insert(
            id: initialCredentialId,
            scheme: AccessVerifier.scheme,
            salt: salt,
            params: AccessVerifier.params,
            verifier: verifier,
          ),
        );
    final written = await (database.select(
      database.credentials,
    )..where((row) => row.id.equals(initialCredentialId))).getSingleOrNull();
    if (written == null ||
        !AccessVerifier.supports(
          storedScheme: written.scheme,
          storedParams: written.params,
          salt: written.salt,
          verifier: written.verifier,
        ) ||
        !AccessVerifier.equals(verifier, written.verifier) ||
        !salt.indexed.every((entry) => written.salt[entry.$1] == entry.$2)) {
      throw const _VerificationRejected();
    }
  } finally {
    verifier.fillRange(0, verifier.length, 0);
  }
}

final class _PreparedInventory implements PreparedOwner {
  final InventoryStore _store;

  _PreparedInventory(this._store);

  SecretsDatabase get _database => _store.database;

  @override
  Future<Result<void, LegacyImportFailure>> importLegacy(LegacySource source) =>
      _initialize(source);

  @override
  Future<Result<void, LegacyImportFailure>> initializeFresh() =>
      _initialize(null);

  Future<Result<void, LegacyImportFailure>> _initialize(
    LegacySource? source,
  ) async {
    final expected = source == null
        ? OwnerReadiness.initialized
        : OwnerReadiness.imported;
    try {
      return await _database.transaction(() async {
        final readiness = await receipt();
        switch (readiness) {
          case Err(:final failure):
            return Err(failure);
          case Ok(:final value) when value == expected:
            return const Ok(null);
          case Ok(value: OwnerReadiness.pending):
            break;
          case Ok():
            return const Err(LegacyImportVerificationFailed());
        }

        for (final table in _database.allTables) {
          final rows = await _database
              .customSelect('SELECT 1 FROM ${table.actualTableName} LIMIT 1')
              .get();
          if (rows.isNotEmpty) throw const _VerificationRejected();
        }

        final secretIds = await _storedSecretIds();
        if (secretIds case Err(:final failure)) return Err(failure);

        // The iOS keychain may survive a reinstall. Only import its access
        // protection when the source held a wallet row, whatever its class.
        _LegacyAccessSnapshot access = (
          pin: null,
          failedAttempts: 0,
          lockedUntil: null,
        );
        if (source != null && await _copyLegacy(source)) {
          switch (await readLegacyAccess()) {
            case Ok(:final value):
              access = value;
            case Err(:final failure):
              throw _LegacyAccessReadFailed(failure);
          }
        }

        final pin = access.pin;
        final credentialId = pin == null ? null : initialCredentialId;
        if (pin != null) await _writeInitialCredential(_database, pin);
        await _database
            .into(_database.views)
            .insert(
              ViewsCompanion.insert(
                id: defaultViewId,
                name: 'All',
                credentialId: Value(credentialId),
              ),
            );
        final view = await _database.select(_database.views).getSingleOrNull();
        if (view == null ||
            view.id != defaultViewId ||
            view.credentialId != credentialId ||
            !view.backgroundEnabled) {
          throw const _VerificationRejected();
        }
        await _database.customStatement(
          '''
          INSERT INTO view_members (view_id, member)
          SELECT DISTINCT ?, CASE
            WHEN secret_fingerprint IS NULL THEN 'wallet:' || id
            ELSE 'secret:' || secret_fingerprint
          END
          FROM wallets
          UNION
          SELECT ?, 'secret:' || parent_fingerprint FROM derivations
        ''',
          [defaultViewId, defaultViewId],
        );
        if (secretIds case Ok(:final value)) {
          await _database.batch((batch) {
            batch.insertAll(_database.viewMembers, [
              for (final id in value)
                ViewMembersCompanion.insert(
                  viewId: defaultViewId,
                  member: 'secret:$id',
                ),
            ], mode: InsertMode.insertOrIgnore);
          });
        }
        final importReceipt = source == null
            ? _freshWithAccess
            : _importedWithAccess;
        await _database
            .into(_database.accessState)
            .insert(
              AccessStateCompanion.insert(
                singleton: const Value(1),
                failedAttempts: access.failedAttempts,
                lockedUntil: Value(access.lockedUntil),
                importReceipt: importReceipt,
              ),
            );
        final state = await _database
            .select(_database.accessState)
            .getSingleOrNull();
        if (state == null ||
            state.singleton != 1 ||
            state.failedAttempts != access.failedAttempts ||
            state.lockedUntil != access.lockedUntil ||
            state.importReceipt != importReceipt) {
          throw const _VerificationRejected();
        }
        return const Ok(null);
      });
    } on _LegacyAccessReadFailed catch (error) {
      return Err(error.failure);
    } on _VerificationRejected {
      return const Err(LegacyImportVerificationFailed());
    } on _WrongSchema {
      return const Err(LegacySourceSchemaMismatch());
    } on SqliteException {
      return const Err(LegacyImportUnavailable());
    } on FileSystemException {
      return const Err(LegacyImportUnavailable());
    }
  }

  Future<bool> _copyLegacy(LegacySource source) async {
    if (source.schemaVersion != splitV1SourceSchemaVersion) {
      throw const _WrongSchema();
    }
    final legacy = sqlite3.open(source.file.path, mode: OpenMode.readOnly);
    try {
      legacy.execute('BEGIN');
      if (legacy.userVersion != source.schemaVersion) {
        throw const _WrongSchema();
      }
      // One read transaction covers the source count, the shared partition and
      // the copied rows: the classification cannot disagree with what is
      // copied, and every source wallet is accounted for exactly once.
      final sourceWallets =
          legacy
                  .select('SELECT COUNT(*) AS total FROM wallet_metadatas')
                  .single['total']
              as int;
      final LegacyWalletPartition partition;
      try {
        partition = readLegacyWalletPartition(legacy);
      } on FormatException {
        // Unreadable evidence fails closed: no wallet is promoted.
        throw const _VerificationRejected();
      }
      if (partition.classes.length != sourceWallets) {
        throw const _VerificationRejected();
      }
      final imported = await _copyAdmittedWallets(
        legacy,
        partition.admittedIds,
      );
      if (imported != partition.admittedIds.length ||
          sourceWallets !=
              imported +
                  partition.excludedIds.length +
                  partition.quarantinedIds.length) {
        throw const _VerificationRejected();
      }
      await _copy(
        legacy,
        destination: 'derivations',
        columns: 'parent_fingerprint,path,application,status,alias',
        query: '''
          SELECT xprv_fingerprint, path, application, status, alias
          FROM bip85_derivations ORDER BY xprv_fingerprint, path
        ''',
        order: 'parent_fingerprint,path',
      );
      // Access protection follows the source wallet rows, admitted or not: an
      // install that only held excluded or quarantined wallets still chose a
      // PIN, and losing it here would lock nothing but hide its history.
      return sourceWallets > 0;
    } finally {
      legacy.close();
    }
  }

  /// Copies only the wallets the shared partition admits, keeping original
  /// stored values, including unknown enum text and the spelling of
  /// descriptors and timestamps. Ids are bound, never interpolated, and each
  /// copied row is verified against its source row.
  Future<int> _copyAdmittedWallets(
    Database legacy,
    Set<String> admittedIds,
  ) async {
    const columns =
        'id,secret_fingerprint,master_fingerprint,signer,network,xpub,'
        'external_descriptor,internal_descriptor,label,birthday,is_default';
    final ids = admittedIds.toList()..sort();
    // SQLite has no empty IN list: no admitted wallet copies no row.
    final rows = ids.isEmpty
        ? <Row>[]
        : legacy.select(
            'SELECT id, CASE WHEN signer = \'local\' THEN master_fingerprint '
            'END, master_fingerprint, signer, network, xpub, '
            'external_public_descriptor, internal_public_descriptor, '
            'label, birthday, is_default FROM wallet_metadatas '
            'WHERE id IN (${List.filled(ids.length, '?').join(',')}) '
            'ORDER BY id',
            ids,
          );
    await _insertAndVerify(
      rows,
      destination: 'wallets',
      columns: columns,
      order: 'id',
    );
    return rows.length;
  }

  Future<int> _copy(
    Database legacy, {
    required String destination,
    required String columns,
    required String query,
    required String order,
  }) async {
    final rows = legacy.select(query);
    await _insertAndVerify(
      rows,
      destination: destination,
      columns: columns,
      order: order,
    );
    return rows.length;
  }

  /// Inserts [rows] verbatim, then re-reads the destination to prove no value
  /// was rewritten.
  Future<void> _insertAndVerify(
    List<Row> rows, {
    required String destination,
    required String columns,
    required String order,
  }) async {
    final placeholders = List.filled(columns.split(',').length, '?').join(',');
    for (final row in rows) {
      await _database.customStatement(
        'INSERT INTO $destination ($columns) VALUES ($placeholders)',
        row.values.toList(),
      );
    }
    final copy = await _database
        .customSelect('SELECT $columns FROM $destination ORDER BY $order')
        .get();
    if (rows.length != copy.length) throw const _VerificationRejected();
    for (var index = 0; index < rows.length; index++) {
      final original = rows[index].values.iterator;
      final inserted = copy[index].data.values;
      for (final value in inserted) {
        if (!original.moveNext() || original.current != value) {
          throw const _VerificationRejected();
        }
      }
      if (original.moveNext()) throw const _VerificationRejected();
    }
  }

  Future<Result<Set<String>, LegacyImportFailure>> _storedSecretIds() async {
    switch (await SecretRepository().describeAll()) {
      case Err(failure: KeystoreLockedFailure()):
        return const Err(LegacyImportDeferred());
      case Err():
        return const Err(LegacyImportUnavailable());
      case Ok(value: final listing):
        final ids = {for (final secret in listing.secrets) secret.id.hex};
        for (final entry in listing.unreadable) {
          final id = entry.id;
          if (id == null) {
            log.warning('Secrets import skipped a malformed seed key');
            continue;
          }
          ids.add(id.hex);
        }
        return Ok(ids);
    }
  }

  static Future<Result<_LegacyAccessSnapshot, LegacyImportFailure>>
  readLegacyAccess() async {
    final keychain = OwnerKeychain();
    final values = <OwnerKey, String?>{};
    for (final key in [OwnerKey.pin, OwnerKey.attempts, OwnerKey.lockedUntil]) {
      switch (await keychain.read(key)) {
        case Ok(:final value):
          values[key] = value;
        case Err(failure: KeystoreLockedFailure()):
          return const Err(LegacyImportDeferred());
        case Err():
          return const Err(LegacyImportUnavailable());
      }
    }
    final rawAttempts = values[OwnerKey.attempts];
    final rawLock = values[OwnerKey.lockedUntil];
    final attempts = rawAttempts == null ? 0 : int.tryParse(rawAttempts);
    final lock = rawLock == null ? null : int.tryParse(rawLock);
    const maxEpoch = 8640000000000000;
    if (attempts == null ||
        attempts < 0 ||
        (rawLock != null &&
            (lock == null || lock < -maxEpoch || lock > maxEpoch))) {
      return const Err(LegacyImportVerificationFailed());
    }
    return Ok((
      pin: values[OwnerKey.pin],
      failedAttempts: attempts,
      lockedUntil: lock,
    ));
  }

  @override
  Future<Result<OwnerReadiness, LegacyImportFailure>> receipt() =>
      readInventoryReadiness(_database);

  @override
  Future<Result<void, LegacyImportFailure>> close() async {
    try {
      await _store.close();
      return const Ok(null);
    } on Exception {
      return const Err(LegacyImportUnavailable());
    }
  }
}

final class _VerificationRejected implements Exception {
  const _VerificationRejected();
}

final class _WrongSchema implements Exception {
  const _WrongSchema();
}

final class _LegacyAccessReadFailed implements Exception {
  final LegacyImportFailure failure;

  const _LegacyAccessReadFailed(this.failure);
}
