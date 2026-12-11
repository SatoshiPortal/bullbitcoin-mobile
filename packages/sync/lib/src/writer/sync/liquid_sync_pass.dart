import 'dart:io';
import 'dart:typed_data';

import 'package:primitives/primitives.dart';
import 'package:rust_bindings/lwk.dart' as lwk;

import '../../domain/public_wallet_descriptor.dart';
import '../../domain/sync_completion.dart';
import '../../domain/sync_failure.dart';
import '../native_store_paths.dart';
import '../datasources/lwk_wallet_store_datasource.dart';
import '../datasources/native_store_errors.dart';
import 'payment_observation.dart';
import 'prepared_sync_pass.dart';
import 'sync_pass.dart';

/// Legacy LWK pass for adoption under a single lease, syncing through
/// [issuedReceiveIndex]. No Tor: LWK connects directly (see
/// [LwkWalletStoreDatasource.sync]).
Future<SyncPassOutcome> liquidSyncPass(
  SyncParams params,
  LiquidWalletDescriptor descriptor,
  int? issuedReceiveIndex, {
  required void Function() markMutation,
}) async {
  final watch = Stopwatch()..start();
  final path = nativeWalletStoragePath(params.root, descriptor.key);
  if (!Directory(path).existsSync()) {
    return SyncPassOutcome.failed(SyncNotFoundFailure());
  }
  if (LwkWalletStoreDatasource.network(descriptor.key.network) == null) {
    return SyncPassOutcome.failed(const SyncUnsupportedNetworkFailure());
  }
  LwkWalletStoreDatasource? store;
  SyncFailure failure = const SyncStorageFailure();
  try {
    // LWK init may mutate its cache. Never fallback once it has been called.
    markMutation();
    store = await LwkWalletStoreDatasource.open(path, descriptor);
    failure = const SyncConnectionFailure();
    await store.sync(params.connection, stopAtIndex: issuedReceiveIndex);
    final synced = store;
    final incoming = params.collectIncoming
        ? await collectPaymentObservation(
            synced.incomingTxids,
            warning: params.observationWarning,
          )
        : null;
    return SyncPassOutcome(
      Ok(
        SyncCompletion(SyncMode.liquid, watch.elapsed, incomingTxids: incoming),
      ),
      retryable: false,
    );
  } on lwk.LwkError catch (error) {
    return SyncPassOutcome.failed(
      isLiquidStatusConflict(error) ? const SyncNeedsRepairFailure() : failure,
    );
  } on Exception {
    return SyncPassOutcome.failed(failure);
  } finally {
    store?.close();
  }
}

/// Prepare under the lease, retaining only an in-memory native scan state.
Future<PreparedSyncPass> prepareLiquidSync(
  SyncParams params,
  LiquidWalletDescriptor descriptor,
  int? issued,
) async {
  final watch = Stopwatch()..start();
  final wallet = await _openExistingWallet(params, descriptor);
  try {
    final state = await wallet.prepareScan();
    return _PreparedLiquidSync(params, descriptor, issued ?? 0, state, watch);
  } finally {
    wallet.dispose();
  }
}

Future<lwk.Wallet> _openExistingWallet(
  SyncParams params,
  LiquidWalletDescriptor descriptor,
) async {
  final network = LwkWalletStoreDatasource.network(descriptor.key.network);
  if (network == null) throw const NativeNetworkUnsupported();
  final wallet = await lwk.Wallet.openExisting(
    network: network,
    dbpath: nativeWalletStoragePath(params.root, descriptor.key),
    descriptor: lwk.Descriptor(ctDescriptor: descriptor.combinedCtDescriptor),
  );
  if (wallet == null) throw const NativeStoreMissing();
  return wallet;
}

final class _PreparedLiquidSync implements PreparedSyncPass {
  final SyncParams params;
  final LiquidWalletDescriptor descriptor;
  final int scannedThrough;
  final lwk.LiquidScanState state;
  final Stopwatch watch;
  Uint8List? _update;
  bool _fetched = false;

