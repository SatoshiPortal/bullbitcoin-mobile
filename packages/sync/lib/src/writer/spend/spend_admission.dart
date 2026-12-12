import 'dart:async';
import 'dart:io';

import 'package:primitives/primitives.dart';

import '../../domain/native_network_policy.dart';
import '../../domain/ports/input_reservation_port.dart';
import '../../domain/public_wallet_descriptor.dart';
import '../../domain/spend.dart';
import '../../domain/sync_failure.dart';
import '../../domain/wallet_key.dart';
import '../../domain/wallet_revision.dart';
import '../../revision/revision_store_datasource.dart';
import '../freeze_authority.dart';
import '../lease_diagnostics.dart';
import '../native_store_paths.dart';
import '../store_identity.dart';
import '../writer_lock.dart';
import '../writer_session.dart';
import 'native_spend.dart';

/// The protections a spend's inputs are checked against.
final class SpendPolicy {
  /// The freezes read for this command, then those its reconcile restored.
  final Set<Outpoint> frozen;

  /// Reserved by a session other than the spend's owner, or for another
  /// wallet: never spendable here.
  final Set<Outpoint> reserved;

  /// Reserved by the attested owner for this wallet only.
  final Set<Outpoint> owned;

  SpendPolicy(Set<Outpoint> frozen, this.reserved, Set<Outpoint> owned)
    : frozen = {...frozen},
      owned = owned.difference(reserved);

  /// What a Liquid build leaves out: LWK has no lock to carry a freeze.
  /// Bitcoin builds leave out only [reserved]: the freezes are native locks.
  Set<Outpoint> get excluded => {...frozen, ...reserved};

  /// Null when [inputs] may be spent; otherwise the protected ones. Owned
  /// reservations are exempt only within [exempt]; freezes never are.
  SyncProtectedInputsFailure? check(
    Iterable<Outpoint> inputs, {
    Set<Outpoint> exempt = const {},
  }) {
    final frozen = <Outpoint>{};
    final reserved = <Outpoint>{};
    for (final input in inputs) {
      if (this.frozen.contains(input)) frozen.add(input);
      if (this.reserved.contains(input) ||
          (owned.contains(input) && !exempt.contains(input))) {
        reserved.add(input);
      }
    }
    if (frozen.isEmpty && reserved.isEmpty) return null;
    return SyncProtectedInputsFailure(frozen: frozen, reserved: reserved);
  }
}

/// Coordinates writer locks, health admission, freeze lock sync, and command
/// execution for native spend operations.
final class SpendAdmission {
  final WriterSession session;
  final FreezeAuthority freezes;
  final InputReservationPort reservations;
  final NativeSpendSessions natives;
  final bool Function() closed;

  /// Keys whose post-broadcast persistence AND fallback `markNeedsSync` both
  /// failed, blocked in-memory until a sync settles with `needsSync == false`.
  final Set<WalletKey> _unpersistedBroadcasts = {};

  /// Commands in flight outside [WriterSession.run], awaited by [close].
  final Set<Future<void>> _requests = {};

  SpendAdmission({
    required this.session,
    required this.freezes,
    required this.reservations,
    required this.natives,
    required this.closed,
  });

  RevisionStoreDatasource get revisions => session.revisions;

  /// Clears an in-memory post-broadcast block after a settled sync.
  void clearUnpersistedBroadcast(WalletKey key) =>
      _unpersistedBroadcasts.remove(key);

  void markUnpersistedBroadcast(WalletKey key) =>
      _unpersistedBroadcasts.add(key);

  Future<T> trackRequest<T>(Future<T> Function() action) {
    final future = action();
    late final Future<void> tracked;
    tracked = future
        .then<void>((_) {}, onError: (Object _, StackTrace _) {})
        .whenComplete(() => _requests.remove(tracked));
    _requests.add(tracked);
    return future;
  }

  /// Waits for spend/admission requests in flight before stores close.
  Future<void> close() async {
    await Future.wait(_requests.toList());
  }

  Future<SpendPolicy> policy(WalletKey key, SpendOwner? owner) async {
    final frozen = WriterSession.value(await freezes.forbiddenInputs());
    return policyWith(key, owner, frozen);
  }

  Future<SpendPolicy> policyWith(
    WalletKey key,
    SpendOwner? owner,
    Set<Outpoint> frozen,
  ) async {
    final reserved = <Outpoint>{};
    final owned = <Outpoint>{};
    // A failed read is never an empty set: the spend is refused.
    for (final reservation in WriterSession.value(
      await reservations.reservations(),
    )) {
      final mine =
          owner != null &&
          reservation.protocol == owner.protocol &&
          reservation.session == owner.session &&
          reservation.walletId == key.id &&
          reservation.network == key.network;
      (mine ? owned : reserved).add(reservation.outpoint);
    }
    return SpendPolicy(frozen, reserved, owned);
  }

