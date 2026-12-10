import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:bull_logger/bull_logger.dart';
import 'package:clock/clock.dart';
import 'package:meta/meta.dart';
import 'package:primitives/primitives.dart';

import '../../../domain/ports/input_reservation_port.dart';
import '../../../domain/ports/funding_reservation_port.dart';
import '../../../domain/native_network_policy.dart';
import '../../../domain/ports/wallet_connection_port.dart';
import '../../../domain/public_wallet_descriptor.dart';
import '../../../domain/spend.dart';
import '../../../domain/sync_failure.dart';
import '../../../domain/wallet_key.dart';
import '../../../domain/wallet_revision.dart';
import '../../../domain/wallet_values.dart';
import '../../bitcoin_transaction_decoder.dart';
import '../../chain/electrum_chain.dart';
import '../../codec/bitcoin_codec.dart';
import '../../codec/bitcoin_psbt_facts.dart';
import '../../datasources/revision_store_datasource.dart';
import '../../freeze_authority.dart';
import '../../lease_diagnostics.dart';
import '../../native_store_paths.dart';
import '../../store_identity.dart';
import '../writer_lock.dart';
import '../writer_session.dart';
import 'native_spend.dart';

/// Bounded read-only native operations available under an already-held
/// [WriterLock] inside `withRevisionAdmission`.
abstract interface class RevisionAdmission {
  WalletRevision get revision;

  @useResult
  Future<Result<bool, SyncFailure>> ownsScripts(List<Uint8List> scripts);

  @useResult
  Future<Result<List<BitcoinTransaction>, SyncFailure>>
  readConfirmedTransactions();

  @useResult
  Future<Result<bool, SyncFailure>> hasUnconfirmedTransaction(String txid);
}

final class _RevisionAdmission implements RevisionAdmission {
  @override
  final WalletRevision revision;
  final PublicWalletDescriptor _descriptor;
  final NativeSpendSessions _natives;
  final bool Function() _isActive;

  _RevisionAdmission({
    required this.revision,
    required this._descriptor,
    required this._natives,
    required this._isActive,
  });

  Future<Result<T, SyncFailure>> _withBitcoin<T>(
    T Function(NativeBitcoinSpend native) action,
  ) async {
    if (!_isActive()) return const Err(SyncClosedFailure());
    final descriptor = _descriptor;
    if (descriptor is! BitcoinWalletDescriptor) {
      return const Err(SyncUnsupportedNetworkFailure());
    }
    try {
      final native = await _natives.bitcoin(descriptor);
      try {
        if (!_isActive()) return const Err(SyncClosedFailure());
        return Ok(action(native));
      } finally {
        native.close();
      }
    } on Exception catch (error) {
      return Err(WriterSession.mapFailure(error));
    }
  }

  @override
  Future<Result<bool, SyncFailure>> ownsScripts(List<Uint8List> scripts) {
    final copy = [for (final s in scripts) Uint8List.fromList(s)];
    return _withBitcoin((native) => copy.isEmpty || native.ownsScripts(copy));
  }

  @override
  Future<Result<List<BitcoinTransaction>, SyncFailure>>
  readConfirmedTransactions() =>
      _withBitcoin((native) => native.confirmedTransactions());

  @override
  Future<Result<bool, SyncFailure>> hasUnconfirmedTransaction(String txid) =>
      _withBitcoin((native) => native.hasUnconfirmedTx(txid));
}

/// Sends a signed transaction and returns its txid. Production uses the
/// owner's connection port; tests substitute it.
typedef SpendTransport = Future<Result<String, SyncFailure>> Function(
  SignedTransaction transaction,
  Network network,
);

/// What a wallet handle may ask of the spend writer. Implemented by
/// [SpendWriter]; a test wallet without native stores refuses everything.
abstract interface class WalletSpender {
  Future<Result<UnsignedSpend, SyncFailure>> build(
    WalletKey key,
    WalletRevision revision,
    SpendRequest request,
  );
  Future<Result<UnsignedSpend, SyncFailure>> prepareFunding(
    WalletKey key,
    WalletRevision revision,
    BitcoinSpendRequest request, {
    required String context,
  });
  Future<Result<UnsignedSpend, SyncFailure>> bump(
    WalletKey key,
    WalletRevision revision,
    BumpFeeRequest request,
  );
  Future<Result<List<UnsignedSpend>, SyncFailure>> consolidate(
    WalletKey key,
    WalletRevision revision,
    ConsolidationRequest request,
  );
  Future<Result<SpendReceipt, SyncFailure>> broadcast(SignedSpend spend);
  Future<Result<void, SyncFailure>> check(
    WalletKey key,
    WalletRevision revision,
  );
  Future<Result<SignatureCheck, SyncFailure>> originalSignatures(
    WalletKey key,
    WalletRevision revision,
    String txid,
  );
  Future<Result<String, SyncFailure>> annotate(
    WalletKey key,
    WalletRevision revision,
    String psbt,
  );
  Future<Result<BigInt, SyncFailure>> liquidAmountToAddress(
    WalletKey key,
    WalletRevision revision,
    String pset,
    String address,
  );

  Future<Result<LiquidPsetEffect, SyncFailure>> liquidEffect(
    WalletKey key,
    WalletRevision revision,
    String pset,
  );
}

/// The protections a spend's inputs are checked against.
final class _Policy {
  /// The freezes read for this command, then those its reconcile restored.
  final Set<Outpoint> frozen;

  /// Reserved by a session other than the spend's owner, or for another
  /// wallet: never spendable here.
  final Set<Outpoint> reserved;

  /// Reserved by the attested owner for this wallet only.
  final Set<Outpoint> owned;

  _Policy(Set<Outpoint> frozen, this.reserved, Set<Outpoint> owned)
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

/// Native spends, as commands of the single writer.
///
/// Each command follows one order: health admission and generation check →
/// writer lock → durable intent → native wallet opened fresh from its store →
/// freezes and reservations read → one build → check of the effective inputs,
/// outputs, network and owner → persistence of the native changes, refused
/// build included → native close → release → hand-out. A persistence failure
/// never hands a transaction out; no native wallet outlives its command.
final class SpendWriter implements WalletSpender {
  final WriterSession _session;
  final FreezeAuthority _freezes;
  final InputReservationPort _reservations;
  final FundingReservationPort? _fundingReservations;
  final NativeSpendSessions _natives;
  final SpendTransport _send;
  final bool Function() _closed;
  void Function(WalletKey key)? onBroadcastAccepted;

  /// Keys whose post-broadcast persistence AND fallback `markNeedsSync` both
  /// failed, blocked in-memory until a sync settles with `needsSync == false`.
  final Set<WalletKey> _unpersistedBroadcasts = {};