  @override
  bool needsRefetch = false;

  _PreparedLiquidSync(
    this.params,
    this.descriptor,
    this.scannedThrough,
    this.state,
    this.watch,
  );

  @override
  String? get cacheDiagnostics => null;

  @override
  Future<Result<void, SyncFailure>> fetch() async {
    try {
      // As in legacy LWK sync, this connects directly and always validates TLS.
      _update = await state.fetchUpdate(
        electrumUrl: params.connection.url,
        timeout: params.connection.timeout.inSeconds,
        stopAtIndex: scannedThrough,
      );
      _fetched = true;
      return const Ok(null);
    } on lwk.LwkError catch (error) {
      return Err(
        isLiquidStatusConflict(error)
            ? const SyncNeedsRepairFailure()
            : const SyncConnectionFailure(),
      );
    } on Exception {
      return const Err(SyncConnectionFailure());
    }
  }

  @override
  bool get coversFullWallet => true;

  @override
  Future<SyncPassOutcome> commit(
    PublicWalletDescriptor descriptor,
    int? issued, {
    required void Function() markMutation,
    required void Function(bool) reportChanges,
    Set<String> protectedLocalBroadcasts = const {},
    void Function(Set<String> listedTxids)? reportListedTxids,
    void Function(Set<String> conflictTxids)? reportConflictTxids,
  }) async {
    if (!_fetched) return SyncPassOutcome.failed(const SyncStorageFailure());
    // Deriving a Liquid receive address does not change the SDK's status. The
    // revision store's issued high-water mark separately bounds both chains.
    if (descriptor != this.descriptor || (issued ?? 0) > scannedThrough) {
      return _stale();
    }
    lwk.Wallet? wallet;
    try {
      final current = wallet = await _openExistingWallet(
        params,
        this.descriptor,
      );
      final lwk.LiquidScanApply result;
      try {
        result = await current.applyScan(
          state: state,
          encryptedUpdate: _update,
        );
      } on Exception {
        // apply_update can fail after native mutation, including in persistence.
        // The durable writer intent is already present at this point.
        if (_update != null) markMutation();
        rethrow;
      }
      if (result == lwk.LiquidScanApply.stale) return _stale();
      final applied = result == lwk.LiquidScanApply.applied;
      if (applied) markMutation();
      reportChanges(applied);
      final incoming = params.collectIncoming
          ? await collectPaymentObservation(
              () async => {
                for (final tx in await current.txs())
                  if (tx.kind == 'incoming') tx.txid,
              },
              warning: params.observationWarning,
            )
          : null;
      return SyncPassOutcome(
        Ok(
          SyncCompletion(
            SyncMode.liquid,
            watch.elapsed,
            incomingTxids: incoming,
          ),
        ),
        retryable: false,
      );
    } on NativeStoreMissing {
      return SyncPassOutcome.failed(const SyncNotFoundFailure());
    } on NativeNetworkUnsupported {
      return SyncPassOutcome.failed(const SyncUnsupportedNetworkFailure());
    } on lwk.LwkError catch (error) {
      // The binding returns live conflicts as a typed outcome. A status error
      // thrown by the opener means replay failed and still requires repair.
      return SyncPassOutcome.failed(
        isLiquidStatusConflict(error)
            ? const SyncNeedsRepairFailure()
            : const SyncStorageFailure(),
      );
    } on Exception {
      return SyncPassOutcome.failed(const SyncStorageFailure());
    } finally {
      wallet?.dispose();
    }
  }

  SyncPassOutcome _stale() {
    needsRefetch = true;
    return SyncPassOutcome.failed(const SyncBusyFailure());
  }

  @override
  Future<void> finishCache() async {}

  @override
  void close() {
    watch.stop();
    state.dispose();
    _update = null;
  }
}
