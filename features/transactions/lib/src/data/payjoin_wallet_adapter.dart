import 'package:ark/funding.dart';
import 'package:bull_payjoin/bull_payjoin.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/secrets.dart';
import 'package:secrets/storage.dart'
    show SecretsInventory, WalletCatalogueSignal, WalletCatalogueStamp;
import 'package:sync/sync.dart' show BitcoinSpendStatus, WalletKey;
import 'package:sync/sync.dart' as sync;
import 'package:sync/write.dart'
    show
        WalletNativeRuntime,
        annotatePayjoinProposal,
        committedOwnership,
        committedSpendableCapture;

final class _PayjoinCapture {
  final sync.WalletRevision revision;
  final WalletCatalogueStamp? catalogue;

  const _PayjoinCapture(this.revision, this.catalogue);

  @override
  bool operator ==(Object other) =>
      other is _PayjoinCapture &&
      revision == other.revision &&
      identical(catalogue?.grant, other.catalogue?.grant) &&
      catalogue?.generation == other.catalogue?.generation;

  @override
  int get hashCode =>
      Object.hash(revision, catalogue?.grant, catalogue?.generation);
}

PayjoinInputAdmission payjoinInputAdmission(WalletNativeRuntime runtime) =>
    ({
      required walletId,
      required network,
      required inputs,
      required sessionId,
      required witness,
      required persist,
    }) async {
      final key = WalletKey(id: walletId, network: network);
      if (witness is! _PayjoinCapture || witness.revision.key != key) {
        return const Err(PayjoinSpendBlockedFailure(busy: false));
      }
      return switch (await runtime.reservePayjoinInputs(
        key,
        inputs: inputs,
        sessionId: sessionId,
        persist: persist,
        expectedGeneration: witness.revision.generation,
        expectedRevision: witness.revision,
        expectedCatalogue: witness.catalogue,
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
  final Future<BitcoinSpendStatus> Function(WalletKey key) _spendStatus;
  final WalletInventory _inventory;

  /// [_spendStatus] asks the guard through `wallet.tx.check`.
  const PayjoinWalletAdapter(
    this._secrets,
    this._wallet,
    this._spendStatus,
    this._inventory,
    this._arkFundingGuard,
  );

  WalletCatalogueSignal? get _catalogue => switch (_inventory) {
    final SecretsInventory inventory => inventory.walletCatalogue,
    _ => null,
  };

  WalletCatalogueStamp? _captureCatalogue() {
    final stamp = _catalogue?.capture();
    _requireCatalogue(stamp);
    return stamp;
  }

  bool _isCatalogueCurrent(WalletCatalogueStamp? stamp) {
    final catalogue = _catalogue;
    return catalogue == null || (stamp != null && catalogue.isCurrent(stamp));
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

  /// Contention is transient and each check already waits for the wallet:
  /// a few attempts outlast a routine sync instead of pausing the proposal.
  Future<void> _requireSpend(
    WalletKey key, {
    WalletCatalogueStamp? catalogue,
  }) async {
    for (var attempt = 1; ; attempt++) {
      final status = catalogue == null
          ? await _spendStatus(key)
          : await _underCatalogue(catalogue, () => _spendStatus(key));
      if (status == BitcoinSpendStatus.ready) return;
      if (status != BitcoinSpendStatus.busy || attempt == 5) {
        throw PayjoinSpendBlockedException(
          busy: status == BitcoinSpendStatus.busy,
        );
      }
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
        (witness is! _PayjoinCapture || witness.revision.key != key)) {
      throw const PayjoinSpendBlockedException(busy: false);
    }
    final capture = witness is _PayjoinCapture ? witness : null;
    if (capture != null) _requireCatalogue(capture.catalogue);
    await _requireSpend(key, catalogue: capture?.catalogue);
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
    final handle = capture == null
        ? await _openWallet(key)
        : await _underCatalogue(capture.catalogue, () => _openWallet(key));
    final annotation = capture == null
        ? await handle.tx.annotate(psbt)
        : await _underCatalogue(
            capture.catalogue,
            () => annotatePayjoinProposal(
              handle,
              psbt,
              expectedRevision: capture.revision,
            ),
          );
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
    return _unwrap(
      capture == null
          ? await sign()
          : await _underCatalogue(
              capture.catalogue,
              () => sign(
                remainsAuthorized: () => _isCatalogueCurrent(capture.catalogue),
              ),
            ),
    );
  }

  @override
  Future<PayjoinWalletOwnership> captureOwnership({
    required String walletId,
    required BitcoinNetwork network,
  }) async {
    // No key is loaded: sync answers from the exact index at the latest committed revision, never from an older frame.
    // Outputs already spent are included, so one we owned and spent still answers as ours.
    final catalogue = _captureCatalogue();
    final handle = await _underCatalogue(catalogue, () async {
      await _loadMetadata(walletId, network);
      return _openWallet(WalletKey(id: walletId, network: network));
    });
    final ownership = await _captureCommittedOwnership(handle, catalogue);
    return PayjoinWalletOwnership(
      witness: _PayjoinCapture(ownership.revision, catalogue),
      ownsScript: ownership.ownsScript,
      ownsOutpoint: ownership.ownsOutpoint,
    );
  }

  // The engine captures ownership once; only this local read retries Busy.
  Future<sync.OwnershipIndex> _captureCommittedOwnership(
    sync.Wallet handle,
    WalletCatalogueStamp? catalogue,
  ) async {
    for (var attempt = 1; ; attempt++) {
      _requireCatalogue(catalogue);
      final result = await committedOwnership(handle);
      _requireCatalogue(catalogue);
      if (result case Err(failure: sync.SyncBusyFailure()) when attempt < 5) {
        await Future<void>.delayed(Duration(milliseconds: 250 * attempt));
        continue;
      }
      return _syncValue(result);
    }
  }

  @override
  Future<PayjoinWalletCandidates> spendableUtxos({
    required String walletId,
    required BitcoinNetwork network,
  }) async {
    final key = WalletKey(id: walletId, network: network);
    final catalogue = _captureCatalogue();
    final handle = await _underCatalogue(catalogue, () async {
      await _requireSpend(key, catalogue: catalogue);
      await _loadMetadata(walletId, network);
      return _openWallet(key);
    });
    // The engine owns the retry budget for this read.
    _requireCatalogue(catalogue);
    final result = await committedSpendableCapture(handle);
    _requireCatalogue(catalogue);
    final (:coins, :revision) = _syncValue(result);
    return (
      witness: _PayjoinCapture(revision, catalogue),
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
