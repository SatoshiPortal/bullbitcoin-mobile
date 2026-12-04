import 'dart:async';

import 'package:primitives/primitives.dart';

import '../domain/coin_freezes.dart';
import '../domain/ports/freeze_store_port.dart';
import '../domain/sync_failure.dart';

/// The freezes this isolate last committed or read, for the projections.
final class FreezeSnapshot {
  final PolicyRevision revision;
  final Set<Outpoint> outpoints;

  FreezeSnapshot(this.revision, Iterable<Outpoint> outpoints)
    : outpoints = Set.unmodifiable(outpoints);
}

/// A native Bitcoin store whose user-freeze locks sync keeps in step with the
/// freezes. Only a store held under its wallet's writer lease is handed out.
/// [lock] and [unlock] stage; [persist] writes them.
abstract interface class NativeFreezeLockStore {
  /// The user freezes the store holds as native locks.
  Set<Outpoint> lockedOutpoints();

  /// Every output the wallet owns, spent ones included.
  Set<Outpoint> ownedOutputs();

  void lock(Outpoint outpoint);

  void unlock(Outpoint outpoint);

  /// True when something was written.
  bool persist();
}

/// The native stores a freeze change holds the writer leases of, handed to
/// the body of [FreezeLeases.hold]. A failure leaves every label untouched or
/// fail-closed: a lock that cannot be written never unfreezes a coin.
abstract interface class HeldFreezeStores {
  /// Locks, and persists, each of [outpoints] in every held store that owns
  /// it.
  Future<Result<void, SyncFailure>> lock(Set<Outpoint> outpoints);

  /// Unlocks, and persists, each of [outpoints] in every held store that
  /// locks it.
  Future<Result<void, SyncFailure>> unlock(Set<Outpoint> outpoints);
}

/// Acquires the writer leases a freeze change needs, before it enters the
/// [FreezeAuthority] queue: the single lock order is writer lease(s), then
/// the queue, then a short Labels transaction.
abstract interface class FreezeLeases {
  /// Holds the leases of the Bitcoin wallets in [origins] (required: busy is
  /// an [Err] with nothing written) and, with [exhaustive], of every
  /// catalogued Bitcoin wallet, including a wallet with a pending write.
  /// Without it the others are taken only when free: a lock they miss is
  /// made by the reconcile before their next build.
  Future<Result<T, SyncFailure>> hold<T>({
    required Set<String> origins,
    required bool exhaustive,
    required Future<Result<T, SyncFailure>> Function(HeldFreezeStores held)
    body,
  });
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
  final _changes = StreamController<void>.broadcast(sync: true);
  Future<void> _tail = Future.value();
  bool _closed = false;
  int _revision = 0;
  FreezeSnapshot? _snapshot;
  SyncFailure? _failure;

  FreezeLeases? _leases;

  FreezeAuthority(this._store);

  /// Makes freezes and unfreezes hold the writer leases first and keep the
  /// native locks of the Bitcoin stores in step. Without it (tests with no
  /// native store) only the labels change.
  void attach(FreezeLeases leases) => _leases = leases;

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

  /// The label fact first, then the native locks: a lock that fails to write
  /// leaves the label, so the coin stays frozen and a retry is idempotent.
  @override
  Future<Result<PolicyRevision, SyncFailure>> freeze(
    List<FrozenOutpoint> rows,
  ) {
    final leases = _leases;
    if (leases == null) return _change(() => _store.freeze(rows));
    final outpoints = {for (final row in rows) row.outpoint};
    return leases.hold(
      origins: {for (final row in rows) row.origin},
      exhaustive: false,
      body: (held) =>
          _change(() => _store.freeze(rows), then: () => held.lock(outpoints)),
    );
  }

  /// The native locks first, then the label facts: a crash or failure in
  /// between leaves the label, so the next reconcile locks the coin again.
  @override
  Future<Result<PolicyRevision, SyncFailure>> unfreeze(
    List<Outpoint> outpoints,
  ) {
    final leases = _leases;
    if (leases == null) return _change(() => _store.unfreeze(outpoints));
    final targets = outpoints.toSet();
    return leases.hold(
      origins: const {},
      exhaustive: true,
      body: (held) => _serial(() async {
        if (await held.unlock(targets) case Err(:final failure)) {
          return Err(failure);
        }
        return _commit(() => _store.unfreeze(outpoints));
      }),
    );
  }

  /// Keeps the native locks of [native], held under its wallet's writer
  /// lease, in step with the freezes, and returns every outpoint now frozen.
  ///
  /// A union that never unlocks: a freeze whose output the store owns is
  /// locked, and a lock with no freeze at all is a freeze the labels lost, so
  /// its label is written back, attributed to [walletId]. Stages the locks;
  /// the caller persists the store. Takes the queue: call it holding the
  /// lease, never from inside [guard] or another queued step.
  Future<Result<Set<Outpoint>, SyncFailure>> syncNativeFreezeLocks(
    NativeFreezeLockStore native, {
    required String walletId,
  }) => _serial(() async {
    final read = await _store.readAll();
    if (read case Err(:final failure)) return Err(failure);
    final frozen = {
      for (final row in (read as Ok<List<FrozenOutpoint>, SyncFailure>).value)
        row.outpoint,
    };
    final owned = native.ownedOutputs();
    final locked = native.lockedOutpoints();
    final lost = locked.difference(frozen);
    if (lost.isNotEmpty) {
      final restored = await _store.freeze([
        for (final outpoint in lost) FrozenOutpoint(outpoint, origin: walletId),
      ]);
      if (restored case Err(:final failure)) return Err(failure);
      frozen.addAll(lost);
      _publishIfChanged(frozen);
    }
    for (final outpoint in frozen) {
      if (owned.contains(outpoint) && !locked.contains(outpoint)) {
        native.lock(outpoint);
      }
    }
    return Ok(frozen);
  });

  /// Commits [write], then republishes what the store holds after it. A
  /// failure of [then], after a commit, is returned once the commit is
  /// published: the labels hold what they hold.
  Future<Result<PolicyRevision, SyncFailure>> _change(
    Future<Result<void, SyncFailure>> Function() write, {
    Future<Result<void, SyncFailure>> Function()? then,
  }) => _serial(() async {
    if (await write() case Err(:final failure)) return Err(failure);
    final committed = await _published();
    if (then != null) {
      if (await then() case Err(:final failure)) return Err(failure);
    }
    return Ok(committed);
  });

  /// [_change] for a step already inside the queue.
  Future<Result<PolicyRevision, SyncFailure>> _commit(
    Future<Result<void, SyncFailure>> Function() write,
  ) async {
    if (await write() case Err(:final failure)) return Err(failure);
    return Ok(await _published());
  }

  Future<PolicyRevision> _published() async {
    final revision = PolicyRevision(++_revision);
    switch (await _store.readAll()) {
      case Ok(:final value):
        _publish(revision, value.map((row) => row.outpoint));
      case Err(:final failure):
        // The change committed but cannot be read back: what was read before
        // is out of date, and coins must not show it.
        _fail(failure);
    }
    return revision;
  }

  void _publishIfChanged(Set<Outpoint> outpoints) {
    final known = _snapshot?.outpoints;
    if (known != null &&
        known.length == outpoints.length &&
        known.containsAll(outpoints)) {
      return;
    }
    _publish(PolicyRevision(++_revision), outpoints);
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