  /// Commands in flight outside [WriterSession.run], awaited by [close].
  final Set<Future<void>> _requests = {};

  SpendWriter({
    required this._session,
    required this._freezes,
    required this._reservations,
    this._fundingReservations,
    required this._natives,
    required this._send,
    required this._closed,
    this.onBroadcastAccepted,
  });

  /// Clears an in-memory post-broadcast block after a settled sync.
  void clearUnpersistedBroadcast(WalletKey key) =>
      _unpersistedBroadcasts.remove(key);

  Future<T> _trackRequest<T>(Future<T> Function() action) {
    final future = action();
    late final Future<void> tracked;
    tracked = future
        .then<void>((_) {}, onError: (Object _, StackTrace _) {})
        .whenComplete(() => _requests.remove(tracked));
    _requests.add(tracked);
    return future;
  }

  /// Broadcasts through the servers [connections] selects.
  static SpendTransport transport(WalletConnectionPort connections) =>
      (transaction, network) async => switch ((transaction, network)) {
        (SignedBitcoinTransaction(:final bytes), BitcoinNetwork network) =>
          broadcastBitcoinTransaction(
            bytes,
            network: network,
            connections: connections,
          ),
        (SignedPset(:final pset), LiquidNetwork network) =>
          broadcastLiquidTransaction(
            pset,
            network: network,
            connections: connections,
          ),
        _ => const Err(SyncInvalidTransactionFailure()),
      };

  RevisionStoreDatasource get _revisions => _session.revisions;

  Future<_Policy> _policy(WalletKey key, SpendOwner? owner) async {
    final frozen = WriterSession.value(await _freezes.forbiddenInputs());
    return _policyWith(key, owner, frozen);
  }

  Future<_Policy> _policyWith(
    WalletKey key,
    SpendOwner? owner,
    Set<Outpoint> frozen,
  ) async {
    final reserved = <Outpoint>{};
    final owned = <Outpoint>{};
    // A failed read is never an empty set: the spend is refused.
    for (final reservation in WriterSession.value(
      await _reservations.reservations(),
    )) {
      final mine =
          owner != null &&
          reservation.protocol == owner.protocol &&
          reservation.session == owner.session &&
          reservation.walletId == key.id &&
          reservation.network == key.network;
      (mine ? owned : reserved).add(reservation.outpoint);
    }
    return _Policy(frozen, reserved, owned);
  }

  Future<Result<T, SyncFailure>> _withSpendLock<T>(
    WalletKey key,
    Future<Result<T, SyncFailure>> Function() operation,
  ) async {
    if (_closed()) return const Err(SyncClosedFailure());
    if (nativeKeyFailure(key) case final failure?) return Err(failure);
    final acquisition = await WriterLock.acquireWriter(
      _session.documentsDirectory,
      key,
      diagnostics: LeaseDiagnostics(
        role: LeaseRole.writer,
        intent: LeaseIntent.spend,
        scope: _session.leaseScope,
        sink: _session.diagnostics,
      ),
    );
    if (acquisition case Err(:final failure)) return Err(failure);
    final lock = (acquisition as Ok<WriterLock, SyncFailure>).value;
    try {
      return await operation();
    } finally {
      lock.release();
      _revisions.onWriteReleased?.call(key);
    }
  }

  /// Health admission under an already-held [WriterLock].
  Future<
    Result<
      ({RevisionRecord record, PublicWalletDescriptor descriptor}),
      SyncFailure
    >
  >
  _admitHealth(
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
    if (File(recoveryMarkerPath(_session.documentsDirectory)).existsSync()) {
      return const Err(SyncSpendBlockedFailure());
    }
    if (_unpersistedBroadcasts.contains(key)) {
      return const Err(SyncSpendBlockedFailure(needsSync: true));
    }
    final record = _revisions.record(key);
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
      descriptor = await _session.descriptor(key);
    } on WriterRefusal {
      return const Err(SyncSpendBlockedFailure());
    }
    if (record.descriptorHash != descriptorDigest(descriptor)) {
      return const Err(SyncSpendBlockedFailure());
    }
    return Ok((record: record, descriptor: descriptor));
  }

  /// Health admission inside [_run], where [WriterSession.run] already holds
  /// the writer lock and resolved [descriptor].
  void _admitBitcoinUnderLock(
    WalletKey key,
    RevisionRecord record,
    BitcoinWalletDescriptor descriptor,
  ) {
    if (File(recoveryMarkerPath(_session.documentsDirectory)).existsSync()) {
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
  Future<T> _command<T, N>(
    WalletKey key,
    RevisionRecord record,
    Future<N> Function() open,
    Future<T> Function(N native) operation, {
    required bool Function(N native) persist,
    required void Function(N native) close,
    Future<void> Function(N native)? prepare,
  }) async {
    _revisions.begin(key, WriteIntent.load);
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
        _session.finish(key);
      } else if (persisted == false) {
        _session.cancelUnchanged(key, record);
      }
    }
    if (refusal != null) throw WriterRefusal(refusal);
    return result;
  }

