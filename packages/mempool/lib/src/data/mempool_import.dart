import 'dart:convert';
import 'dart:io';

import 'package:legacy_storage/coordination.dart';
import 'package:legacy_storage/legacy_storage.dart';
import 'package:meta/meta.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/secrets.dart';
import 'package:sqlite3/sqlite3.dart' show Database, SqliteException;

import 'mempool_database.dart';
import 'mempool_network_code.dart';
import 'mempool_seeds.dart';
import 'mempool_store.dart';

const mempoolImportReceipt = 'split-v1/mempool';
const mempoolFreshReceipt = 'fresh-v1/mempool';

final class MempoolImport implements LegacyImportParticipant {
  final File file;
  final List<String> defaultServers;
  final DatabaseKeys? testingKeys;
  final Future<void> Function(String)? checkpoint;
  final bool retainRuntimeStore;
  final _verifiedStores = Expando<MempoolStore>();

  MempoolImport({
    required this.file,
    required List<String> defaultServers,
    this.testingKeys,
    this.checkpoint,
    this.retainRuntimeStore = false,
  }) : defaultServers = List.unmodifiable(defaultServers) {
    if (defaultServers.length != 4) {
      throw ArgumentError('Four networks required');
    }
  }

  @override
  String get ownerId => 'mempool';

  @override
  Future<bool> hasState() async => [
    '',
    '-wal',
    '-shm',
    '-journal',
    '.retire-pending',
  ].any((suffix) => File('${file.path}$suffix').existsSync());

  @override
  Future<Result<PreparedOwner, LegacyImportFailure>> prepare(
    ExclusiveAdmission admission,
    OwnerOrigin origin,
  ) async {
    final store = await MempoolStore.open(
      file,
      admission,
      existing: false,
      testingKeys: testingKeys,
    );
    return switch (store) {
      Ok(:final value) => Ok(
        _PreparedMempool(value, defaultServers, checkpoint),
      ),
      Err(failure: DatabaseNotReady()) => const Err(LegacyImportDeferred()),
      Err(failure: DatabaseKeyUnavailable(reason: DatabaseKeyProblem.locked)) =>
        const Err(LegacyImportDeferred()),
      Err() => const Err(LegacyImportUnavailable()),
    };
  }

  @override
  Future<Result<OwnerReadiness, LegacyImportFailure>> inspect(
    LifecycleAdmission admission,
  ) async {
    final opened = await MempoolStore.open(
      file,
      admission,
      existing: true,
      testingKeys: testingKeys,
    );
    if (opened case Err(:final failure)) {
      return failure is DatabaseNotReady ||
              failure is DatabaseKeyUnavailable &&
                  failure.reason == DatabaseKeyProblem.locked
          ? const Err(LegacyImportDeferred())
          : const Err(LegacyImportUnavailable());
    }
    final store = (opened as Ok<MempoolStore, DatabaseOpenFailure>).value;
    var retained = false;
    try {
      final readiness = await readMempoolReadiness(store.database);
      if (retainRuntimeStore &&
          admission is RuntimeAdmission &&
          readiness is Ok<OwnerReadiness, LegacyImportFailure> &&
          readiness.value != OwnerReadiness.pending) {
        // The admission still owns the handle, including on a later
        // participant's failure. Only its successful caller can take it.
        _verifiedStores[admission] = store;
        retained = true;
      }
      return readiness;
    } finally {
      if (!retained) await store.handle.close();
    }
  }

  @internal
  MempoolStore? takeRuntimeStore(RuntimeAdmission admission) {
    if (!admission.isOpen) return null;
    final store = _verifiedStores[admission];
    _verifiedStores[admission] = null;
    return store;
  }
}

Future<Result<OwnerReadiness, LegacyImportFailure>> readMempoolReadiness(
  MempoolDatabase database,
) async {
  final imported = await hasLegacyImportReceipt(database, mempoolImportReceipt);
  final fresh = await hasLegacyImportReceipt(database, mempoolFreshReceipt);
  if (imported case Ok(value: final hasImport)) {
    if (fresh case Ok(value: final hasFresh)) {
      if (hasImport && hasFresh) {
        return const Err(LegacyImportVerificationFailed());
      }
      return Ok(
        hasImport
            ? OwnerReadiness.imported
            : hasFresh
            ? OwnerReadiness.initialized
            : OwnerReadiness.pending,
      );
    }
  }
  return const Err(LegacyImportUnavailable());
}

