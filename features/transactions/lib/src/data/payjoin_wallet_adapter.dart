import 'package:ark/funding.dart';
import 'package:bull_payjoin/bull_payjoin.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/secrets.dart';
import 'package:secrets/storage.dart'
    show SecretsInventory, WalletCatalogueSignal, WalletCatalogueStamp;
import 'package:sync/sync.dart' show WalletKey;
import 'package:sync/sync.dart' as sync;
import 'package:sync/write.dart' show WalletNativeRuntime;

final class _PayjoinWitness {
  final sync.WalletRevision revision;
  final WalletCatalogueStamp? catalogue;

  const _PayjoinWitness(this.revision, this.catalogue);

  @override
  bool operator ==(Object other) =>
      other is _PayjoinWitness &&
      revision.sameLifecycle(other.revision) &&
      identical(catalogue?.grant, other.catalogue?.grant) &&
      catalogue?.generation == other.catalogue?.generation;

  @override
  int get hashCode =>
      Object.hash(revision.lifecycle, catalogue?.grant, catalogue?.generation);
}

PayjoinInputAdmission payjoinInputAdmission(
  WalletNativeRuntime runtime, {
  WalletCatalogueSignal? catalogue,
}) =>
    ({
      required walletId,
      required network,
      required inputs,
      required sessionId,
      required witness,
      required persist,
    }) async {
      final key = WalletKey(id: walletId, network: network);
      if (witness is! _PayjoinWitness || witness.revision.key != key) {
        return const Err(PayjoinSpendBlockedFailure(busy: false));
      }
      final stamp = witness.catalogue;
      bool catalogueIsCurrent() {
        if (catalogue == null) return true;
        return stamp != null && catalogue.isCurrent(stamp);
      }

      if (!catalogueIsCurrent()) {
        return const Err(PayjoinSpendBlockedFailure(busy: false));
      }
      return switch (await runtime.reservePayjoinInputs(
        key,
        inputs: inputs,
        sessionId: sessionId,
        persist: persist,
        expectedLifecycle: witness.revision,
        catalogueIsCurrent: catalogue == null ? null : catalogueIsCurrent,
      )) {
        Ok() => const Ok(null),
        Err(:final failure) => Err(
          PayjoinSpendBlockedFailure(busy: failure is sync.SyncBusyFailure),
        ),
      };
    };

final class PayjoinWalletAdapter implements PayjoinWalletPort {
  final Secrets _secrets;
  final ArkFundingSigningGuard _arkFundingGuard;
  final Future<Result<sync.Wallet, sync.SyncFailure>> Function(WalletKey)
  _wallet;
  final WalletInventory _inventory;
  final Future<
    Result<
      ({sync.WalletRevision revision, sync.OwnershipIndex ownership}),
      sync.SyncFailure
    >
  >
  Function(WalletKey)?
  _captureOwnership;
  final Future<Result<String, sync.SyncFailure>> Function(
    WalletKey,
    String, {
    required sync.WalletRevision expectedLifecycle,
    bool Function()? catalogueIsCurrent,
  })?
  _annotatePayjoin;
  final WalletCatalogueStamp? Function()? _readCatalogue;

  const PayjoinWalletAdapter(
    this._secrets,
    this._wallet,
    this._inventory,
    this._arkFundingGuard, {
    this._captureOwnership,
    this._annotatePayjoin,
    this._readCatalogue,
  });

  WalletCatalogueSignal? get _catalogue => switch (_inventory) {
    final SecretsInventory inventory => inventory.walletCatalogue,
    _ => null,
  };

  WalletCatalogueStamp? _captureCatalogue() {
    if (_readCatalogue case final readCatalogue?) {
      final stamp = readCatalogue();
      if (stamp == null) throw const PayjoinSpendBlockedException(busy: false);
      return stamp;
    }
    final catalogue = _catalogue;
    if (catalogue == null) return null;
    final stamp = catalogue.capture();
    if (stamp == null) throw const PayjoinSpendBlockedException(busy: false);
    return stamp;
  }

  bool _isCatalogueCurrent(WalletCatalogueStamp? stamp) {
    if (_readCatalogue case final readCatalogue?) {
      if (stamp == null) return false;
      final current = readCatalogue();
      return current != null &&
          identical(current.grant, stamp.grant) &&
          current.generation == stamp.generation;
    }
    final catalogue = _catalogue;
    if (catalogue == null) return stamp == null;
    return stamp != null && catalogue.isCurrent(stamp);
  }