  Future<Result<T, SyncFailure>> _run<T>(
    WalletKey key,
    WalletRevision revision,
    Future<T> Function(RevisionRecord record, PublicWalletDescriptor descriptor)
    operation, {
    bool checkSpendHealth = false,
  }) async {
    if (_closed()) return const Err(SyncClosedFailure());
    if (key != revision.key) return const Err(SyncNotFoundFailure());
    return _session.run(
      key,
      WriteIntent.load,
      () async {
        final record = _session.active(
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
        return operation(record, await _session.descriptor(key));
      },
      expectedLifecycle: internalWalletRevisionLifecycle(revision),
      spend: true,
    );
  }

  /// Makes the native user-freeze locks of [native], held under its wallet's
  /// lease, match the freezes, and adds to [policy] any freeze the labels had
  /// lost. Fail-closed: a freeze that cannot be read refuses the command. The
  /// lock changes are staged; the command persists them.
  Future<void> _syncLocks(
    WalletKey key,
    NativeBitcoinSpend native,
    _Policy policy,
  ) async {
    switch (await _freezes.syncNativeFreezeLocks(native, walletId: key.id)) {
      case Ok(:final value):
        policy.frozen.addAll(value);
      case Err(:final failure):
        throw SpendRefusal(failure);
    }
  }

  /// [_syncLocks] on a native wallet of its own, for commands that run
  /// inside the freeze queue and so cannot reconcile there. Returns the
  /// record of the store after it.
  Future<RevisionRecord> _syncLocksBeforeGuard(
    WalletKey key,
    WalletLifecycleToken lifecycle,
    BitcoinWalletDescriptor descriptor,
  ) async {
    final record = _session.active(key, expectedLifecycle: lifecycle);
    final policy = _Policy(const {}, const {}, const {});
    await _command<void, NativeBitcoinSpend>(
      key,
      record,
      () => _natives.bitcoin(descriptor),
      (native) => _syncLocks(key, native, policy),
      persist: (native) => native.persist(),
      close: (native) => native.close(),
    );
    return _session.active(key, expectedLifecycle: lifecycle);
  }

  WalletRevision _committed(WalletKey key) =>
      _revisions.record(key)?.state.stamp ??
      (throw const WriterRefusal(SyncNotFoundFailure()));

  @override
  Future<Result<UnsignedSpend, SyncFailure>> build(
    WalletKey key,
    WalletRevision revision,
    SpendRequest request,
  ) => _run(key, revision, (record, descriptor) async {
    switch ((descriptor, request)) {
      case (
        final BitcoinWalletDescriptor bitcoin,
        final BitcoinSpendRequest request,
      ):
        _admitBitcoinUnderLock(key, record, bitcoin);
        return _buildBitcoin(
          key,
          record,
          bitcoin,
          request,
          await _policy(key, request.owner),
        );
      case (
        final LiquidWalletDescriptor liquid,
        final LiquidSpendRequest request,
      ):
        switch (await _natives.liquidAddressNetwork(request.address)) {
          case Ok(:final value) when value == key.network:
            break;
          case _:
            throw const WriterRefusal(SyncInvalidAddressFailure());
        }
        final policy = await _policy(key, null);
        final excluded = {...policy.excluded, ...request.exclude};
        final pset = await _command(
          key,
          record,
          () => _natives.liquid(liquid),
          (native) async {
            final coins = {
              for (final coin in await native.coins()) coin.outpoint,
            };
            final available = coins.difference(excluded);
            var inputs = request.selected;
            if (inputs != null) {
              if (policy.check(inputs) case final hit?) throw SpendRefusal(hit);
              if (inputs.isEmpty || !available.containsAll(inputs)) {
                throw const SpendRefusal(SyncNoSpendableInputsFailure());
              }
            } else if (coins.any(excluded.contains)) {
              // LWK's coin selection cannot exclude: name the others.
              inputs = available;
            }
            if (inputs != null && inputs.isEmpty) {
              throw const SpendRefusal(SyncNoSpendableInputsFailure());
            }
            final pset = await native.build(request, inputs);
            _checkLiquid(pset, policy, request.exclude);
            return pset;
          },
          persist: (_) => false,
          close: (native) => native.close(),
        );
        return UnsignedSpend(
          revision: _committed(key),
          encoded: pset,
          inputs: _liquidInputs(pset),
        );
      case _:
        throw const WriterRefusal(SyncUnsupportedNetworkFailure());
    }
  }, checkSpendHealth: key.network is BitcoinNetwork);

  /// The durable native stage shared by ordinary builds and funding. It
  /// assumes the caller already owns the wallet writer lease and policy.
  Future<UnsignedSpend> _buildBitcoin(
    WalletKey key,
    RevisionRecord record,
    BitcoinWalletDescriptor descriptor,
    BitcoinSpendRequest request,
    _Policy policy, {
    bool funding = false,
  }) async {
    if (request.selected case final selected?) {
      if (policy.check(selected, exempt: policy.owned) case final hit?) {
        throw WriterRefusal(hit);
      }
    }
    // Transient protections only. A user freeze is a native lock, which the
    // builder honours for its optional inputs; the checks around the build
    // cover the inputs a lock does not, the selected ones.
    final excluded = {...policy.reserved, ...request.exclude};
    final built = await _command(
      key,
      record,
      () => _natives.bitcoin(descriptor),
      (native) async {
        final built = native.build(request, excluded);
        if (policy.check(built.inputs, exempt: policy.owned) case final hit?) {
          throw SpendRefusal(hit);
        }
        if (built.inputs.any(request.exclude.contains) ||
            !native.paysAsRequested(built.encoded, request)) {
          throw const SpendRefusal(SyncSpendRefusedFailure());
        }
        if (funding) {
          final selected = request.selected;
          if (built.inputs.isEmpty ||
              built.inputs.toSet().length != built.inputs.length ||
              (request.selectedOnly &&
                  (selected == null ||
                      selected.isEmpty ||
                      selected.toSet().length != selected.length ||
                      built.inputs.length != selected.length ||
                      !built.inputs.toSet().containsAll(selected))) ||
              !isUnfinalisedNativeSegwitFunding(built)) {
            throw const SpendRefusal(SyncInvalidTransactionFailure());
          }
        }
        return built;
      },
      persist: (native) => native.persist(),
      close: (native) => native.close(),
      // A funding build runs inside the freeze queue, where its caller has
      // already reconciled.
      prepare: funding
          ? null
          : (NativeBitcoinSpend native) => _syncLocks(key, native, policy),
    );
    return UnsignedSpend(
      revision: _committed(key),
      encoded: built.encoded,
      inputs: built.inputs,
      owner: request.owner,
      isToSelf: built.isToSelf,
    );
  }

  @override
  Future<Result<UnsignedSpend, SyncFailure>> prepareFunding(
    WalletKey key,
    WalletRevision revision,
    BitcoinSpendRequest request, {
    required String context,
  }) => _trackRequest(() async {
    final result = await _prepareFunding(key, revision, request, context);
    if (result case Err(:final failure)) {
      _session.reportSpendFailure(key, failure);
    } else {
      _session.reportSpendSuccess(key);
    }
    return result;
  });

  Future<Result<UnsignedSpend, SyncFailure>> _prepareFunding(
    WalletKey key,
    WalletRevision revision,
    BitcoinSpendRequest request,
    String context,
  ) async {
    if (_closed()) return const Err(SyncClosedFailure());
    if (key != revision.key) return const Err(SyncNotFoundFailure());
    final funding = _fundingReservations;
    if (funding == null) return const Err(SyncSpendRefusedFailure());
    if (nativeKeyFailure(key) case final failure?) return Err(failure);
    if (key.network is! BitcoinNetwork) {
      return const Err(SyncUnsupportedNetworkFailure());
    }
    if (request.owner == null ||
        context.isEmpty ||
        context.length > 4096 ||
        utf8.encode(context).length > 4096 ||
        (request.selectedOnly &&
            (request.selected == null || request.selected?.isEmpty == true))) {
      return const Err(SyncSpendRefusedFailure());
    }
    return _withSpendLock(key, () async {
      try {
        if (_closed()) return const Err(SyncClosedFailure());
        final admitted = await _admitHealth(
          key,
          expectedLifecycle: internalWalletRevisionLifecycle(revision),
        );
        if (admitted case Err(:final failure)) return Err(failure);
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
        if (descriptor is! BitcoinWalletDescriptor ||
            descriptor.scriptType != ScriptType.bip84 ||
            !descriptor.externalDescriptor.startsWith('wpkh(') ||
            !descriptor.internalDescriptor.startsWith('wpkh(')) {
          return const Err(SyncSpendRefusedFailure());
        }
        // Under the lease, before the queue: the build below runs inside it.
        final record = await _syncLocksBeforeGuard(
          key,
          internalWalletRevisionLifecycle(revision),
          descriptor,
        );
        // Same lock order as broadcast. Never call _policy(), build(),
        // WriterSession.run() or another freeze read inside this callback.
        return await _freezes.guard((frozen) async {
          final policy = await _policyWith(key, request.owner, frozen);
          final spend = await _buildBitcoin(
            key,
            record,
            descriptor,
            request,
            policy,
            funding: true,
          );
          WriterSession.value(
            await funding.reserve(key: key, spend: spend, context: context),
          );
          // External protocols can publish a reservation without taking our
          // writer lease. A late overlap must refuse hand-out, retaining both
          // durable obligations for host reconciliation.
          final reserved = await _policyWith(key, request.owner, frozen);
          if (reserved.check(spend.inputs, exempt: reserved.owned)
              case final hit?) {
            throw WriterRefusal(hit);
          }
          if (!reserved.owned.containsAll(spend.inputs)) {
            throw const WriterRefusal(SyncSpendRefusedFailure());
          }
          return spend;
        });
      } on Exception catch (error) {
        return Err(WriterSession.mapFailure(error));
      }
    });
  }

  /// Publishes a protocol reservation while the exact coins are still
  /// admitted. The callback must only write to Payjoin's local store.
  Future<Result<void, SyncFailure>> reservePayjoinInputs(
    WalletKey key,
    Set<Outpoint> inputs,
    String sessionId,
    Future<void> Function() persist, {
    WalletRevision? expectedLifecycle,
    bool Function()? catalogueIsCurrent,
  }) => _trackRequest(
    () => _reservePayjoinInputs(
      key,
      Set.unmodifiable(inputs),
      sessionId,
      persist,
      expectedLifecycle: expectedLifecycle,
      catalogueIsCurrent: catalogueIsCurrent,
    ),
  );

  Future<Result<void, SyncFailure>> _reservePayjoinInputs(
    WalletKey key,
    Set<Outpoint> inputs,
    String sessionId,
    Future<void> Function() persist, {
    WalletRevision? expectedLifecycle,
    bool Function()? catalogueIsCurrent,
  }) async {
    if (_closed()) return const Err(SyncClosedFailure());
    if (catalogueIsCurrent?.call() == false) {
      return const Err(SyncClosedFailure());
    }
    if (expectedLifecycle != null && expectedLifecycle.key != key) {
      return const Err(SyncNotFoundFailure());
    }
    if (key.network is! BitcoinNetwork || inputs.isEmpty || sessionId.isEmpty) {
      return const Err(SyncSpendRefusedFailure());
    }
    return _withSpendLock(key, () async {
      try {
        if (_closed()) return const Err(SyncClosedFailure());
        if (catalogueIsCurrent?.call() == false) {
          return const Err(SyncClosedFailure());
        }
        final admitted = await _admitHealth(
          key,
          expectedLifecycle: expectedLifecycle == null
              ? null
              : internalWalletRevisionLifecycle(expectedLifecycle),
        );
        if (admitted case Err(:final failure)) return Err(failure);
        final admittedValue =
            (admitted
                    as Ok<
                      ({
                        RevisionRecord record,
                        PublicWalletDescriptor descriptor,
                      }),
                      SyncFailure
                    >)
                .value;
        if (expectedLifecycle != null &&
            !admittedValue.record.state.stamp.sameLifecycle(
              expectedLifecycle,
            )) {
          return const Err(SyncNotFoundFailure());
        }
        final descriptor = admittedValue.descriptor;
        if (descriptor is! BitcoinWalletDescriptor) {
          return const Err(SyncSpendRefusedFailure());
        }
        // Under the lease, before the queue the reservation is written in.
        await _syncLocksBeforeGuard(
          key,
          internalWalletRevisionLifecycle(admittedValue.record.state.stamp),
          descriptor,
        );
        return await _freezes.guard<void>((frozen) async {
          if (catalogueIsCurrent?.call() == false) {
            throw const WriterRefusal(SyncClosedFailure());
          }
          final policy = await _policyWith(key, null, frozen);
          if (policy.check(inputs) case final failure?) {
            throw WriterRefusal(failure);
          }
          final native = await _natives.bitcoin(descriptor);
          try {
            if (!native.unspent().containsAll(inputs)) {
              throw const WriterRefusal(SyncNoSpendableInputsFailure());
            }
          } finally {
            native.close();
          }
          if (catalogueIsCurrent?.call() == false) {
            throw const WriterRefusal(SyncClosedFailure());
          }
          await persist();
          final published = await _policyWith(
            key,
            SpendOwner(protocol: 'payjoin', session: sessionId),
            frozen,
          );
          if (published.check(inputs, exempt: published.owned)
              case final hit?) {
            throw WriterRefusal(hit);
          }
          if (!published.owned.containsAll(inputs)) {
            throw const WriterRefusal(SyncSpendRefusedFailure());
          }
        });
      } on Exception catch (error) {
        return Err(WriterSession.mapFailure(error));
      }
    });
  }

  List<Outpoint> _liquidInputs(String pset) => _natives.psetInputs(pset);

  void _checkLiquid(String pset, _Policy policy, Set<Outpoint> exclude) {
    final inputs = _liquidInputs(pset);
    if (policy.check(inputs) case final hit?) throw SpendRefusal(hit);
    if (inputs.any(exclude.contains)) {
      throw const SpendRefusal(SyncSpendRefusedFailure());
    }
  }

  @override
  Future<Result<UnsignedSpend, SyncFailure>> bump(
    WalletKey key,
    WalletRevision revision,
    BumpFeeRequest request,
  ) => _run(key, revision, (record, descriptor) async {
    if (descriptor is! BitcoinWalletDescriptor) {
      throw const WriterRefusal(SyncUnsupportedNetworkFailure());
    }
    _admitBitcoinUnderLock(key, record, descriptor);
    final policy = await _policy(key, request.owner);
    var original = const <Outpoint>{};
    final built = await _command(
      key,
      record,
      () => _natives.bitcoin(descriptor),
      (native) async {
        final check = await native.originalSignatures(request.txid);
        if (check != SignatureCheck.valid) {
          throw SpendRefusal(SyncOriginalSignaturesFailure(check));
        }
        final inputs = native.transactionInputs(request.txid);
        if (inputs == null) {
          throw const SpendRefusal(SyncSpendRefusedFailure());
        }
        original = inputs.toSet();
        final built = native.bumpFee(request.txid, request.fee);
        // The bump builder cannot exclude a reservation, and a native lock
        // never covers an input it must keep: the inputs it picked are
        // checked. Only the original's inputs may keep its owner's
        // reservations; an input the builder added faces every protection.
        if (policy.check(
              built.inputs,
              exempt: policy.owned.intersection(original),
            )
            case final hit?) {
          throw SpendRefusal(hit);
        }
        if (!native.keepsPayees(built.encoded, request.txid)) {
          throw const SpendRefusal(SyncSpendRefusedFailure());
        }
        return built;
      },
      persist: (native) => native.persist(),
      close: (native) => native.close(),
      prepare: (native) => _syncLocks(key, native, policy),
    );
    // A protocol can reserve an input without taking this lease: read the
    // reservations again right before the hand-out.
    final refreshed = await _policyWith(key, request.owner, policy.frozen);
    if (refreshed.check(
          built.inputs,
          exempt: refreshed.owned.intersection(original),
        )
        case final hit?) {
      throw WriterRefusal(hit);
    }
    return UnsignedSpend(
      revision: _committed(key),
      encoded: built.encoded,
      inputs: built.inputs,
      owner: request.owner,
      replacing: request.txid,
    );
  }, checkSpendHealth: true);

  @override
  Future<Result<List<UnsignedSpend>, SyncFailure>> consolidate(
    WalletKey key,
    WalletRevision revision,
    ConsolidationRequest request,
  ) => _run(key, revision, (record, descriptor) async {
    if (descriptor is! LiquidWalletDescriptor) {
      throw const WriterRefusal(SyncUnsupportedNetworkFailure());
    }
    final policy = await _policy(key, null);
    final psets = await _command(
      key,
      record,
      () => _natives.liquid(descriptor),
      (native) async {
        final coins = await native.coins();
        final List<String> psets;
        if (coins.any((coin) => policy.excluded.contains(coin.outpoint))) {
          // LWK's helper cannot exclude: batch the others explicitly.
          final eligible = [
            for (final coin in coins)
              if (coin.confirmed && !policy.excluded.contains(coin.outpoint))
                coin.outpoint,
          ];
          if (eligible.length <= request.highUtxoThreshold) return <String>[];
          psets = await native.consolidate(request, eligible);
        } else {
          psets = await native.consolidateAll(request);
        }
        // Every batch is checked: one protected input refuses them all.
        for (final pset in psets) {
          _checkLiquid(pset, policy, const {});
        }
        return psets;
      },
      persist: (_) => false,
      close: (native) => native.close(),
    );
    final revision = _committed(key);
    return [
      for (final pset in psets)
        UnsignedSpend(
          revision: revision,
          encoded: pset,
          inputs: _liquidInputs(pset),
        ),
    ];
  });

  @override
  Future<Result<SignatureCheck, SyncFailure>> originalSignatures(
    WalletKey key,
    WalletRevision revision,
    String txid,
  ) => _run(key, revision, (record, descriptor) async {
    if (descriptor is! BitcoinWalletDescriptor) {
      throw const WriterRefusal(SyncUnsupportedNetworkFailure());
    }
    return _command(
      key,
      record,
      () => _natives.bitcoin(descriptor),
      (native) => native.originalSignatures(txid),
      persist: (native) => native.persist(),
      close: (native) => native.close(),
    );
  });

  @override
  Future<Result<String, SyncFailure>> annotate(
    WalletKey key,
    WalletRevision revision,
    String psbt,
  ) => _run(key, revision, (record, descriptor) async {
    if (descriptor is! BitcoinWalletDescriptor) {
      throw const WriterRefusal(SyncUnsupportedNetworkFailure());
    }
    return _command(
      key,
      record,
      () => _natives.bitcoin(descriptor),
      (native) async {
        try {
          return native.annotate(psbt);
        } on Exception {
          throw const SpendRefusal(SyncInvalidTransactionFailure());
        }
      },
      persist: (native) => native.persist(),
      close: (native) => native.close(),
    );
  });

  @override
  Future<Result<BigInt, SyncFailure>> liquidAmountToAddress(
    WalletKey key,
    WalletRevision revision,
    String pset,
    String address,
  ) => _run(key, revision, (record, descriptor) async {
    if (descriptor is! LiquidWalletDescriptor) {
      throw const WriterRefusal(SyncUnsupportedNetworkFailure());
    }
    return _command(
      key,
      record,
      () => _natives.liquid(descriptor),
      (native) => native.amountToAddress(pset, address),
      persist: (_) => false,
      close: (native) => native.close(),
    );
  });

  @override
  Future<Result<LiquidPsetEffect, SyncFailure>> liquidEffect(
    WalletKey key,
    WalletRevision revision,
    String pset,
  ) => _run(key, revision, (record, descriptor) async {
    if (descriptor is! LiquidWalletDescriptor) {
      throw const WriterRefusal(SyncUnsupportedNetworkFailure());
    }
    return _command(
      key,
      record,
      () => _natives.liquid(descriptor),
      (native) => native.effect(pset),
      persist: (_) => false,
      close: (native) => native.close(),
    );
  });

  @override
  Future<Result<void, SyncFailure>> check(
    WalletKey key,
    WalletRevision revision,
  ) => _trackRequest(() {
    if (_closed()) return Future.value(const Err(SyncClosedFailure()));
    if (key != revision.key) {
      return Future.value(const Err(SyncNotFoundFailure()));
    }
    if (key.network is! BitcoinNetwork) {
      return Future.value(const Err(SyncUnsupportedNetworkFailure()));
    }
    return _withSpendLock(key, () async {
      if (_closed()) return const Err(SyncClosedFailure());
      try {
        return (await _admitHealth(
          key,
          expectedLifecycle: internalWalletRevisionLifecycle(revision),
        )).map((_) {});
      } on Exception catch (error) {
        return Err(WriterSession.mapFailure(error));
      }
    });
  });

  Future<Result<void, SyncFailure>> withRevisionAdmission(
    WalletKey key,
    Future<void> Function(RevisionAdmission) use,
  ) => _trackRequest(
    () => _withSpendLock(key, () async {
      if (_closed()) return const Err(SyncClosedFailure());
      final Result<
        ({RevisionRecord record, PublicWalletDescriptor descriptor}),
        SyncFailure
      >
      admitted;
      try {
        admitted = await _admitHealth(key, requireBitcoin: false);
      } on Exception catch (error) {
        return Err(WriterSession.mapFailure(error));
      }
      if (admitted case Err(:final failure)) return Err(failure);
      final value =
          (admitted
                  as Ok<
                    ({
                      RevisionRecord record,
                      PublicWalletDescriptor descriptor,
                    }),
                    SyncFailure
                  >)
              .value;
      var active = true;
      final admission = _RevisionAdmission(
        revision: value.record.state.stamp,
        descriptor: value.descriptor,
        natives: _natives,
        isActive: () => active && !_closed(),
      );
      try {
        await use(admission);
      } finally {
        active = false;
      }
      return const Ok(null);
    }),
  );

  /// Checks native unspentness, freezes, and reservations for [selected] under
  /// short [WriterLock].
  Future<Result<void, SyncFailure>> checkBitcoinSelection(
    WalletKey key,
    Set<Outpoint> selected,
  ) {
    final selection = Set<Outpoint>.unmodifiable(selected);
    return _trackRequest(
      () => _withSpendLock(key, () async {
        if (_closed()) return const Err(SyncClosedFailure());
        try {
          final admitted = await _admitHealth(key);
          if (admitted case Err(:final failure)) return Err(failure);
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
          if (descriptor is! BitcoinWalletDescriptor) {
            return const Err(SyncUnsupportedNetworkFailure());
          }
          final frozen = WriterSession.value(await _freezes.forbiddenInputs());
          if (selection.isEmpty) {
            await _policyWith(key, null, frozen);
            return const Ok(null);
          }
          final labelBlocked = selection.where(frozen.contains).toSet();
          if (labelBlocked.isNotEmpty) {
            return Err(SyncProtectedInputsFailure(frozen: labelBlocked));
          }
          final policy = await _policyWith(key, null, frozen);
          final native = await _natives.bitcoin(descriptor);
          try {
            policy.frozen.addAll(native.lockedOutpoints());
            if (policy.check(selection) case final hit?) {
              return Err(hit);
            }
            if (!native.unspent().containsAll(selection)) {
              return const Err(SyncNoSpendableInputsFailure());
            }
            return const Ok(null);
          } finally {
            native.close();
          }
        } on Exception catch (error) {
          return Err(WriterSession.mapFailure(error));
        }
      }),
    );
  }

  /// Verifies under short [WriterLock] that [outputs] pay [amountSat] to
  /// [recipientScript] and every non-recipient output script belongs to [key].
  Future<Result<bool, SyncFailure>> verifyBitcoinPayinOutputs(
    WalletKey key, {
    required Uint8List recipientScript,
    required int amountSat,
    required List<({Uint8List scriptPubkey, int valueSat})> outputs,
  }) {
    final target = Uint8List.fromList(recipientScript);
    final entries = [
      for (final output in outputs)
        (
          scriptPubkey: Uint8List.fromList(output.scriptPubkey),
          valueSat: output.valueSat,
        ),
    ];
    return _trackRequest(
      () => _withSpendLock(key, () async {
        if (_closed()) return const Err(SyncClosedFailure());
        try {
          final admitted = await _admitHealth(key);
          if (admitted case Err(:final failure)) return Err(failure);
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
          if (descriptor is! BitcoinWalletDescriptor) {
            return const Err(SyncUnsupportedNetworkFailure());
          }
          var paid = 0;
          final changeScripts = <Uint8List>[];
          for (final output in entries) {
            if (_bytesEqual(output.scriptPubkey, target)) {
              paid += output.valueSat;
            } else {
              changeScripts.add(output.scriptPubkey);
            }
          }
          if (paid != amountSat) return const Ok(false);
          if (changeScripts.isEmpty) return const Ok(true);
          final native = await _natives.bitcoin(descriptor);
          try {
            return Ok(native.ownsScripts(changeScripts));
          } finally {
            native.close();
          }
        } on Exception catch (error) {
          return Err(WriterSession.mapFailure(error));
        }
      }),
    );
  }

  /// Under short [WriterLock], verifies [expectedLifecycle] if given, checks
  /// that all [psbt] inputs belong to [key], and reports script ownership for
  /// every [psbt] output (keyed by lowercase hex scriptPubkey).
  Future<
    Result<
      ({
        WalletRevision revision,
        bool ownsInputs,
        Map<String, bool> scriptOwnership,
      }),
      SyncFailure
    >
  >
  checkPsbtFunding(
    WalletKey key,
    String psbt, {
    WalletRevision? expectedLifecycle,
  }) => _trackRequest(
    () => _withSpendLock(key, () async {
      if (_closed()) return const Err(SyncClosedFailure());
      if (expectedLifecycle != null && expectedLifecycle.key != key) {
        return const Err(SyncNotFoundFailure());
      }
      final BitcoinPsbtFacts facts;
      switch (inspectBitcoinPsbt(psbt)) {
        case Ok(:final value):
          facts = value;
        case Err():
          return const Err(SyncInvalidTransactionFailure());
      }
      try {
        final admitted = await _admitHealth(
          key,
          expectedLifecycle: expectedLifecycle == null
              ? null
              : internalWalletRevisionLifecycle(expectedLifecycle),
        );
        if (admitted case Err(:final failure)) return Err(failure);
        final admittedValue =
            (admitted
                    as Ok<
                      ({
                        RevisionRecord record,
                        PublicWalletDescriptor descriptor,
                      }),
                      SyncFailure
                    >)
                .value;
        if (expectedLifecycle != null &&
            !admittedValue.record.state.stamp.sameLifecycle(
              expectedLifecycle,
            )) {
          return const Err(SyncNotFoundFailure());
        }
        final descriptor = admittedValue.descriptor;
        if (descriptor is! BitcoinWalletDescriptor) {
          return const Err(SyncUnsupportedNetworkFailure());
        }
        final native = await _natives.bitcoin(descriptor);
        try {
          final ownedOutputs = native.ownedOutputs();
          final ownsInputs =
              facts.inputs.isNotEmpty &&
              facts.inputs.every(
                (input) => ownedOutputs.contains(input.outpoint),
              );
          final scriptOwnership = <String, bool>{};
          for (final output in facts.outputs) {
            final script = Uint8List.fromList(output.scriptPubkey);
            final hex = _hex(script);
            scriptOwnership.putIfAbsent(
              hex,
              () => native.ownsScripts([script]),
            );
          }
          return Ok((
            revision: admittedValue.record.state.stamp,
            ownsInputs: ownsInputs,
            scriptOwnership: Map.unmodifiable(scriptOwnership),
          ));
        } finally {
          native.close();
        }
      } on Exception catch (error) {
        return Err(WriterSession.mapFailure(error));
      }
    }),
  );

  /// Loads the exact [OwnershipIndex] directly from BDK under short
  /// [WriterLock] and health admission, without snapshot projections.
  Future<
    Result<({WalletRevision revision, OwnershipIndex ownership}), SyncFailure>
  >
  capturePayjoinOwnership(WalletKey key) => _trackRequest(
    () => _withSpendLock(key, () async {
      if (_closed()) return const Err(SyncClosedFailure());
      try {
        final admitted = await _admitHealth(key);
        if (admitted case Err(:final failure)) return Err(failure);
        final admittedValue =
            (admitted
                    as Ok<
                      ({
                        RevisionRecord record,
                        PublicWalletDescriptor descriptor,
                      }),
                      SyncFailure
                    >)
                .value;
        final descriptor = admittedValue.descriptor;
        if (descriptor is! BitcoinWalletDescriptor) {
          return const Err(SyncUnsupportedNetworkFailure());
        }
        final revision = admittedValue.record.state.stamp;
        final native = await _natives.bitcoin(descriptor);
        try {
          return Ok((
            revision: revision,
            ownership: native.ownershipIndex(revision),
          ));
        } finally {
          native.close();
        }
      } on Exception catch (error) {
        return Err(WriterSession.mapFailure(error));
      }
    }),
  );

  /// Verifies [expectedLifecycle] and [catalogueIsCurrent] under [WriterLock],
  /// then annotates [psbt] with this wallet's derivations.
  Future<Result<String, SyncFailure>> annotatePayjoin(
    WalletKey key,
    String psbt, {
    required WalletRevision expectedLifecycle,
    bool Function()? catalogueIsCurrent,
  }) => _trackRequest(
    () => _withSpendLock(key, () async {
      if (_closed()) return const Err(SyncClosedFailure());
      if (catalogueIsCurrent?.call() == false) {
        return const Err(SyncClosedFailure());
      }
      if (expectedLifecycle.key != key) {
        return const Err(SyncNotFoundFailure());
      }
      try {
        final admitted = await _admitHealth(
          key,
          expectedLifecycle: internalWalletRevisionLifecycle(expectedLifecycle),
        );
        if (admitted case Err(:final failure)) return Err(failure);
        final admittedValue =
            (admitted
                    as Ok<
                      ({
                        RevisionRecord record,
                        PublicWalletDescriptor descriptor,
                      }),
                      SyncFailure
                    >)
                .value;
        if (!admittedValue.record.state.stamp.sameLifecycle(
          expectedLifecycle,
        )) {
          return const Err(SyncNotFoundFailure());
        }
        if (catalogueIsCurrent?.call() == false) {
          return const Err(SyncClosedFailure());
        }
        final descriptor = admittedValue.descriptor;
        if (descriptor is! BitcoinWalletDescriptor) {
          return const Err(SyncUnsupportedNetworkFailure());
        }
        return Ok(
          await _command(
            key,
            admittedValue.record,
            () => _natives.bitcoin(descriptor),
            (native) async {
              if (catalogueIsCurrent?.call() == false) {
                throw const SpendRefusal(SyncClosedFailure());
              }
              try {
                return native.annotate(psbt);
              } on Exception {
                throw const SpendRefusal(SyncInvalidTransactionFailure());
              }
            },
            persist: (native) => native.persist(),
            close: (native) => native.close(),
          ),
        );
      } on Exception catch (error) {
        return Err(WriterSession.mapFailure(error));
      }
    }),
  );

  static bool _bytesEqual(Uint8List a, Uint8List b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  static String _hex(Uint8List bytes) =>
      bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

  Future<bool> hasTransaction(WalletKey key, String txid) =>
      _trackRequest(() async {
        if (_closed() || key.network is! BitcoinNetwork) return false;
        final acquisition = await WriterLock.acquireWriter(
          _session.documentsDirectory,
          key,
          diagnostics: LeaseDiagnostics(
            role: LeaseRole.writer,
            intent: LeaseIntent.spend,
            scope: _session.leaseScope,
            sink: _session.diagnostics,
          ),
        );
        if (acquisition case Err()) return false;
        final lock = (acquisition as Ok<WriterLock, SyncFailure>).value;
        try {
          if (_closed()) return false;
          final admitted = await _admitHealth(key);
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
          final native = await _natives.bitcoin(descriptor);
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

  Future<Result<SpendReceipt, SyncFailure>> _broadcastBitcoin(
    SignedSpend spend,
    BitcoinNetwork network,
    String localTxid,
    List<Outpoint> inputs,
    SignedBitcoinTransaction transaction,
  ) => _trackRequest(
    () => _withSpendLock(spend.key, () async {
      final key = spend.key;
      try {
        if (_closed()) return const Err(SyncClosedFailure());
        if (spend.key != spend.revision.key) {
          return const Err(SyncNotFoundFailure());
        }
        final admitted = await _admitHealth(
          key,
          expectedLifecycle: internalWalletRevisionLifecycle(spend.revision),
        );
        if (admitted case Err(:final failure)) return Err(failure);
        final admittedValue =
            (admitted
                    as Ok<
                      ({
                        RevisionRecord record,
                        PublicWalletDescriptor descriptor,
                      }),
                      SyncFailure
                    >)
                .value;
        if (!admittedValue.record.state.stamp.sameLifecycle(spend.revision)) {
          return const Err(SyncNotFoundFailure());
        }
        final descriptor = admittedValue.descriptor;
        if (descriptor is! BitcoinWalletDescriptor) {
          return const Err(SyncInvalidCatalogFailure());
        }
        // Reconcile the admitted wallet under its lease, before entering the
        // queue. The effective inputs may include spent or non-wallet outputs;
        // admission checks protections, not ownership.
        final record = await _syncLocksBeforeGuard(
          key,
          internalWalletRevisionLifecycle(spend.revision),
          descriptor,
        );
        final guarded = await _freezes.guard((frozen) async {
          final _Policy policy;
          try {
            policy = await _policyWith(key, spend.owner, frozen);
          } on WriterRefusal catch (error) {
            return Err<SpendReceipt, SyncFailure>(error.failure);
          }
          if (policy.check(inputs, exempt: policy.owned) case final hit?) {
            return Err<SpendReceipt, SyncFailure>(hit);
          }
          final broadcastStartedAt =
              clock.now().millisecondsSinceEpoch ~/
              Duration.millisecondsPerSecond;
          _revisions.beginBroadcast(key, localTxid, broadcastStartedAt);

          void finishBroadcastUncertain() {
            try {
              _session.finish(key, needsSync: true);
            } on Exception {
              try {
                _revisions.markNeedsSync(key);
                if (_revisions.record(key)?.state case final state?) {
                  _session.reader.publish(state);
                }
              } on Exception {
                _unpersistedBroadcasts.add(key);
              }
            }
          }

          final Result<String, SyncFailure> sent;
          try {
            sent = await _send(transaction, network);
          } on Exception catch (error) {
            finishBroadcastUncertain();
            return Err<SpendReceipt, SyncFailure>(
              WriterSession.mapFailure(error),
            );
          }
          if (sent case Err(:final failure)) {
            if (failure is SyncOutcomeUnknownFailure) {
              finishBroadcastUncertain();
            } else {
              _session.cancelBroadcast(key, record, localTxid);
            }
            return Err<SpendReceipt, SyncFailure>(failure);
          }
          final txid = (sent as Ok<String, SyncFailure>).value;
          final nowEpochSeconds =
              clock.now().millisecondsSinceEpoch ~/
              Duration.millisecondsPerSecond;
          var durable = false;
          try {
            if (!RegExp(r'^[0-9a-fA-F]{64}$').hasMatch(txid)) {
              throw const FormatException('Invalid txid');
            }
            final native = await _natives.bitcoin(descriptor);
            try {
              var broadcastLastSeen = nowEpochSeconds;
              if (spend.replacing case final replacingTxid?) {
                final originalLastSeen = native.unconfirmedLastSeen(
                  replacingTxid,
                );
                if (originalLastSeen != null) {
                  broadcastLastSeen = math.max(
                    nowEpochSeconds,
                    originalLastSeen + 1,
                  );
                }
              }
              native.applyUnconfirmedTx(
                transaction.bytes,
                lastSeenEpochSeconds: broadcastLastSeen,
              );
              native.persist();
            } finally {
              native.close();
            }
            _revisions.recordLocalBroadcast(
              key,
              txid,
              nowEpochSeconds,
              persisted: true,
            );
            if (txid.toLowerCase() != localTxid.toLowerCase()) {
              _revisions.removeLocalBroadcast(key, localTxid);
            }
            if (spend.replacing case final replacingTxid?) {
              _revisions.removeLocalBroadcast(key, replacingTxid);
            }
            _session.finish(key);
            durable = true;
            log.fine('Bitcoin accepted spend recorded');
          } on Exception {
            if (RegExp(r'^[0-9a-fA-F]{64}$').hasMatch(txid)) {
              try {
                _revisions.recordLocalBroadcast(
                  key,
                  txid,
                  nowEpochSeconds,
                  persisted: false,
                );
                if (txid.toLowerCase() != localTxid.toLowerCase()) {
                  _revisions.removeLocalBroadcast(key, localTxid);
                }
              } on Exception {
                // Keep pre-recorded unpersisted local broadcast if update fails.
              }
            }
            finishBroadcastUncertain();
            log.warning(
              'Bitcoin accepted spend recording pending category=storage',
            );
          }
          try {
            onBroadcastAccepted?.call(key);
          } catch (_) {
            // Notification failure must never turn an accepted broadcast into
            // an error or clear its durability receipt.
          }
          return Ok<SpendReceipt, SyncFailure>(
            SpendReceipt(txid, durable: durable),
          );
        });
        return switch (guarded) {
          Ok(:final value) => value,
          Err(:final failure) => Err(failure),
        };
      } on Exception catch (error) {
        return Err(WriterSession.mapFailure(error));
      }
    }),
  );

  @override
  Future<Result<SpendReceipt, SyncFailure>> broadcast(SignedSpend spend) async {
    if (_closed()) return const Err(SyncClosedFailure());
    final key = spend.key;
    switch ((key.network, spend.transaction)) {
      case (final BitcoinNetwork network, SignedPsbt(:final psbt)):
        final DecodedBitcoinTransaction decoded;
        try {
          decoded = decodeBitcoinPsbt(psbt);
        } on FormatException {
          return const Err(SyncInvalidTransactionFailure());
        }
        return _broadcastBitcoin(
          spend,
          network,
          decoded.txid,
          decoded.inputs,
          SignedBitcoinTransaction(decoded.bytes),
        );
      case (
        final BitcoinNetwork network,
        final SignedBitcoinTransaction transaction,
      ):
        final DecodedBitcoinTransaction decoded;
        try {
          decoded = decodeBitcoinTransaction(transaction.bytes);
        } on FormatException {
          return const Err(SyncInvalidTransactionFailure());
        }
        return _broadcastBitcoin(
          spend,
          network,
          decoded.txid,
          decoded.inputs,
          transaction,
        );
      case (final LiquidNetwork network, final SignedPset transaction):
        return _broadcastLiquid(spend, network, transaction);
      case _:
        return const Err(SyncInvalidTransactionFailure());
    }
  }

  /// Liquid has no local persistence: the freezes are checked in their queue,
  /// and nothing is recorded.
  Future<Result<SpendReceipt, SyncFailure>> _broadcastLiquid(
    SignedSpend spend,
    LiquidNetwork network,
    SignedPset transaction,
  ) async {
    final key = spend.key;
    if (spend.key != spend.revision.key) {
      return const Err(SyncNotFoundFailure());
    }
    final List<Outpoint> inputs;
    try {
      inputs = _natives.psetInputs(transaction.pset);
    } on SpendRefusal catch (refusal) {
      return Err(refusal.failure);
    }
    return _trackRequest(
      () => _withSpendLock(key, () async {
        try {
          if (_closed()) return const Err(SyncClosedFailure());
          final record = _revisions.record(key);
          if (record == null ||
              record.state.lifecycle == WalletLifecycle.deleted ||
              !record.state.stamp.sameLifecycle(spend.revision)) {
            return const Err(SyncNotFoundFailure());
          }
          final guarded = await _freezes.guard((frozen) async {
            final hit = _Policy(frozen, const {}, const {}).check(inputs);
            if (hit != null) return Err<SpendReceipt, SyncFailure>(hit);
            return switch (await _send(transaction, network)) {
              Ok(:final value) => () {
                onBroadcastAccepted?.call(key);
                return Ok<SpendReceipt, SyncFailure>(
                  SpendReceipt(value, durable: false),
                );
              }(),
              Err(:final failure) => Err<SpendReceipt, SyncFailure>(failure),
            };
          });
          return switch (guarded) {
            Ok(:final value) => value,
            Err(:final failure) => Err(failure),
          };
        } on Exception catch (error) {
          return Err(WriterSession.mapFailure(error));
        }
      }),
    );
  }

  /// Waits for spend/admission requests in flight before stores close.
  Future<void> close() async {
    await Future.wait(_requests.toList());
  }
}