  Future<Result<T, SyncFailure>> withSpendLock<T>(
    WalletKey key,
    Future<Result<T, SyncFailure>> Function() operation,
  ) async {
    if (closed()) return const Err(SyncClosedFailure());
    if (nativeKeyFailure(key) case final failure?) return Err(failure);
    final acquisition = await WriterLock.acquireWriter(
      session.documentsDirectory,
      key,
      diagnostics: LeaseDiagnostics(
        role: LeaseRole.writer,
        intent: LeaseIntent.spend,
        scope: session.leaseScope,
        sink: session.diagnostics,
      ),
    );
    if (acquisition case Err(:final failure)) return Err(failure);
    final lock = (acquisition as Ok<WriterLock, SyncFailure>).value;
    try {
      return await operation();
    } finally {
      lock.release();
      revisions.onWriteReleased?.call(key);
    }
  }

  /// Health admission under an already-held [WriterLock].
  Future<
    Result<
      ({RevisionRecord record, PublicWalletDescriptor descriptor}),
      SyncFailure
    >
  >
  admitHealth(
    WalletKey key, {
    WalletLifecycleToken? expectedLifecycle,
    bool requireBitcoin = true,
  }) async {
    if (expectedLifecycle != null && expectedLifecycle.key != key) {
      return const Err(SyncNotFoundFailure());
    }
    if (requireBitcoin && key.network is! BitcoinNetwork) {
      return const Err(SyncUnsupportedNetworkFailure());
    }
    if (File(recoveryMarkerPath(session.documentsDirectory)).existsSync()) {
      return const Err(SyncSpendBlockedFailure());
    }
    if (_unpersistedBroadcasts.contains(key)) {
      return const Err(SyncSpendBlockedFailure(needsSync: true));
    }
    final record = revisions.record(key);
    if (expectedLifecycle != null &&
        (record == null ||
            record.state.lifecycle == WalletLifecycle.deleted ||
            internalWalletRevisionLifecycle(record.state.stamp) !=
                expectedLifecycle)) {
      return const Err(SyncNotFoundFailure());
    }
    if (record == null || record.state.lifecycle == WalletLifecycle.deleted) {
      return const Err(SyncSpendBlockedFailure());
    }
    if (record.needsSync || record.state.syncFailed) {
      return const Err(SyncSpendBlockedFailure(needsSync: true));
    }
    if (record.intent != null ||
        record.state.lifecycle != WalletLifecycle.active ||
        record.state.initializedSchema != writerSchemaVersion) {
      return const Err(SyncSpendBlockedFailure());
    }
    final PublicWalletDescriptor descriptor;
    try {
      descriptor = await session.descriptor(key);
    } on WriterRefusal {
      return const Err(SyncSpendBlockedFailure());
    }
    if (record.descriptorHash != descriptorDigest(descriptor)) {
      return const Err(SyncSpendBlockedFailure());
    }
    return Ok((record: record, descriptor: descriptor));
  }

  /// Health admission inside [run], where [WriterSession.run] already holds
  /// the writer lock and resolved [descriptor].
  void admitBitcoinUnderLock(
    WalletKey key,
    RevisionRecord record,
    BitcoinWalletDescriptor descriptor,
  ) {
    if (File(recoveryMarkerPath(session.documentsDirectory)).existsSync()) {
      throw const WriterRefusal(SyncSpendBlockedFailure());
    }
    if (_unpersistedBroadcasts.contains(key)) {
      throw const WriterRefusal(SyncSpendBlockedFailure(needsSync: true));
    }
    if (record.needsSync || record.state.syncFailed) {
      throw const WriterRefusal(SyncSpendBlockedFailure(needsSync: true));
    }
    if (record.intent != null ||
        record.state.lifecycle != WalletLifecycle.active ||
        record.state.initializedSchema != writerSchemaVersion ||
        record.descriptorHash != descriptorDigest(descriptor)) {
      throw const WriterRefusal(SyncSpendBlockedFailure());
    }
  }

  /// Runs [operation] on a native wallet opened for this command only, then
  /// persists what it staged, even when [operation] refused, and closes it.
  Future<T> command<T, N>(
    WalletKey key,
    RevisionRecord record,
    Future<N> Function() open,
    Future<T> Function(N native) operation, {
    required bool Function(N native) persist,
    required void Function(N native) close,
    Future<void> Function(N native)? prepare,
  }) async {
    revisions.begin(key, WriteIntent.load);
    late final T result;
    SyncFailure? refusal;
    bool? persisted = false;
    try {
      final native = await open();
      try {
        try {
          await prepare?.call(native);
          result = await operation(native);
        } on SpendRefusal catch (error) {
          refusal = error.failure;
        }
        // Native changes are kept, a refused build's included; a failure
        // here propagates, keeping the intent for reconciliation, since the
        // native commit may have succeeded even if persist did not return.
        persisted = null;
        persisted = persist(native);
      } finally {
        close(native);
      }
    } finally {
      if (persisted == true) {
        session.finish(key);
      } else if (persisted == false) {
        session.cancelUnchanged(key, record);
      }
    }
    if (refusal != null) throw WriterRefusal(refusal);
    return result;
  }