final class _PreparedMempool implements PreparedOwner {
  final MempoolStore store;
  final List<String> defaults;
  final Future<void> Function(String)? checkpoint;

  const _PreparedMempool(this.store, this.defaults, this.checkpoint);

  @override
  Future<Result<void, LegacyImportFailure>> importLegacy(
    LegacySource source,
  ) async {
    final result = await importLegacyDatabase(
      id: mempoolImportReceipt,
      source: source.file,
      sourceSchemaVersion: source.schemaVersion,
      destination: store.database,
      copyAndVerify: (source) async {
        final fresh = await hasLegacyImportReceipt(
          store.database,
          mempoolFreshReceipt,
        );
        if (fresh is! Ok<bool, LegacyImportFailure> || fresh.value) {
          return false;
        }
        // Settings keep the legacy vocabulary verbatim, including values this
        // build does not know, so a downgrade never loses a stored choice.
        if (!await _copySettings(source)) return false;
        // Servers change representation: the two legacy booleans become one
        // chain-qualified code. Verified by key, never by row order, because
        // the two orderings differ.
        if (!await _copyServers(source)) return false;
        await checkpoint?.call('import-verify');
        return true;
      },
    );
    if (result is Ok<void, LegacyImportFailure>) {
      await checkpoint?.call('import-commit');
    }
    return result;
  }

  static const _settingsTable = 'mempool_settings';
  static const _settingsColumns = 'network,use_for_fee_estimation';
  static const _serversTable = 'mempool_servers';
  static const _serversColumns = 'url,network,is_custom,enable_ssl';
  static const _legacyServersColumns =
      'url,is_testnet,is_liquid,is_custom,enable_ssl';

  Future<bool> _copySettings(Database source) async {
    final originals = source.select(
      'SELECT $_settingsColumns FROM $_settingsTable ORDER BY $_settingsColumns',
    );
    for (final row in originals) {
      await store.database.customStatement(
        'INSERT INTO $_settingsTable ($_settingsColumns) VALUES (?, ?)',
        row.values.toList(),
      );
    }
    await checkpoint?.call('import-settings-rows');
    final copied = await store.database
        .customSelect(
          'SELECT $_settingsColumns FROM $_settingsTable '
          'ORDER BY $_settingsColumns',
        )
        .get();
    if (copied.length != originals.length) return false;
    for (var index = 0; index < originals.length; index++) {
      if (jsonEncode(originals[index].values.toList()) !=
          jsonEncode(copied[index].data.values.toList())) {
        return false;
      }
    }
    return true;
  }

  Future<bool> _copyServers(Database source) async {
    final originals = source.select(
      'SELECT $_legacyServersColumns FROM $_serversTable',
    );
    final expected =
        <(String, String), ({Object? isCustom, Object? enableSsl})>{};
    for (final row in originals) {
      final isTestnet = _legacyFlag(row['is_testnet']);
      final isLiquid = _legacyFlag(row['is_liquid']);
      if (isTestnet == null || isLiquid == null) return false;
      final code = _legacyNetworkCode(isTestnet: isTestnet, isLiquid: isLiquid);
      final key = (row['url'] as String, code.code);
      if (expected.containsKey(key)) {
        // Two legacy rows for one (url, network) cannot be represented.
        return false;
      }
      expected[key] = (
        isCustom: row['is_custom'],
        enableSsl: row['enable_ssl'],
      );
    }

    for (final entry in expected.entries) {
      await store.database.customStatement(
        'INSERT INTO $_serversTable ($_serversColumns) VALUES (?, ?, ?, ?)',
        [
          entry.key.$1,
          entry.key.$2,
          entry.value.isCustom,
          entry.value.enableSsl,
        ],
      );
    }
    await checkpoint?.call('import-servers-rows');

    final copied = await store.database
        .customSelect('SELECT $_serversColumns FROM $_serversTable')
        .get();
    if (copied.length != expected.length) return false;
    for (final row in copied) {
      final wanted =
          expected[(row.read<String>('url'), row.read<String>('network'))];
      if (wanted == null ||
          row.data['is_custom'] != wanted.isCustom ||
          row.data['enable_ssl'] != wanted.enableSsl) {
        return false;
      }
    }
    return true;
  }

