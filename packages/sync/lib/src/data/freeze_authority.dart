import 'dart:async';

import 'package:primitives/primitives.dart';

import '../domain/coin_freezes.dart';
import '../domain/ports/freeze_mirror_port.dart';
import '../domain/ports/freeze_store_port.dart';
import '../domain/sync_failure.dart';

/// The freezes this isolate last committed or read, for the projections.
final class FreezeSnapshot {
  final PolicyRevision revision;
  final Set<Outpoint> outpoints;

  FreezeSnapshot(this.revision, Iterable<Outpoint> outpoints)
    : outpoints = Set.unmodifiable(outpoints);
}

/// What wallets and projections use of the freezes: [FreezeAuthority].
abstract interface class FreezePolicy {
  /// The last committed or read freezes of this isolate; null until a read
  /// succeeded, or after a change whose result could not be read back.
  FreezeSnapshot? get snapshot;

  /// Why [snapshot] is null, once known.
  SyncFailure? get failure;

  /// Emits after every change of [snapshot] or [failure].
  Stream<void> get changes;

  /// Schedules a read while [snapshot] is null, never inline.
  void demand();

  /// Every freeze with its attribution, read from the store.
  Future<Result<List<FrozenOutpoint>, SyncFailure>> read();

  /// The outpoints no spend may use, read from the store at call time.
  Future<Result<Set<Outpoint>, SyncFailure>> forbiddenInputs();

  Future<Result<PolicyRevision, SyncFailure>> freeze(List<FrozenOutpoint> rows);

  /// Removes every attribution of [outpoints].
  Future<Result<PolicyRevision, SyncFailure>> unfreeze(
    List<Outpoint> outpoints,
  );
}

/// Foreground owner of the freezes the app keeps behind [FreezeStorePort].
///
/// Every read and change goes to the store; this only remembers the outpoints
/// last read, numbered by a [PolicyRevision] of this isolate, so coins are
/// republished without reloading a wallet. Reads, changes and [guard] run
/// one after the other here.
final class FreezeAuthority implements FreezePolicy {
  final FreezeStorePort _store;

  /// Null when nothing native keeps a second copy of the freezes.
  final FreezeMirrorPort? mirror;
  final _changes = StreamController<void>.broadcast(sync: true);
  Future<void> _tail = Future.value();
  bool _closed = false;
  int _revision = 0;
  FreezeSnapshot? _snapshot;
  SyncFailure? _failure;

  FreezeAuthority(this._store, {this.mirror});

  @override
  FreezeSnapshot? get snapshot => _snapshot;

  @override
  SyncFailure? get failure => _failure;

  @override
  Stream<void> get changes => _changes.stream;

  @override
  void demand() {
    if (_snapshot == null && !_closed) unawaited(read());
  }

  @override
  Future<Result<List<FrozenOutpoint>, SyncFailure>> read() => _serial(() async {
    final read = await _store.readAll();
    switch (read) {
      case Ok(:final value):
        final outpoints = {for (final row in value) row.outpoint};
        final known = _snapshot?.outpoints;
        if (known == null ||
            known.length != outpoints.length ||
            !known.containsAll(outpoints)) {
          _publish(PolicyRevision(++_revision), outpoints);
        }
      case Err(:final failure):
        // A failed read does not unfreeze what was read before; with nothing
        // read yet, coins say why they are unavailable.
        if (_snapshot == null) _fail(failure);
    }
    return read;
  });

  @override
  Future<Result<Set<Outpoint>, SyncFailure>> forbiddenInputs() async =>
      switch (await read()) {
        Ok(:final value) => Ok({for (final row in value) row.outpoint}),
        Err(:final failure) => Err(failure),
      };

  /// Runs [body] with the forbidden inputs read now, in the queue freezes
  /// and unfreezes go through: none commits until [body] returns. Sync is
  /// the table's only writer, from the foreground, so this queue suffices.
  /// [body] must not call this authority, which would wait for itself. An
  /// exception of [body] propagates as it is.
  Future<Result<T, SyncFailure>> guard<T>(
    FutureOr<T> Function(Set<Outpoint> forbidden) body,
  ) => _serial(() async {
    switch (await _store.readAll()) {
      case Ok(:final value):
        return Ok(await body({for (final row in value) row.outpoint}));
      case Err(:final failure):
        return Err(failure);
    }
  });