  Future<Result<T, SyncFailure>> run<T>(
    WalletKey key,
    WalletRevision revision,
    Future<T> Function(RevisionRecord record, PublicWalletDescriptor descriptor)
    operation, {
    bool checkSpendHealth = false,
  }) async {
    if (closed()) return const Err(SyncClosedFailure());
    if (key != revision.key) return const Err(SyncNotFoundFailure());
    return session.run(
      key,
      WriteIntent.load,
      () async {
        final record = session.active(
          key,
          expectedLifecycle: internalWalletRevisionLifecycle(revision),
        );
        if (record.needsSync) {
          throw WriterRefusal(
            checkSpendHealth
                ? const SyncSpendBlockedFailure(needsSync: true)
                : const SyncNeedsRepairFailure(),
          );
        }
        return operation(record, await session.descriptor(key));
      },
      expectedLifecycle: internalWalletRevisionLifecycle(revision),
      spend: true,
    );
  }

  /// Makes the native user-freeze locks of [native], held under its wallet's
  /// lease, match the freezes, and adds to [policy] any freeze the labels had
  /// lost. Fail-closed: a freeze that cannot be read refuses the command. The
  /// lock changes are staged; the command persists them.
  Future<void> syncLocks(
    WalletKey key,
    NativeBitcoinSpend native,
    SpendPolicy policy,
  ) async {
    switch (await freezes.syncNativeFreezeLocks(native, walletId: key.id)) {
      case Ok(:final value):
        policy.frozen.addAll(value);
      case Err(:final failure):
        throw SpendRefusal(failure);
    }
  }

  /// [syncLocks] on a native wallet of its own, for commands that run
  /// inside the freeze queue and so cannot reconcile there. Returns the
  /// record of the store after it.
  Future<RevisionRecord> syncLocksBeforeGuard(
    WalletKey key,
    WalletLifecycleToken lifecycle,
    BitcoinWalletDescriptor descriptor,
  ) async {
    final record = session.active(key, expectedLifecycle: lifecycle);
    final policy = SpendPolicy(const {}, const {}, const {});
    await command<void, NativeBitcoinSpend>(
      key,
      record,
      () => natives.bitcoin(descriptor),
      (native) => syncLocks(key, native, policy),
      persist: (native) => native.persist(),
      close: (native) => native.close(),
    );
    return session.active(key, expectedLifecycle: lifecycle);
  }

  WalletRevision committed(WalletKey key) =>
      revisions.record(key)?.state.stamp ??
      (throw const WriterRefusal(SyncNotFoundFailure()));

  Future<Result<void, SyncFailure>> check(
    WalletKey key,
    WalletRevision revision,
  ) => trackRequest(() {
    if (closed()) return Future.value(const Err(SyncClosedFailure()));
    if (key != revision.key) {
      return Future.value(const Err(SyncNotFoundFailure()));
    }
    if (key.network is! BitcoinNetwork) {
      return Future.value(const Err(SyncUnsupportedNetworkFailure()));
    }
    return withSpendLock(key, () async {
      if (closed()) return const Err(SyncClosedFailure());
      try {
        return (await admitHealth(
          key,
          expectedLifecycle: internalWalletRevisionLifecycle(revision),
        )).map((_) {});
      } on Exception catch (error) {
        return Err(WriterSession.mapFailure(error));
      }
    });
  });

  Future<bool> hasTransaction(WalletKey key, String txid) =>
      trackRequest(() async {
        if (closed() || key.network is! BitcoinNetwork) return false;
        final acquisition = await WriterLock.acquireWriter(
          session.documentsDirectory,
          key,
          diagnostics: LeaseDiagnostics(
            role: LeaseRole.writer,
            intent: LeaseIntent.spend,
            scope: session.leaseScope,
            sink: session.diagnostics,
          ),
        );
        if (acquisition case Err()) return false;
        final lock = (acquisition as Ok<WriterLock, SyncFailure>).value;
        try {
          if (closed()) return false;
          final admitted = await admitHealth(key);
          if (admitted case Err()) return false;
          final descriptor =
              (admitted
                      as Ok<
                        ({
                          RevisionRecord record,
                          PublicWalletDescriptor descriptor,
                        }),
                        SyncFailure
                      >)
                  .value
                  .descriptor;
          if (descriptor is! BitcoinWalletDescriptor) return false;
          final native = await natives.bitcoin(descriptor);
          try {
            return native.hasTx(txid);
          } finally {
            native.close();
          }
        } on Exception {
          return false;
        } finally {
          lock.release();
        }
      });
}
