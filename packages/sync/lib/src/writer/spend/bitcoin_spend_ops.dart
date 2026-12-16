import 'dart:math' as math;

import 'package:bull_logger/bull_logger.dart';
import 'package:clock/clock.dart';
import 'package:primitives/primitives.dart';

import '../../domain/public_wallet_descriptor.dart';
import '../../domain/spend.dart';
import '../../domain/sync_failure.dart';
import '../../domain/wallet_key.dart';
import '../../domain/wallet_revision.dart';
import '../../revision/revision_store_datasource.dart';
import '../writer_session.dart';
import 'native_spend.dart';
import 'spend_admission.dart';

/// Bitcoin build, bump, annotation, signature check, and broadcast commands.
final class BitcoinSpendOps {
  final SpendAdmission _admission;
  final Future<Result<String, SyncFailure>> Function(
    SignedTransaction transaction,
    Network network,
  )
  _send;
  final void Function(WalletKey key) _onBroadcastAccepted;

  BitcoinSpendOps(this._admission, this._send, this._onBroadcastAccepted);

  /// The durable native stage shared by ordinary builds and funding. It
  /// assumes the caller already owns the wallet writer lease and policy.
  Future<UnsignedSpend> build(
    WalletKey key,
    RevisionRecord record,
    BitcoinWalletDescriptor descriptor,
    BitcoinSpendRequest request,
    SpendPolicy policy, {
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
    final built = await _admission.command(
      key,
      record,
      () => _admission.natives.bitcoin(descriptor),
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
          : (NativeBitcoinSpend native) =>
                _admission.syncLocks(key, native, policy),
    );
    return UnsignedSpend(
      revision: _admission.committed(key),
      encoded: built.encoded,
      inputs: built.inputs,
      owner: request.owner,
      isToSelf: built.isToSelf,
    );
  }

  Future<Result<UnsignedSpend, SyncFailure>> bump(
    WalletKey key,
    WalletRevision revision,
    BumpFeeRequest request,
  ) => _admission.run(key, revision, (record, descriptor) async {
    if (descriptor is! BitcoinWalletDescriptor) {
      throw const WriterRefusal(SyncUnsupportedNetworkFailure());
    }
    _admission.admitBitcoinUnderLock(key, record, descriptor);
    final policy = await _admission.policy(key, request.owner);
    var original = const <Outpoint>{};
    final built = await _admission.command(
      key,
      record,
      () => _admission.natives.bitcoin(descriptor),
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
      prepare: (native) => _admission.syncLocks(key, native, policy),
    );
    // A protocol can reserve an input without taking this lease: read the
    // reservations again right before the hand-out.
    final refreshed = await _admission.policyWith(
      key,
      request.owner,
      policy.frozen,
    );
    if (refreshed.check(
          built.inputs,
          exempt: refreshed.owned.intersection(original),
        )
        case final hit?) {
      throw WriterRefusal(hit);
    }
    return UnsignedSpend(
      revision: _admission.committed(key),
      encoded: built.encoded,
      inputs: built.inputs,
      owner: request.owner,
      replacing: request.txid,
    );
  }, checkSpendHealth: true);

  Future<Result<SignatureCheck, SyncFailure>> originalSignatures(
    WalletKey key,
    WalletRevision revision,
    String txid,
  ) => _admission.run(key, revision, (record, descriptor) async {
    if (descriptor is! BitcoinWalletDescriptor) {
      throw const WriterRefusal(SyncUnsupportedNetworkFailure());
    }
    return _admission.command(
      key,
      record,
      () => _admission.natives.bitcoin(descriptor),
      (native) => native.originalSignatures(txid),
      persist: (native) => native.persist(),
      close: (native) => native.close(),
    );
  });

  Future<Result<String, SyncFailure>> annotate(
    WalletKey key,
    WalletRevision revision,
    String psbt,
  ) => _admission.run(key, revision, (record, descriptor) async {
    if (descriptor is! BitcoinWalletDescriptor) {
      throw const WriterRefusal(SyncUnsupportedNetworkFailure());
    }
    return _admission.command(
      key,
      record,
      () => _admission.natives.bitcoin(descriptor),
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

  Future<Result<SpendReceipt, SyncFailure>> broadcast(
    SignedSpend spend,
    BitcoinNetwork network,
    String localTxid,
    List<Outpoint> inputs,
    SignedBitcoinTransaction transaction,
  ) => _admission.trackRequest(
    () => _admission.withSpendLock(spend.key, () async {
      final key = spend.key;
      try {
        if (_admission.closed()) return const Err(SyncClosedFailure());
        if (spend.key != spend.revision.key) {
          return const Err(SyncNotFoundFailure());
        }
        final admitted = await _admission.admitHealth(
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
        final record = await _admission.syncLocksBeforeGuard(
          key,
          internalWalletRevisionLifecycle(spend.revision),
          descriptor,
        );
        final guarded = await _admission.freezes.guard((frozen) async {
          final SpendPolicy policy;
          try {
            policy = await _admission.policyWith(key, spend.owner, frozen);
          } on WriterRefusal catch (error) {
            return Err<SpendReceipt, SyncFailure>(error.failure);
          }
          if (policy.check(inputs, exempt: policy.owned) case final hit?) {
            return Err<SpendReceipt, SyncFailure>(hit);
          }
          final broadcastStartedAt =
              clock.now().millisecondsSinceEpoch ~/
              Duration.millisecondsPerSecond;
          _admission.revisions.beginBroadcast(
            key,
            localTxid,
            broadcastStartedAt,
          );

          void finishBroadcastUncertain() {
            try {
              _admission.session.finish(key, needsSync: true);
            } on Exception {
              try {
                _admission.revisions.markNeedsSync(key);
                if (_admission.revisions.record(key)?.state case final state?) {
                  _admission.session.reader.publish(state);
                }
              } on Exception {
                _admission.markUnpersistedBroadcast(key);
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
              _admission.session.cancelBroadcast(key, record, localTxid);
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
            final native = await _admission.natives.bitcoin(descriptor);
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
            _admission.revisions.recordLocalBroadcast(
              key,
              txid,
              nowEpochSeconds,
              persisted: true,
            );
            if (txid.toLowerCase() != localTxid.toLowerCase()) {
              _admission.revisions.removeLocalBroadcast(key, localTxid);
            }
            if (spend.replacing case final replacingTxid?) {
              _admission.revisions.removeLocalBroadcast(key, replacingTxid);
            }
            _admission.session.finish(key);
            durable = true;
            log.fine('Bitcoin accepted spend recorded');
          } on Exception {
            if (RegExp(r'^[0-9a-fA-F]{64}$').hasMatch(txid)) {
              try {
                _admission.revisions.recordLocalBroadcast(
                  key,
                  txid,
                  nowEpochSeconds,
                  persisted: false,
                );
                if (txid.toLowerCase() != localTxid.toLowerCase()) {
                  _admission.revisions.removeLocalBroadcast(key, localTxid);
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
            _onBroadcastAccepted(key);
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
}
