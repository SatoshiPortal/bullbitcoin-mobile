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

/// Liquid build, consolidation, PSET inspection, and broadcast commands.
final class LiquidSpendOps {
  final SpendAdmission _admission;
  final Future<Result<String, SyncFailure>> Function(
    SignedTransaction transaction,
    Network network,
  )
  _send;
  final void Function(WalletKey key) _onBroadcastAccepted;

  LiquidSpendOps(this._admission, this._send, this._onBroadcastAccepted);

  List<Outpoint> _liquidInputs(String pset) =>
      _admission.natives.psetInputs(pset);

  void _checkLiquid(String pset, SpendPolicy policy, Set<Outpoint> exclude) {
    final inputs = _liquidInputs(pset);
    if (policy.check(inputs) case final hit?) throw SpendRefusal(hit);
    if (inputs.any(exclude.contains)) {
      throw const SpendRefusal(SyncSpendRefusedFailure());
    }
  }

  Future<UnsignedSpend> build(
    WalletKey key,
    RevisionRecord record,
    LiquidWalletDescriptor liquid,
    LiquidSpendRequest request,
  ) async {
    switch (await _admission.natives.liquidAddressNetwork(request.address)) {
      case Ok(:final value) when value == key.network:
        break;
      case _:
        throw const WriterRefusal(SyncInvalidAddressFailure());
    }
    final policy = await _admission.policy(key, null);
    final excluded = {...policy.excluded, ...request.exclude};
    final pset = await _admission.command(
      key,
      record,
      () => _admission.natives.liquid(liquid),
      (native) async {
        final coins = {for (final coin in await native.coins()) coin.outpoint};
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
      revision: _admission.committed(key),
      encoded: pset,
      inputs: _liquidInputs(pset),
    );
  }

  Future<Result<List<UnsignedSpend>, SyncFailure>> consolidate(
    WalletKey key,
    WalletRevision revision,
    ConsolidationRequest request,
  ) => _admission.run(key, revision, (record, descriptor) async {
    if (descriptor is! LiquidWalletDescriptor) {
      throw const WriterRefusal(SyncUnsupportedNetworkFailure());
    }
    final policy = await _admission.policy(key, null);
    final psets = await _admission.command(
      key,
      record,
      () => _admission.natives.liquid(descriptor),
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
    final committedRevision = _admission.committed(key);
    return [
      for (final pset in psets)
        UnsignedSpend(
          revision: committedRevision,
          encoded: pset,
          inputs: _liquidInputs(pset),
        ),
    ];
  });

  Future<Result<BigInt, SyncFailure>> amountToAddress(
    WalletKey key,
    WalletRevision revision,
    String pset,
    String address,
  ) => _admission.run(key, revision, (record, descriptor) async {
    if (descriptor is! LiquidWalletDescriptor) {
      throw const WriterRefusal(SyncUnsupportedNetworkFailure());
    }
    return _admission.command(
      key,
      record,
      () => _admission.natives.liquid(descriptor),
      (native) => native.amountToAddress(pset, address),
      persist: (_) => false,
      close: (native) => native.close(),
    );
  });

  Future<Result<LiquidPsetEffect, SyncFailure>> effect(
    WalletKey key,
    WalletRevision revision,
    String pset,
  ) => _admission.run(key, revision, (record, descriptor) async {
    if (descriptor is! LiquidWalletDescriptor) {
      throw const WriterRefusal(SyncUnsupportedNetworkFailure());
    }
    return _admission.command(
      key,
      record,
      () => _admission.natives.liquid(descriptor),
      (native) => native.effect(pset),
      persist: (_) => false,
      close: (native) => native.close(),
    );
  });

  /// Liquid has no local persistence: the freezes are checked in their queue,
  /// and nothing is recorded.
  Future<Result<SpendReceipt, SyncFailure>> broadcast(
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
      inputs = _admission.natives.psetInputs(transaction.pset);
    } on SpendRefusal catch (refusal) {
      return Err(refusal.failure);
    }
    return _admission.trackRequest(
      () => _admission.withSpendLock(key, () async {
        try {
          if (_admission.closed()) return const Err(SyncClosedFailure());
          final record = _admission.revisions.record(key);
          if (record == null ||
              record.state.lifecycle == WalletLifecycle.deleted ||
              !record.state.stamp.sameLifecycle(spend.revision)) {
            return const Err(SyncNotFoundFailure());
          }
          final guarded = await _admission.freezes.guard((frozen) async {
            final hit = SpendPolicy(frozen, const {}, const {}).check(inputs);
            if (hit != null) return Err<SpendReceipt, SyncFailure>(hit);
            return switch (await _send(transaction, network)) {
              Ok(:final value) => () {
                _onBroadcastAccepted(key);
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
}
