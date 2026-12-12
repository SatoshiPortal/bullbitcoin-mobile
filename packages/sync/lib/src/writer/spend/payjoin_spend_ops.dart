import 'dart:convert';

import 'package:primitives/primitives.dart';

import '../../domain/native_network_policy.dart';
import '../../domain/ports/funding_reservation_port.dart';
import '../../domain/public_wallet_descriptor.dart';
import '../../domain/spend.dart';
import '../../domain/sync_failure.dart';
import '../../domain/wallet_key.dart';
import '../../domain/wallet_revision.dart';
import '../../revision/revision_store_datasource.dart';
import '../writer_session.dart';
import 'bitcoin_spend_ops.dart';
import 'native_spend.dart';
import 'spend_admission.dart';

/// Funding, input reservation, and PSBT annotation commands for protocol
/// flows such as Payjoin and Ark.
final class PayjoinSpendOps {
  final SpendAdmission _admission;
  final FundingReservationPort? _fundingReservations;
  final BitcoinSpendOps _bitcoin;

  PayjoinSpendOps(this._admission, this._fundingReservations, this._bitcoin);

  Future<Result<UnsignedSpend, SyncFailure>> prepareFunding(
    WalletKey key,
    WalletRevision revision,
    BitcoinSpendRequest request, {
    required String context,
  }) => _admission.trackRequest(() async {
    final result = await _prepareFunding(key, revision, request, context);
    if (result case Err(:final failure)) {
      _admission.session.reportSpendFailure(key, failure);
    } else {
      _admission.session.reportSpendSuccess(key);
    }
    return result;
  });

  Future<Result<UnsignedSpend, SyncFailure>> _prepareFunding(
    WalletKey key,
    WalletRevision revision,
    BitcoinSpendRequest request,
    String context,
  ) async {
    if (_admission.closed()) return const Err(SyncClosedFailure());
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
    return _admission.withSpendLock(key, () async {
      try {
        if (_admission.closed()) return const Err(SyncClosedFailure());
        final admitted = await _admission.admitHealth(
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
        final record = await _admission.syncLocksBeforeGuard(
          key,
          internalWalletRevisionLifecycle(revision),
          descriptor,
        );
        // Same lock order as broadcast. Never call _admission.policy(),
        // SpendWriter.build(), WriterSession.run() or another freeze read
        // inside this callback.
        return await _admission.freezes.guard((frozen) async {
          final policy = await _admission.policyWith(
            key,
            request.owner,
            frozen,
          );
          final spend = await _bitcoin.build(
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
          final reserved = await _admission.policyWith(
            key,
            request.owner,
            frozen,
          );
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
  }) => _admission.trackRequest(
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
    if (_admission.closed()) return const Err(SyncClosedFailure());
    if (catalogueIsCurrent?.call() == false) {
      return const Err(SyncClosedFailure());
    }
    if (expectedLifecycle != null && expectedLifecycle.key != key) {
      return const Err(SyncNotFoundFailure());
    }
    if (key.network is! BitcoinNetwork || inputs.isEmpty || sessionId.isEmpty) {
      return const Err(SyncSpendRefusedFailure());
    }
    return _admission.withSpendLock(key, () async {
      try {
        if (_admission.closed()) return const Err(SyncClosedFailure());
        if (catalogueIsCurrent?.call() == false) {
          return const Err(SyncClosedFailure());
        }
        final admitted = await _admission.admitHealth(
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
        await _admission.syncLocksBeforeGuard(
          key,
          internalWalletRevisionLifecycle(admittedValue.record.state.stamp),
          descriptor,
        );
        return await _admission.freezes.guard<void>((frozen) async {
          if (catalogueIsCurrent?.call() == false) {
            throw const WriterRefusal(SyncClosedFailure());
          }
          final policy = await _admission.policyWith(key, null, frozen);
          if (policy.check(inputs) case final failure?) {
            throw WriterRefusal(failure);
          }
          final native = await _admission.natives.bitcoin(descriptor);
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
          final published = await _admission.policyWith(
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

  /// Verifies [expectedLifecycle] and [catalogueIsCurrent] under writer lock,
  /// then annotates [psbt] with this wallet's derivations.
  Future<Result<String, SyncFailure>> annotatePayjoin(
    WalletKey key,
    String psbt, {
    required WalletRevision expectedLifecycle,
    bool Function()? catalogueIsCurrent,
  }) => _admission.trackRequest(
    () => _admission.withSpendLock(key, () async {
      if (_admission.closed()) return const Err(SyncClosedFailure());
      if (catalogueIsCurrent?.call() == false) {
        return const Err(SyncClosedFailure());
      }
      if (expectedLifecycle.key != key) {
        return const Err(SyncNotFoundFailure());
      }
      try {
        final admitted = await _admission.admitHealth(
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
          await _admission.command(
            key,
            admittedValue.record,
            () => _admission.natives.bitcoin(descriptor),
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
}