  @override
  Future<Result<void, LegacyImportFailure>> initializeFresh() async {
    try {
      await store.database.customSelect('SELECT 1').get();
      await checkpoint?.call('fresh-schema');
      await store.database.transaction(() async {
        final readiness = await receipt();
        if (readiness case Ok(value: OwnerReadiness.initialized)) return;
        if (readiness is! Ok<OwnerReadiness, LegacyImportFailure> ||
            readiness.value != OwnerReadiness.pending) {
          throw const _FreshConflict();
        }
        for (final table in [_settingsTable, _serversTable]) {
          final rows = await store.database
              .customSelect('SELECT 1 FROM $table LIMIT 1')
              .get();
          if (rows.isNotEmpty) throw const _FreshConflict();
        }
        await MempoolSeeds.seedDefaultServers(
          store.database,
          bitcoinMainnet: defaults[0],
          bitcoinTestnet: defaults[1],
          liquidMainnet: defaults[2],
          liquidTestnet: defaults[3],
        );
        await MempoolSeeds.seedDefaultSettings(store.database);
        final servers = await store.database
            .customSelect('SELECT * FROM mempool_servers')
            .get();
        final settings = await store.database
            .customSelect('SELECT * FROM mempool_settings')
            .get();
        if (servers.length != 4 ||
            settings.length != 4 ||
            settings.any(
              (row) => row.read<int>('use_for_fee_estimation') != 1,
            )) {
          throw const _FreshConflict();
        }
        for (var index = 0; index < defaults.length; index++) {
          if (!servers.any(
            (row) =>
                row.read<String>('url') == defaults[index] &&
                row.read<String>('network') ==
                    MempoolSeeds.defaultNetworks[index].code &&
                row.read<int>('is_custom') == 0 &&
                row.read<int>('enable_ssl') == 1,
          )) {
            throw const _FreshConflict();
          }
        }
        await checkpoint?.call('fresh-seeds');
        await store.database.customStatement(
          'INSERT INTO legacy_import_receipts (id) VALUES (?)',
          [mempoolFreshReceipt],
        );
        await checkpoint?.call('fresh-receipt');
      });
      await checkpoint?.call('fresh-commit');
      return const Ok(null);
    } on _FreshConflict {
      return const Err(LegacyImportVerificationFailed());
    } on SqliteException {
      return const Err(LegacyImportUnavailable());
    }
  }

  @override
  Future<Result<OwnerReadiness, LegacyImportFailure>> receipt() =>
      readMempoolReadiness(store.database);

  @override
  Future<Result<void, LegacyImportFailure>> close() async {
    try {
      await store.handle.close();
      return const Ok(null);
    } on Exception {
      return const Err(LegacyImportUnavailable());
    }
  }
}

final class _FreshConflict implements Exception {
  const _FreshConflict();
}

/// Reads a legacy SQLite boolean, accepting only the 0/1 the published schema
/// allows. Anything else fails the import rather than guessing a network.
bool? _legacyFlag(Object? value) => switch (value) {
  0 => false,
  1 => true,
  _ => null,
};

/// The one place the published legacy representation becomes a stored code.
/// All four combinations exist in published data; `(true, true)` is the
/// easiest to swap.
MempoolNetworkCode _legacyNetworkCode({
  required bool isTestnet,
  required bool isLiquid,
}) => switch ((isLiquid, isTestnet)) {
  (true, true) => MempoolNetworkCode.liquidTestnet,
  (true, false) => MempoolNetworkCode.liquidMainnet,
  (false, true) => MempoolNetworkCode.bitcoinTestnet,
  (false, false) => MempoolNetworkCode.bitcoinMainnet,
};
