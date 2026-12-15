import 'package:electrum/setup.dart' show ElectrumServersPort;
import 'package:meta/meta.dart';
import 'package:preferences/preferences.dart' show Preferences;
import 'package:primitives/primitives.dart';
import 'package:secrets/secrets.dart' show SwapKeychain;

import 'data/boltz_swap_repository.dart';
import 'data/db/boltz_swaps_database.dart' show BoltzSwapsDatabase;
import 'data/db/drift_swap_row_store.dart';
import 'data/swap_integrations.dart';
import 'data/swap_server_setting_repository_impl.dart';
import 'data/swap_storage.dart';
import 'data/swap_store_impl.dart';
import 'domain/entities/swap.dart';
import 'domain/entities/swap_failure.dart';
import 'domain/swap_server_control.dart' show readSwapEnvironment;
import 'log.dart';
import 'util.dart' show LockupBroadcast, LockupChain, SwapsException;

/// What a background claim pass leaves behind.
enum BackgroundSwapClaimsOutcome {
  /// Every claimable swap was claimed, or none was due.
  done,

  /// A claim failed or the run ran out of time: try again later.
  retry,
}

/// Claims, while the app is closed, the swaps that pay one of our wallets: a
/// Lightning receive or a chain swap whose claim address is stored. A missed
/// claim can lose the swap at its timeout; a refund can wait for the app, so
/// this pass never refunds, never coop-signs and never broadcasts a lockup.
///
/// It reads each swap's own stored secrets through a background keychain,
/// never the swap master key, the seed or the session. It asks no wallet for
/// an address: a swap without a stored claim address waits for the app.
///
/// The app may run at the same time. A claim the other side already
/// broadcast is refused by the network as a double spend, and the app
/// records the spending transaction when it next resolves the swap: funds
/// are never at risk, at worst one attempt is wasted.
final class BackgroundSwapClaims {
  final BoltzSwapRepository _boltz;
  final SwapStoreImpl _store;

  BackgroundSwapClaims._(this._boltz, this._store);

  @visibleForTesting
  BackgroundSwapClaims.over(this._boltz, this._store);

  /// Null when the current environment has no Boltz server to claim from
  /// without Tor: regtest, or a server on an onion address.
  @useResult
  static Future<Result<BackgroundSwapClaims?, SwapsFailure>> open({
    required BoltzSwapsDatabase database,
    required SwapKeychain keychain,
    required Preferences preferences,
    required ElectrumServersPort electrum,
    required FastestFee fastestFee,
  }) async {
    swapsLog = const BullSwapsLog();
    try {
      final environment = await readSwapEnvironment(preferences);
      if (environment != NetworkEnv.mainnet &&
          environment != NetworkEnv.testnet) {
        return const Ok(null);
      }
      final isTestnet = environment == NetworkEnv.testnet;
      final server = (await SwapServerSettingRepositoryImpl(
        secrets: keychain,
      ).fetchFresh(isTestnet: isTestnet)).forEnvironment(isTestnet: isTestnet);
      if (isOnionHost(server.host)) return const Ok(null);
      final storage = SwapStorage(
        rows: DriftSwapRowStore(database),
        secrets: keychain,
      );
      return Ok(
        BackgroundSwapClaims._(
          BoltzSwapRepository.connect(
            url: server.host,
            credentials: server.credentials,
            storage: storage,
            environment: environment,
            electrum: SwapElectrumRunner(electrum),
            lockupChain: const _NoLockupChain(),
            newAddressFor: (_) async =>
                const Err(SwapsUnexpectedFailure('No wallet in background')),
            walletTx: (_, {required walletId}) async => null,
            walletTxs: (_, {bool sync = false}) async => null,
            fastestFee: fastestFee,
            wallets: ({required environment}) async => const [],
            swapMasterKeySource: ({required environment}) async => null,
          ),
          SwapStoreImpl(storage: storage, environment: environment),
        ),
      );
    } on SwapsFailure catch (failure) {
      return Err(failure);
    } on Exception catch (error) {
      return Err(SwapsStorageFailure(error.runtimeType.toString()));
    }
  }

  /// Refreshes the claim-side swaps from Boltz, then claims those now due,
  /// one at a time while [mayContinue] admits the next.
  Future<BackgroundSwapClaimsOutcome> run({
    required bool Function() mayContinue,
  }) async {
    final List<Swap> ongoing;
    switch (await _store.ongoing()) {
      case Ok(:final value):
        ongoing = value;
      case Err(:final failure):
        swapsLog.warning(
          'SWAPS: background claims unreadable (${failure.runtimeType})',
        );
        return BackgroundSwapClaimsOutcome.retry;
    }
    final ids = [
      for (final swap in ongoing)
        if (claimSide(swap)) swap.id,
    ];
    if (ids.isEmpty) return BackgroundSwapClaimsOutcome.done;
    if (!mayContinue()) return BackgroundSwapClaimsOutcome.retry;
    await _boltz.reconcileSwaps(ids);
    var outcome = BackgroundSwapClaimsOutcome.done;
    for (final id in ids) {
      if (!mayContinue()) return BackgroundSwapClaimsOutcome.retry;
      try {
        final swap = await _boltz.getSwap(swapId: id);
        if (!claimSide(swap) || swap.nextAction != SwapAction.claim) continue;
        if (await _boltz.claim(swap) case Err(:final failure)) {
          swapsLog.warning(
            'SWAPS: background claim of $id failed (${failure.runtimeType})',
          );
          outcome = BackgroundSwapClaimsOutcome.retry;
        } else {
          swapsLog.fine('SWAPS: background claim of $id broadcast');
        }
      } catch (error) {
        if (error is Error) rethrow;
        swapsLog.warning(
          'SWAPS: background claim of $id failed (${error.runtimeType})',
        );
        outcome = BackgroundSwapClaimsOutcome.retry;
      }
    }
    return outcome;
  }

  /// Stops Boltz traffic and joins the swap updates already admitted, so the
  /// database can close after it.
  Future<void> close() => _boltz.close();

  /// A swap this pass may claim: it pays one of our wallets at a stored
  /// address, and nothing has settled it yet.
  @visibleForTesting
  static bool claimSide(Swap swap) => switch (swap) {
    LnReceiveSwap(
      :final receiveTxid,
      :final receiveAddress,
      :final wasDirectPayment,
    ) =>
      receiveTxid == null && receiveAddress != null && !wasDirectPayment,
    ChainSwap(
      :final receiveTxid,
      :final refundTxid,
      :final receiveAddress,
      :final status,
    ) =>
      receiveTxid == null &&
          refundTxid == null &&
          receiveAddress != null &&
          !status.hasFailed,
    LnSendSwap() => false,
  };

  @visibleForTesting
  static bool isOnionHost(String url) {
    final host = Uri.tryParse(url)?.host ?? url;
    return host.endsWith('.onion') || url.contains('.onion');
  }
}

/// A claim never sends a lockup; any use is a bug.
final class _NoLockupChain implements LockupChain {
  const _NoLockupChain();

  @override
  Future<String?> txidOf({required String signedTx, required bool isLiquid}) =>
      throw SwapsException('No lockup in a background claim');

  @override
  Future<bool> isKnown({
    required String txid,
    required String signedTx,
    required bool isLiquid,
    required NetworkEnv environment,
  }) => throw SwapsException('No lockup in a background claim');

  @override
  Future<LockupBroadcast> broadcast({
    required String signedTx,
    required bool isLiquid,
    required NetworkEnv environment,
    void Function()? requireAdmission,
  }) => throw SwapsException('No lockup in a background claim');
}