  void _requireCatalogue(WalletCatalogueStamp? stamp) {
    if (!_isCatalogueCurrent(stamp)) {
      throw const PayjoinSpendBlockedException(busy: false);
    }
  }

  Future<T> _underCatalogue<T>(
    WalletCatalogueStamp? stamp,
    Future<T> Function() read,
  ) async {
    _requireCatalogue(stamp);
    try {
      return await read();
    } finally {
      _requireCatalogue(stamp);
    }
  }

  @override
  Future<String> signPsbt({
    required String walletId,
    required BitcoinNetwork network,
    required String psbt,
    Object? witness,
  }) async {
    final key = WalletKey(id: walletId, network: network);
    if (witness != null &&
        (witness is! _PayjoinWitness || witness.revision.key != key)) {
      throw const PayjoinSpendBlockedException(busy: false);
    }
    final capture = witness is _PayjoinWitness ? witness : null;
    if (capture != null) _requireCatalogue(capture.catalogue);
    final metadata = capture == null
        ? await _loadMetadata(walletId, network)
        : await _underCatalogue(
            capture.catalogue,
            () => _loadMetadata(walletId, network),
          );
    final fingerprint = metadata.secretFingerprint;
    if (metadata.signer != WalletSigner.local || fingerprint == null) {
      throw Exception('Payjoin requires a local mnemonic wallet');
    }
    if (await _arkFundingGuard.admit(
          walletId: walletId,
          network: network,
          unsignedPsbt: psbt,
        )
        case Err()) {
      throw const PayjoinSpendBlockedException(busy: false);
    }
    final secret = _unwrap(
      capture == null
          ? await _secrets.fetch(fingerprint)
          : await _underCatalogue(
              capture.catalogue,
              () => _secrets.fetch(fingerprint),
            ),
    );
    if (!secret.info.isMnemonic) {
      throw StateError('Payjoin requires a local mnemonic wallet');
    }
    // The receiver's own input in a payjoin proposal carries no derivation
    // path, and the package signs only what it can derive: sync adds the
    // paths first, from the public descriptors.
    final Result<String, sync.SyncFailure> annotation;
    if (capture == null) {
      final handle = await _openWallet(key);
      annotation = await handle.tx.annotate(psbt);
    } else if (_annotatePayjoin case final annotate?) {
      annotation = await _underCatalogue(
        capture.catalogue,
        () => annotate(
          key,
          psbt,
          expectedLifecycle: capture.revision,
          catalogueIsCurrent: () => _isCatalogueCurrent(capture.catalogue),
        ),
      );
    } else {
      annotation = await _underCatalogue(capture.catalogue, () async {
        final handle = await _openWallet(key);
        if (!handle.revision.sameLifecycle(capture.revision)) {
          return const Err(sync.SyncNotFoundFailure());
        }
        return handle.tx.annotate(psbt);
      });
    }
    final annotated = switch (annotation) {
      Ok(:final value) => value,
      Err(failure: sync.SyncBusyFailure()) when capture != null =>
        throw const PayjoinSpendBlockedException(busy: true),
      Err(failure: sync.SyncNotFoundFailure() || sync.SyncClosedFailure())
          when capture != null =>
        throw const PayjoinSpendBlockedException(busy: false),
      Err(:final failure) => throw StateError('sync: ${failure.logCode}'),
    };
    Future<Result<String, SecretFailure>> sign({
      bool Function()? remainsAuthorized,
    }) => secret.sign.psbt(
      annotated,
      network: network,
      scriptType: metadata.scriptType,
      remainsAuthorized: remainsAuthorized,
    );
    final signed = capture == null
        ? await sign()
        : await _underCatalogue(
            capture.catalogue,
            () => sign(
              remainsAuthorized: () => _isCatalogueCurrent(capture.catalogue),
            ),
          );
    return switch (signed) {
      Ok(:final value) => value,
      Err(failure: KeystoreLockedFailure()) when capture != null =>
        throw const PayjoinSpendBlockedException(busy: false),
      Err(:final failure) => throw StateError(
        'secrets: ${failure.runtimeType}',
      ),
    };
  }

