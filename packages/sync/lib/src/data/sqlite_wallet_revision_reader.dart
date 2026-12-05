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
  final _revisionChanges = StreamController<WalletRevisionState>.broadcast();
  final _publishedAdmission =
      <WalletKey, (WalletRevisionState, WriteIntent?)>{};
  final _publishedRevisions = <WalletKey, WalletRevision>{};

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

  /// Announces the result of a writer after it updates metadata.
  void publish(WalletRevisionState state) => _publish(state, null);

  /// A local barrier retired its snapshot without publishing the pending state.
  /// A no-op resolution must still wake projections, not revision consumers.
  void invalidatePublication(WalletKey key) => _publishedAdmission.remove(key);

  void _publish(WalletRevisionState state, WriteIntent? intent) {
    final key = state.stamp.key;
    final previous = _publishedAdmission[key];
    // A pending sync can become a repair without changing the stamp.
    // Wake the internal observers so they recheck admission.
    if (previous?.$1.stamp == state.stamp &&
        previous?.$1.lifecycle == state.lifecycle &&
        previous?.$1.initializedSchema == state.initializedSchema &&
        previous?.$1.syncFailed == state.syncFailed &&
        previous?.$2 == intent) {
      return;
    }
    _publishedAdmission[key] = (state, intent);
    _changes.add(state);
    if (state.lifecycle != WalletLifecycle.pendingWrite &&
        _publishedRevisions[key] != state.stamp) {
      _publishedRevisions[key] = state.stamp;
      _revisionChanges.add(state);
    }
  }

  /// Internal state and admission notifications, including at the same stamp.
  Stream<WalletRevisionState> get changes => _changes.stream;

  /// First and subsequent distinct non-pending stamps, independent of admission.
  Stream<WalletRevisionState> get revisionChanges => _revisionChanges.stream;

  @override
  Stream<WalletRevisionState> watch(WalletKey key) =>
      revisionChanges.where((state) => state.stamp.key == key);

  Future<void> close() async {
    await Future.wait([_changes.close(), _revisionChanges.close()]);
  }
}
