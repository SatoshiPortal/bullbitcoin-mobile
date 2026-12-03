import 'dart:async';

import 'package:primitives/primitives.dart';
import 'package:sqlite3/sqlite3.dart';

import '../domain/ports/wallet_revision_reader_port.dart';
import '../domain/sync_failure.dart';
import '../domain/wallet_key.dart';
import '../domain/wallet_revision.dart';
import 'datasources/revision_store_datasource.dart';

/// Domain reads of the revision store plus this isolate's change stream. The
/// writer publishes each state after its commit; [read] publishes what it
/// finds, which bridges commits made by a worker or another isolate when the
/// caller reads again on worker return or resume.
final class SqliteWalletRevisionReader implements WalletRevisionReaderPort {
  final RevisionStoreDatasource _store;
  final _changes = StreamController<WalletRevisionState>.broadcast();
  final _published = <WalletKey, (WalletRevisionState, WriteIntent?)>{};

  SqliteWalletRevisionReader(this._store);

  @override
  Future<Result<WalletRevisionState, SyncFailure>> read(WalletKey key) async {
    try {
      final value = _store.record(key);
      if (value == null) return const Err(SyncNotFoundFailure());
      _publish(value.state, value.intent);
      return Ok(value.state);
    } on SqliteException catch (error) {
      return Err(
        error.resultCode == 5
            ? const SyncBusyFailure()
            : const SyncStorageFailure(),
      );
    }
  }

  /// Emits a committed [state] unless it is the one last published.
  void publish(WalletRevisionState state) => _publish(state, null);

  /// A local barrier retired its frame without publishing a pending revision.
  /// A no-op resolution at the old stamp must still wake its observers.
  void invalidatePublication(WalletKey key) => _published.remove(key);

  void _publish(WalletRevisionState state, WriteIntent? intent) {
    final previous = _published[state.stamp.key];
    // A pending sync can become a repair without changing the public state.
    // Wake existing observers to recheck admission without exposing intent.
    if (previous?.$1.stamp == state.stamp &&
        previous?.$1.lifecycle == state.lifecycle &&
        previous?.$1.initializedSchema == state.initializedSchema &&
        previous?.$1.syncFailed == state.syncFailed &&
        previous?.$2 == intent) {
      return;
    }
    _published[state.stamp.key] = (state, intent);
    _changes.add(state);
  }

  Stream<WalletRevisionState> get changes => _changes.stream;

  @override
  Stream<WalletRevisionState> watch(WalletKey key) =>
      _changes.stream.where((state) => state.stamp.key == key);

  Future<void> close() => _changes.close();
}
