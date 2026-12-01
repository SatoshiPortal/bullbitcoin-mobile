import 'package:drift/native.dart' show NativeDatabase;

import '../../domain/recoverbull_failure.dart';
import '../recoverbull_storage_failure.dart';
import 'recoverbull_database.dart';
import 'recoverbull_wallet_backups.dart';

/// Provides one connection and preserves unavailable or future databases.
final class RecoverBullStorage {
  final Future<RecoverBullDatabase> Function() _openDurable;
  final bool _durableBorrowed;
  Future<RecoverBullDatabase>? _opening;
  RecoverBullDatabase? _database;
  bool _owned = false;
  bool _disposed = false;
  bool _temporary = false;
  RecoverBullFailure? _unavailableFailure;

  /// Reuses the connection the wallet inventory already holds on the same
  /// file. The inventory owns its lifetime: this storage never closes it.
  RecoverBullStorage.borrowing(RecoverBullWalletBackups backups)
    : _openDurable = (() async => backups.connection),
      _durableBorrowed = true;

  RecoverBullStorage.forTesting(Future<RecoverBullDatabase> Function() open)
    : _openDurable = open,
      _durableBorrowed = false;

  bool get isTemporary => _temporary;
  RecoverBullFailure? get unavailableFailure => _unavailableFailure;

  Future<RecoverBullDatabase> open() {
    if (_disposed) throw StateError('RecoverBull storage is disposed');
    final database = _database;
    if (database != null) return Future.value(database);
    return _opening ??= _open().whenComplete(() {
      if (_database == null) _opening = null;
    });
  }

  Future<RecoverBullDatabase> _open() async {
    try {
      return await _accept(await _openDurable(), owned: !_durableBorrowed);
    } on Exception catch (error) {
      _unavailableFailure = recoverBullStorageFailure(error);
      rethrow;
    }
  }

  /// Only after a failed durable open and an explicit user recovery choice.
  Future<RecoverBullDatabase> openTemporary() async {
    if (_disposed || _opening != null || _database != null) {
      throw StateError('Temporary recovery requires unopened storage');
    }
    final database = RecoverBullDatabase.forTesting(NativeDatabase.memory());
    try {
      await database.forceOpen();
      await database.customStatement(
        'UPDATE recoverbull_state SET monitoring_enabled = 0',
      );
    } catch (_) {
      await database.close();
      rethrow;
    }
    _temporary = true;
    return _accept(database, owned: true);
  }

  Future<RecoverBullDatabase> _accept(
    RecoverBullDatabase database, {
    required bool owned,
  }) async {
    if (_disposed) {
      if (owned) await database.close();
      throw StateError('RecoverBull storage is disposed');
    }
    _database = database;
    _owned = owned;
    return database;
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    final database = _database;
    _database = null;
    if (database != null && _owned) await database.close();
    // An in-flight open observes _disposed and closes only what it owns.
  }
}