  /// Commits the labels first, then mirrors them into the native stores.
  ///
  /// The change is a success only once both durable states are confirmed. A
  /// failed mirror keeps the labels committed: the coin stays frozen and the
  /// spend policy keeps excluding it, while a later reconcile replays the
  /// native lock.
  @override
  Future<Result<PolicyRevision, SyncFailure>> freeze(
    List<FrozenOutpoint> rows,
  ) => _serial(() async {
    if (await _store.freeze(rows) case Err(:final failure)) {
      return Err(failure);
    }
    final revision = PolicyRevision(++_revision);
    final List<Outpoint>? frozen;
    switch (await _store.readAll()) {
      case Ok(:final value):
        frozen = [for (final row in value) row.outpoint];
        _publish(revision, frozen);
      case Err(:final failure):
        // The change committed but cannot be read back: what was read before
        // is out of date, and coins must not show it.
        frozen = null;
        _fail(failure);
    }
    // Without the committed set there is nothing exact to mirror; the spend
    // policy already refuses while the freezes are unknown.
    if (frozen != null) {
      if (mirror case final native?) {
        if (await native.apply(frozen.toSet()) case Err(:final failure)) {
          return Err(failure);
        }
      }
    }
    return Ok(revision);
  });

  /// Releases the native locks first, then removes the labels.
  ///
  /// The labels are deleted last, so a failure before that point leaves the
  /// freeze committed there. A release that stopped after some stores, or a
  /// labels delete that failed after a complete release, is compensated by
  /// replaying the freezes the labels still hold: the native stores that were
  /// released are locked again and the caller sees a failure, never a partial
  /// unfreeze. A replay that cannot be confirmed is left to the next
  /// reconcile, which runs before every Bitcoin spend; the labels were never
  /// deleted, so the spend policy keeps excluding those outpoints meanwhile.
  @override
  Future<Result<PolicyRevision, SyncFailure>> unfreeze(
    List<Outpoint> outpoints,
  ) => _serial(() async {
    final native = mirror;
    if (native != null) {
      final released = await native.release(outpoints.toSet());
      if (released case Err(:final failure)) {
        // The release stops at the first store it cannot reach, after
        // unlocking the stores before it. The labels still hold every
        // freeze, so replaying them re-locks what was released.
        await _restore(native);
        return Err(failure);
      }
    }
    if (await _store.unfreeze(outpoints) case Err(:final failure)) {
      // The labels are unchanged and still frozen while the native locks
      // were already released: put the freezes back before reporting.
      if (native != null) await _restore(native);
      return Err(failure);
    }
    final revision = PolicyRevision(++_revision);
    switch (await _store.readAll()) {
      case Ok(:final value):
        _publish(revision, value.map((row) => row.outpoint));
      case Err(:final failure):
        // The change committed but cannot be read back: the coins must not
        // show what was read before.
        _fail(failure);
    }
    return Ok(revision);
  });

  /// Re-applies the freezes the labels still hold after a failed release.
  ///
  /// The labels are authoritative and untouched in this path, so replaying
  /// them can only re-lock an outpoint that is still frozen there; it never
  /// freezes one that was not. A replay that cannot be confirmed is retried
  /// by the next reconcile.
  Future<void> _restore(FreezeMirrorPort native) async {
    final frozen = switch (await _store.readAll()) {
      Ok(:final value) => {for (final row in value) row.outpoint},
      // An unreadable store keeps the spend closed on its own; the last
      // committed set is the only exact set left to replay.
      Err() => _snapshot?.outpoints,
    };
    if (frozen == null || frozen.isEmpty) return;
    await native.apply(frozen);
  }

  void _publish(PolicyRevision revision, Iterable<Outpoint> outpoints) {
    _snapshot = FreezeSnapshot(revision, outpoints);
    _failure = null;
    if (!_closed) _changes.add(null);
  }

  void _fail(SyncFailure failure) {
    final changed =
        _snapshot != null || _failure.runtimeType != failure.runtimeType;
    _snapshot = null;
    _failure = failure;
    if (changed && !_closed) _changes.add(null);
  }

  Future<Result<T, SyncFailure>> _serial<T>(
    Future<Result<T, SyncFailure>> Function() body,
  ) {
    final run = _tail.then((_) async {
      if (_closed) return Err<T, SyncFailure>(const SyncClosedFailure());
      return body();
    });
    _tail = run.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return run;
  }

  Future<void> close() async {
    if (_closed) return;
    await _tail;
    _closed = true;
    await _changes.close();
  }
}
