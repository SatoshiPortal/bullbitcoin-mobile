import 'dart:io';

import 'package:sqlite3/sqlite3.dart';

import '../../domain/public_wallet_descriptor.dart';
import '../../domain/wallet_key.dart';
import '../store_identity.dart';

/// Recovery metadata only; the native wallet remains the transaction authority.
/// Every operation runs under the wallet writer lease. Never quarantine this DB.
final class SpendGateStoreDatasource {
  final Database _db;

  SpendGateStoreDatasource._(this._db);

  /// Opens the provisioned store at its version; never creates it nor changes
  /// its journal mode. Keep [busyTimeout] short on the UI isolate: the wait
  /// blocks the calling thread.
  static SpendGateStoreDatasource openExisting(
    String path, {
    Duration busyTimeout = const Duration(milliseconds: 1000),
  }) {
    Database? db;
    try {
      db = sqlite3.open(path, mode: OpenMode.readWrite);
      db.execute('PRAGMA busy_timeout = ${busyTimeout.inMilliseconds}');
      db.execute('PRAGMA synchronous = FULL');
      if (db.userVersion != _version) {
        throw const BitcoinSpendGateUnavailable();
      }
      return SpendGateStoreDatasource._(db);
    } on Exception {
      db?.close();
      // Do not let revision-store recovery quarantine the wrong database.
      throw const BitcoinSpendGateUnavailable();
    }
  }

  static const _version = 1;

  /// Foreground only. A marker without its database means the store was
  /// lost: it is never recreated empty.
  static void provision(String path) {
    final marker = File('$path.provisioned');
    if (marker.existsSync() && !File(path).existsSync()) {
      throw const BitcoinSpendGateUnavailable();
    }
    Database? db;
    try {
      // An unopenable store refuses Bitcoin only; Liquid and reads go on.
      File(path).parent.createSync(recursive: true);
      db = sqlite3.open(path);
      // The first Bitcoin paths of two isolates may provision concurrently.
      db.execute('PRAGMA busy_timeout = 1000');
      if (db.userVersion == 0) {
        db.execute('BEGIN IMMEDIATE');
        if (db.userVersion == 0) {
          db.execute('''CREATE TABLE broadcasts (
          wallet TEXT NOT NULL, network TEXT NOT NULL,
          descriptor TEXT NOT NULL, generation INTEGER NOT NULL,
          txid TEXT NOT NULL, observed INTEGER NOT NULL DEFAULT 0,
          inputs TEXT,
          PRIMARY KEY(wallet, network, txid))''');
          db.userVersion = _version;
        }
        db.execute('COMMIT');
      }
      if (db.userVersion != _version) throw const BitcoinSpendGateUnavailable();
      marker.writeAsStringSync('1\n', flush: true);
      _enableWal(db);
    } on Exception {
      throw const BitcoinSpendGateUnavailable();
    } finally {
      db?.close();
    }
  }

  /// Best effort and never waits: a connection still open in rollback mode
  /// blocks the switch, which the next foreground start retries.
  static void _enableWal(Database db) {
    try {
      db.execute('PRAGMA busy_timeout = 0');
      db.execute('PRAGMA journal_mode = WAL');
    } on SqliteException {
      return;
    }
  }

  List<String> tracked(PublicWalletDescriptor descriptor) {
    final key = descriptor.key;
    final rows = _db.select(
      'SELECT descriptor, txid FROM broadcasts WHERE wallet=? AND network=?',
      [key.id, key.network.env.name],
    );
    // Do not filter by generation: revision recovery can reset its counter.
    // Old obligations survive reimport and may clear only on matching evidence.
    if (rows.any((row) => row['descriptor'] != descriptorDigest(descriptor))) {
      throw const BitcoinSpendGateUnavailable();
    }
    return rows.map((row) => row['txid'] as String).toList();
  }

  bool generationMismatch(WalletKey key, int generation) => _db.select(
    'SELECT 1 FROM broadcasts WHERE wallet=? AND network=? AND generation<>? LIMIT 1',
    [key.id, key.network.env.name, generation],
  ).isNotEmpty;

