import 'package:electrum/electrum.dart';
import 'package:electrum/setup.dart';
import 'package:fees/fees.dart';
import 'package:meta/meta.dart';
import 'package:preferences/preferences.dart' show Preferences;
import 'package:primitives/primitives.dart';
import 'package:secrets/secrets.dart' show SwapKeychain;

import 'data/boltz_api.dart' show defaultSwapReconciliationTimeout;
import 'data/boltz_swap_repository.dart';
import 'data/db/boltz_swaps_database.dart' show BoltzSwapsDatabase;
import 'data/db/drift_swap_row_store.dart';
import 'data/swap_integrations.dart';
import 'data/swap_server_setting_repository_impl.dart';
import 'data/swap_storage.dart';
import 'data/swap_store_impl.dart';
import 'domain/boltz_endpoints.dart';
import 'domain/entities/swap.dart';
import 'domain/entities/swap_failure.dart';
import 'log.dart';
import 'util.dart'
    show
        LockupBroadcast,
        LockupChain,
        SwapKeychainRefusedException,
        SwapsException;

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
  static const _claimReserve = Duration(seconds: 10);

  final BoltzSwapRepository _boltz;
  final SwapStoreImpl _store;

  BackgroundSwapClaims._(this._boltz, this._store);

  @visibleForTesting
  BackgroundSwapClaims.over(this._boltz, this._store);

  /// Null when the configured network routes require Tor.
  @useResult
  static Future<Result<BackgroundSwapClaims?, SwapsFailure>> open({
    required Future<BoltzSwapsDatabase?> Function() openDatabase,
    required SwapKeychain keychain,
    required Preferences preferences,
    required Future<Electrum?> Function() openElectrum,
    @visibleForTesting
    RegtestProfile? Function() regtestProfileResolver =
        RegtestProfile.fromBuildEnvironment,
  }) async {
    swapsLog = const BullSwapsLog();
    try {
      final settings = switch (await preferences.fetch()) {
        Ok(:final value) => value,
        Err() => throw const SwapsStorageFailure('Preferences read failed'),
      };
      final environment = settings.environment.networkEnv;
      if (settings.useTorProxy) return _skipTorRequired();
      final (:server, :profile) = await resolveBoltzEndpoints(
        environment,
        readServer: SwapServerSettingRepositoryImpl(secrets: keychain)
            .fetchFresh,
        resolveRegtestProfile: regtestProfileResolver,
      );
      if (isOnionHost(server.host)) return _skipTorRequired();

      final electrum = await openElectrum();
      if (electrum == null) {
        return const Err(SwapsStorageFailure('Electrum store unavailable'));
      }
      for (final isLiquid in [false, true]) {
        final network = ElectrumServerNetwork.fromNetworkEnv(
          environment,
          isLiquid: isLiquid,
        );
        switch (await electrum.servers.hasActiveOnionServer(network: network)) {
          case Ok(value: true):
            return _skipTorRequired();
          case Ok():
            break;
          case Err():
            return const Err(
              SwapsStorageFailure('Electrum servers unreadable'),
            );
        }
        // The native swap connection cannot carry an explicitly set SOCKS proxy.
        switch (await electrum.servers.options.fetch(network: network)) {
          case Ok(:final value) when value.socks5?.trim().isNotEmpty ?? false:
            return _skipTorRequired();
          case Ok():
            break;
          case Err():
            return const Err(
              SwapsStorageFailure('Electrum options unreadable'),
            );
        }
      }
      final database = await openDatabase();
      if (database == null) {
        return const Err(SwapsStorageFailure('Swaps store unavailable'));
      }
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
            webSocketUrl: profile?.webSocket.toString(),
            bitcoinExplorerUrl: profile?.bitcoinExplorer.toString(),
            liquidExplorerUrl: profile?.liquidExplorer.toString(),
            electrum: SwapElectrumRunner(electrum.integrationRunner),
            lockupChain: const _NoLockupChain(),
            newAddressFor: (_) async =>
                const Err(SwapsUnexpectedFailure('No wallet in background')),
            walletTx: null,
            walletTxs: (_, {bool sync = false}) async => null,
            fastestFee: fastestSwapFee(
              (network) => Fees.estimateWithElectrum(
                electrum.walletConnections,
                network,
              ),
            ),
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

  static Result<BackgroundSwapClaims?, SwapsFailure> _skipTorRequired() {
    swapsLog.fine('background.swaps.skipped.tor_required');
    return const Ok(null);
  }

  /// Refreshes claim-side swaps when there is time left over after reserving
  /// one claim, then rechecks [remaining] immediately before each claim.
  Future<BackgroundSwapClaimsOutcome> run({
    required Duration Function() remaining,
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
    final reconciliationBudget = remaining() - _claimReserve;
    final reconciled = reconciliationBudget > Duration.zero;
    if (reconciled) {
      await _boltz.reconcileSwaps(
        ids,
        timeout: reconciliationBudget < defaultSwapReconciliationTimeout
            ? reconciliationBudget
            : defaultSwapReconciliationTimeout,
      );
    }
    var outcome = BackgroundSwapClaimsOutcome.done;
    for (final id in ids) {
      try {
        final swap = await _boltz.getSwap(swapId: id);
        if (!claimSide(swap)) continue;
        if (swap.nextAction != SwapAction.claim) {
          if (!reconciled) outcome = BackgroundSwapClaimsOutcome.retry;
          continue;
        }
        if (remaining() < _claimReserve) {
          return BackgroundSwapClaimsOutcome.retry;
        }
        if (await _boltz.claim(swap) case Err(:final failure)) {
          swapsLog.warning(
            'SWAPS: background claim of $id failed (${failure.runtimeType})',
          );
          outcome = BackgroundSwapClaimsOutcome.retry;
        } else {
          swapsLog.fine('SWAPS: background claim of $id broadcast');
        }
      } on SwapKeychainRefusedException {
        swapsLog.fine('SWAPS: background claim left to the foreground');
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