  @override
  Future<PayjoinWalletOwnership> captureOwnership({
    required String walletId,
    required BitcoinNetwork network,
  }) async {
    final key = WalletKey(id: walletId, network: network);
    final catalogue = _captureCatalogue();
    if (_captureOwnership case final captureOwnership?) {
      await _underCatalogue(catalogue, () => _loadMetadata(walletId, network));
      final (:revision, :ownership) = _syncValue(
        await _underCatalogue(
          catalogue,
          () => _retryBusyRead(() => captureOwnership(key)),
        ),
      );
      return PayjoinWalletOwnership(
        witness: _PayjoinWitness(revision, catalogue),
        ownsScript: ownership.ownsScript,
        ownsOutpoint: ownership.ownsOutpoint,
      );
    }
    final handle = await _underCatalogue(catalogue, () async {
      await _loadMetadata(walletId, network);
      return _openWallet(key);
    });
    final revision = _syncValue(
      await _underCatalogue(catalogue, () => _retryBusyRead(handle.load)),
    );
    final snapshot = handle.snapshot;
    if (snapshot == null) {
      throw const PayjoinSpendBlockedException(busy: false);
    }
    return PayjoinWalletOwnership(
      witness: _PayjoinWitness(revision, catalogue),
      ownsScript: (script) => snapshot.ownsScript(script) ?? false,
      ownsOutpoint: (outpoint) => snapshot.ownsOutpoint(outpoint) ?? false,
    );
  }

  @override
  Future<PayjoinWalletCandidates> spendableUtxos({
    required String walletId,
    required BitcoinNetwork network,
  }) async {
    final key = WalletKey(id: walletId, network: network);
    final catalogue = _captureCatalogue();
    final handle = await _underCatalogue(catalogue, () async {
      await _loadMetadata(walletId, network);
      return _openWallet(key);
    });
    final revision = _syncValue(
      await _underCatalogue(catalogue, () => _retryBusyRead(handle.load)),
    );
    if (!revision.sameLifecycle(handle.revision)) {
      throw const PayjoinSpendBlockedException(busy: false);
    }
    final coins = handle.snapshot?.coins?.spendable;
    if (coins == null) {
      throw const PayjoinSpendBlockedException(busy: false);
    }
    return (
      witness: _PayjoinWitness(revision, catalogue),
      coins: [
        for (final utxo in coins.whereType<sync.BitcoinCoin>())
          PayjoinUtxo(
            outpoint: utxo.outpoint,
            value: Sats(utxo.amountSat),
            scriptPubkey: utxo.scriptPubkey,
            confirmed: utxo.confirmations > 0,
          ),
      ],
    );
  }

  static Future<Result<T, sync.SyncFailure>> _retryBusyRead<T>(
    Future<Result<T, sync.SyncFailure>> Function() query,
  ) async {
    for (var attempt = 1; ; attempt++) {
      final result = await query();
      if (result case Err(failure: sync.SyncBusyFailure()) when attempt < 5) {
        await Future<void>.delayed(Duration(milliseconds: 250 * attempt));
        continue;
      }
      return result;
    }
  }

  Future<sync.Wallet> _openWallet(WalletKey key) async =>
      _syncValue(await _wallet(key));

  static T _syncValue<T>(Result<T, sync.SyncFailure> result) =>
      switch (result) {
        Ok(:final value) => value,
        Err(failure: sync.SyncBusyFailure()) =>
          throw const PayjoinSpendBlockedException(busy: true),
        Err(failure: sync.SyncNotFoundFailure() || sync.SyncClosedFailure()) =>
          throw const PayjoinSpendBlockedException(busy: false),
        Err(:final failure) => throw sync.WalletSnapshotException(failure),
      };

  Future<WalletRegistration> _loadMetadata(
    String walletId,
    BitcoinNetwork network,
  ) async {
    final metadata = _unwrap(await _inventory.readWallet(walletId));
    if (metadata.network != network) {
      throw StateError('Wallet network does not match Payjoin network');
    }
    return metadata;
  }

  /// This adapter already reports every problem by throwing — the port has no failure type — so a package failure becomes a `StateError` naming its kind, never its message.
  static T _unwrap<T>(Result<T, SecretFailure> result) => switch (result) {
    Ok(:final value) => value,
    Err(:final failure) => throw StateError('secrets: ${failure.runtimeType}'),
  };
}