  /// Spent outpoints (`txid:vout`) captured at acceptance or observation.
  /// Empty means unknown (legacy or txid-only handoff), never cancellation.
  /// A sync can recover unknown inputs by positively observing the original.
  Map<String, Set<String>> trackedInputs(PublicWalletDescriptor descriptor) {
    tracked(descriptor);
    final key = descriptor.key;
    return {
      for (final row in _db.select(
        'SELECT txid, inputs FROM broadcasts WHERE wallet=? AND network=?',
        [key.id, key.network.env.name],
      ))
        row['txid'] as String: {...?(row['inputs'] as String?)?.split(' ')},
    };
  }

  bool isObserved(WalletKey key, String txid) => _db.select(
    'SELECT 1 FROM broadcasts WHERE wallet=? AND network=? AND txid=? AND observed=1',
    [key.id, key.network.env.name, txid],
  ).isNotEmpty;

  bool blocked(PublicWalletDescriptor descriptor) {
    tracked(descriptor);
    return _db.select(
      'SELECT 1 FROM broadcasts WHERE wallet=? AND network=? AND observed=0 LIMIT 1',
      [descriptor.key.id, descriptor.key.network.env.name],
    ).isNotEmpty;
  }

  void accepted(
    PublicWalletDescriptor descriptor,
    int generation,
    String txid, {
    Set<String>? inputs,
  }) {
    if (!RegExp(r'^[0-9a-fA-F]{64}$').hasMatch(txid)) {
      throw const BitcoinSpendGateUnavailable();
    }
    // NULL is an honest unknown: never encode it as an empty outpoint.
    final known = inputs == null || inputs.isEmpty ? null : inputs;
    if (known != null) {
      for (final input in known) {
        final match = RegExp(r'^[0-9a-f]{64}:([0-9]+)$').firstMatch(input);
        final index = int.tryParse(match?.group(1) ?? '');
        if (index == null ||
            index > 0xffffffff ||
            '$index' != match?.group(1)) {
          throw const BitcoinSpendGateUnavailable();
        }
      }
    }
    final encoded = known == null ? null : (known.toList()..sort()).join(' ');
    tracked(descriptor);
    _db.execute(
      'INSERT INTO broadcasts (wallet,network,descriptor,generation,txid,inputs) VALUES (?,?,?,?,?,?) '
      'ON CONFLICT(wallet,network,txid) DO UPDATE SET inputs=excluded.inputs '
      'WHERE broadcasts.inputs IS NULL AND excluded.inputs IS NOT NULL',
      [
        descriptor.key.id,
        descriptor.key.network.env.name,
        descriptorDigest(descriptor),
        generation,
        txid.toLowerCase(),
        encoded,
      ],
    );
  }

  /// Must precede native mutation, including recovery/discovery/rebuild.
  void requireValidation(WalletKey key) => _db.execute(
    'UPDATE broadcasts SET observed=0 WHERE wallet=? AND network=?',
    [key.id, key.network.env.name],
  );

  /// Recovery may have lost catalog entries or failed to adopt their stores.
  /// Invalidate every obligation before removing the global recovery barrier.
  void requireRecoveryValidation() =>
      _db.execute('UPDATE broadcasts SET observed=0');

  /// [txids] stop blocking until the next pass resets them: seen in this
  /// pass, or settled by a conflict proven in it. No row is ever deleted.
  void observed(
    PublicWalletDescriptor descriptor,
    int generation,
    Set<String> txids, {
    Map<String, Set<String>> inputs = const {},
  }) {
    tracked(descriptor);
    final wallet = [descriptor.key.id, descriptor.key.network.env.name];
    _db.execute('BEGIN IMMEDIATE');
    try {
      for (final txid in txids) {
        _db.execute(
          'UPDATE broadcasts SET observed=1, generation=? WHERE wallet=? AND network=? AND txid=?',
          [generation, ...wallet, txid],
        );
      }
      for (final MapEntry(key: txid, value: outpoints) in inputs.entries) {
        _db.execute(
          'UPDATE broadcasts SET inputs=? WHERE wallet=? AND network=? AND txid=? AND inputs IS NULL',
          [outpoints.join(' '), ...wallet, txid],
        );
      }
      _db.execute('COMMIT');
    } catch (_) {
      _db.execute('ROLLBACK');
      rethrow;
    }
  }

  void close() => _db.close();
}

final class BitcoinSpendGateUnavailable implements Exception {
  const BitcoinSpendGateUnavailable();
}
