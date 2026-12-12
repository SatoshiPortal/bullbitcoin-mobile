import 'dart:typed_data';

import 'package:primitives/primitives.dart';

import '../../codec/bitcoin_codec.dart';
import '../../codec/bitcoin_psbt_facts.dart';
import '../../domain/public_wallet_descriptor.dart';
import '../../domain/sync_failure.dart';
import '../../domain/wallet_key.dart';
import '../../domain/wallet_revision.dart';
import '../../domain/wallet_values.dart';
import '../../revision/revision_store_datasource.dart';
import '../writer_session.dart';
import 'native_spend.dart';
import 'spend_admission.dart';
import 'spend_writer.dart' show RevisionAdmission;

final class _RevisionAdmission implements RevisionAdmission {
  @override
  final WalletRevision revision;
  final PublicWalletDescriptor _descriptor;
  final NativeSpendSessions _natives;
  final bool Function() _isActive;

  _RevisionAdmission(
    this.revision,
    this._descriptor,
    this._natives,
    this._isActive,
  );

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

/// Read-only spend admission, selection, output, PSBT, and ownership checks
/// executed under a short writer lock.
final class SpendInspectionOps {
  final SpendAdmission _admission;

  SpendInspectionOps(this._admission);

  Future<Result<void, SyncFailure>> withRevisionAdmission(
    WalletKey key,
    Future<void> Function(RevisionAdmission) use,
  ) => _admission.trackRequest(
    () => _admission.withSpendLock(key, () async {
      if (_admission.closed()) return const Err(SyncClosedFailure());
      final Result<
        ({RevisionRecord record, PublicWalletDescriptor descriptor}),
        SyncFailure
      >
      admitted;
      try {
        admitted = await _admission.admitHealth(key, requireBitcoin: false);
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
        value.record.state.stamp,
        value.descriptor,
        _admission.natives,
        () => active && !_admission.closed(),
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
  /// short writer lock.
  Future<Result<void, SyncFailure>> checkBitcoinSelection(
    WalletKey key,
    Set<Outpoint> selected,
  ) {
    final selection = Set<Outpoint>.unmodifiable(selected);
    return _admission.trackRequest(
      () => _admission.withSpendLock(key, () async {
        if (_admission.closed()) return const Err(SyncClosedFailure());
        try {
          final admitted = await _admission.admitHealth(key);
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
          final frozen = WriterSession.value(
            await _admission.freezes.forbiddenInputs(),
          );
          if (selection.isEmpty) {
            await _admission.policyWith(key, null, frozen);
            return const Ok(null);
          }
          final labelBlocked = selection.where(frozen.contains).toSet();
          if (labelBlocked.isNotEmpty) {
            return Err(SyncProtectedInputsFailure(frozen: labelBlocked));
          }
          final policy = await _admission.policyWith(key, null, frozen);
          final native = await _admission.natives.bitcoin(descriptor);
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

  /// Verifies under short writer lock that [outputs] pay [amountSat] to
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
    return _admission.trackRequest(
      () => _admission.withSpendLock(key, () async {
        if (_admission.closed()) return const Err(SyncClosedFailure());
        try {
          final admitted = await _admission.admitHealth(key);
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
          final native = await _admission.natives.bitcoin(descriptor);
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

  /// Under short writer lock, verifies [expectedLifecycle] if given, checks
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
  }) => _admission.trackRequest(
    () => _admission.withSpendLock(key, () async {
      if (_admission.closed()) return const Err(SyncClosedFailure());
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
          return const Err(SyncUnsupportedNetworkFailure());
        }
        final native = await _admission.natives.bitcoin(descriptor);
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
  /// writer lock and health admission, without snapshot projections.
  Future<
    Result<({WalletRevision revision, OwnershipIndex ownership}), SyncFailure>
  >
  capturePayjoinOwnership(WalletKey key) => _admission.trackRequest(
    () => _admission.withSpendLock(key, () async {
      if (_admission.closed()) return const Err(SyncClosedFailure());
      try {
        final admitted = await _admission.admitHealth(key);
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
        final native = await _admission.natives.bitcoin(descriptor);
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

  static bool _bytesEqual(Uint8List a, Uint8List b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  static String _hex(Uint8List bytes) =>
      bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
}
