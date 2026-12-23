import 'package:electrum/setup.dart' show ElectrumServersPort;
import 'package:fees/fees.dart';
import 'package:meta/meta.dart';
import 'package:preferences/preferences.dart' show Preferences;
import 'package:primitives/primitives.dart';
import 'package:secrets/secrets.dart';
import 'package:sync/setup.dart' show WalletConnectionPort;

import 'data/auto_swap_settings_repository_impl.dart';
import 'data/boltz_swap_repository.dart';
import 'data/db/boltz_swaps_database.dart' show BoltzSwapsDatabase;
import 'data/db/drift_swap_row_store.dart';
import 'data/swap_claim_fee.dart';
import 'data/swap_integrations.dart';
import 'data/swap_route_setting_repository_impl.dart';
import 'data/swap_server_setting_repository_impl.dart';
import 'data/swap_storage.dart';
import 'data/swap_store_impl.dart';
import 'data/zero_conf_setting_repository_impl.dart';
import 'domain/auto_swap_settings_repository.dart';
import 'domain/boltz_swaps.dart';
import 'domain/entities/auto_swap.dart';
import 'domain/entities/regtest_boltz_profile.dart';
import 'domain/entities/swap.dart' show SwapProvider;
import 'domain/entities/swap_failure.dart';
import 'domain/entities/swap_route.dart';
import 'domain/entities/swap_server.dart';
import 'domain/entities/zero_conf_policy.dart';
import 'domain/repositories/zero_conf_setting_repository.dart';
import 'domain/swap_resolver.dart';
import 'domain/swap_routing.dart';
import 'domain/swap_server_control.dart';
import 'domain/swap_store.dart';
import 'domain/swap_watcher.dart';
import 'log.dart';
import 'swap_engine_switcher.dart';
import 'switchable_swap_engine.dart';
import 'util.dart' show SwapWalletInfo, SwapWalletTx;

/// Automatic swap settings in the canonical swap store.
///
/// Every read and write names its network: the settings form must not resolve
/// the environment on each call, or a switch between populating it and saving
/// it would apply one network's form — recipient wallet included — to another
/// network's row.
abstract interface class AutoSwapSettings {
  @useResult
  Future<Result<AutoSwap, SwapsFailure>> readAutoSwap({
    required LiquidNetwork network,
  });

  /// [canCommit] may revoke the write until the store submits its transaction
  /// for commit. A revoked write is a successful no-op.
  @useResult
  Future<Result<void, SwapsFailure>> saveAutoSwap(
    AutoSwap settings, {
    required LiquidNetwork network,
    bool Function()? canCommit,
  });
}

/// The user's zero-conf choice in the canonical swap store. Every read and
/// write names its environment, so a switch between showing the choice and
/// saving it can never apply one environment's choice to another.
abstract interface class ZeroConfPolicySettings {
  @useResult
  Future<Result<ZeroConfPolicy, SwapsFailure>> readZeroConf({
    required NetworkEnv environment,
  });

  @useResult
  Future<Result<void, SwapsFailure>> saveZeroConf(
    ZeroConfPolicy policy, {
    required NetworkEnv environment,
  });
}

/// The foreground Boltz engine. Its read, resolution and creation handles
/// stay valid across a switch of environment or server.
final class Swaps
    implements
        SwapServerSettings,
        AutoSwapSettings,
        SwapRouting,
        ZeroConfPolicySettings {
  final SwapServerControl _servers;
  final AutoSwapSettingsRepository _autoSwap;
  final SwapRouting _routing;
  final ZeroConfSettingRepository _zeroConf;
  final SwitchableSwapEngine _engine;
  final SwapEngineSwitcher _switcher;
  final SwapWatcher watcher;
  Future<void>? _closing;

  Swaps._(
    this._servers,
    this._autoSwap,
    this._routing,
    this._zeroConf,
    this._engine,
    this._switcher,
    this.watcher,
  );

  SwapStore get store => _engine;
  SwapResolver get resolver => _engine;
  BoltzSwaps get boltz => _engine;

  /// Opens an engine over databases already admitted by the storage owner.
  /// The caller retains the databases' lifetime and starts foreground work
  /// only once all other application services are ready.
  @useResult
  static Future<Result<Swaps, SwapsFailure>> open({
    required BoltzSwapsDatabase database,
    required Secrets secrets,
    required Preferences preferences,
    required ElectrumServersPort electrum,
    required WalletConnectionPort connections,
    required Fees fees,
    required Future<List<SwapWalletInfo>> Function(NetworkEnv) wallets,
    required Future<Fingerprint?> Function(NetworkEnv)
    defaultBitcoinFingerprint,
    required NewAddressFor newAddressFor,
    required Future<SwapWalletTx?> Function(String, {required String walletId})
    walletTx,
    required Future<List<SwapWalletTx>> Function(String, {bool sync}) walletTxs,
    @visibleForTesting
    RegtestProfile? Function() regtestProfileResolver =
        RegtestProfile.fromBuildEnvironment,
  }) async {
    final servers = SwapServerSettingRepositoryImpl(
      secrets: secrets.swapKeychain,
    );
    final storage = SwapStorage(
      rows: DriftSwapRowStore(database),
      secrets: secrets.swapKeychain,
    );
    final keySource = SwapKeySource(secrets, defaultBitcoinFingerprint);
    final zeroConf = ZeroConfSettingRepositoryImpl(database);
    final electrumRunner = SwapElectrumRunner(electrum);
    final lockup = SyncLockupChain(
      connections,
      settingsRepository: preferences,
    );

    Future<SwapEngineParts> build({required NetworkEnv environment}) async {
      final bitcoin = BitcoinNetwork.fromName(environment.name);
      if (!NetworkCapabilities.supports(bitcoin, NetworkCapability.swaps)) {
        throw const SwapsUnsupportedNetworkFailure();
      }
      final profile = RegtestBoltzProfile.forNetwork(
        environment,
        resolveProfile: regtestProfileResolver,
      );
      if (environment == NetworkEnv.regtest && profile == null) {
        throw const SwapsUnsupportedNetworkFailure();
      }
      final isTestnet = environment == NetworkEnv.testnet;
      final String url;
      SwapServerCredentials? credentials;
      if (profile == null) {
        final server = (await servers.fetch(isTestnet: isTestnet))
            .forEnvironment(isTestnet: isTestnet);
        url = server.host;
        credentials = server.credentials;
      } else {
        url = profile.server.host;
      }
      return (
        store: SwapStoreImpl(storage: storage, environment: environment),
        boltz: BoltzSwapRepository.connect(
          url: url,
          credentials: credentials,
          storage: storage,
          environment: environment,
          webSocketUrl: profile?.webSocket.toString(),
          bitcoinExplorerUrl: profile?.bitcoinExplorer.toString(),
          liquidExplorerUrl: profile?.liquidExplorer.toString(),
          electrum: electrumRunner,
          lockupChain: lockup,
          zeroConf: () async => switch (await zeroConf.read(environment)) {
            Ok(:final value) => value,
            Err() => ZeroConfPolicy.none,
          },
          newAddressFor: newAddressFor,
          walletTx: walletTx,
          walletTxs: walletTxs,
          fastestFee:
              ({
                required txSize,
                required isLiquid,
                required environment,
              }) async {
                final Network network = isLiquid
                    ? LiquidNetwork.fromName(environment.name)
                    : BitcoinNetwork.fromName(environment.name);
                return estimateSwapClaimFee(
                  fees,
                  network: network,
                  txSize: txSize,
                );
              },
          wallets: ({required environment}) => wallets(environment),
          swapMasterKeySource: keySource.swapMasterKey,
        ),
      );
    }

    swapsLog = const BullSwapsLog();
    try {
      final engine = SwitchableSwapEngine(
        await build(environment: await readSwapEnvironment(preferences)),
      );
      final watcher = SwapWatcher(
        store: engine,
        resolvers: {SwapProvider.boltz: engine},
      );
      final switcher = SwapEngineSwitcher(
        settingsRepository: preferences,
        engine: engine,
        swapWatcher: watcher,
        build: build,
      );
      return Ok(
        Swaps._(
          SwapServerControl.forRuntime(
            settingsRepository: preferences,
            swapServerSettingRepository: servers,
            swapEngineSwitcher: switcher,
            swapStore: engine,
            regtestProfileResolver: regtestProfileResolver,
          ),
          AutoSwapSettingsRepositoryImpl(database),
          StoredSwapRouting(SwapRouteSettingRepositoryImpl(), preferences),
          zeroConf,
          engine,
          switcher,
          watcher,
        ),
      );
    } on SwapsFailure catch (failure) {
      return Err(failure);
    } on Exception catch (error) {
      return Err(SwapsStorageFailure(error.runtimeType.toString()));
    }
  }

  /// Starts listening for environment changes; does not start polling.
  void followEnvironment() => _switcher.start();

  /// Revokes the swap driver for a locked session. Completes once it is
  /// confirmed stopped; see [SwapEngineSwitcher.suspendSession].
  Future<void> suspend() => _switcher.suspendSession();

  /// Starts the driver again, once, after [suspend] completed.
  void resume() => _switcher.resumeSession();

  Future<void> close() => _closing ??= _switcher.dispose();

  @override
  Future<Result<ZeroConfPolicy, SwapsFailure>> readZeroConf({
    required NetworkEnv environment,
  }) => _zeroConf.read(environment);

  @override
  Future<Result<void, SwapsFailure>> saveZeroConf(
    ZeroConfPolicy policy, {
    required NetworkEnv environment,
  }) => _zeroConf.write(environment, policy);

  @override
  Future<SwapRoute> resolveRoute() => _routing.resolveRoute();

  @override
  @useResult
  Future<Result<SwapRouteSettings, SwapsFailure>> readRouteSettings() =>
      _routing.readRouteSettings();

  @override
  @useResult
  Future<Result<void, SwapsFailure>> setExchangeFallbackEnabled(bool enabled) =>
      _routing.setExchangeFallbackEnabled(enabled);

  @override
  @useResult
  Future<Result<void, SwapsFailure>> setRouteOverride(
    SwapRouteOverride override,
  ) => _routing.setRouteOverride(override);

  @override
  @useResult
  Future<Result<({SwapServer server, NetworkEnv environment}), SwapsFailure>>
  readServer() => _servers.readServer();

  @override
  @useResult
  Future<Result<SwapServer, SwapsFailure>> setServer(
    String input, {
    SwapServerCredentials? credentials,
  }) => _servers.setServer(input, credentials: credentials);

  @override
  @useResult
  Future<Result<AutoSwap, SwapsFailure>> readAutoSwap({
    required LiquidNetwork network,
  }) async {
    try {
      return Ok(await _autoSwap.getAutoSwapParams(network));
    } on SwapsFailure catch (failure) {
      return Err(failure);
    } on Exception catch (error) {
      return Err(SwapsStorageFailure(error.runtimeType.toString()));
    }
  }

  @override
  @useResult
  Future<Result<void, SwapsFailure>> saveAutoSwap(
    AutoSwap settings, {
    required LiquidNetwork network,
    bool Function()? canCommit,
  }) async {
    if (settings.violation != null) {
      return const Err(SwapsInvalidAutoSwapSettingsFailure());
    }
    try {
      await _autoSwap.updateAutoSwapParams(
        network,
        settings,
        canCommit: canCommit,
      );
      return const Ok(null);
    } on SwapsFailure catch (failure) {
      return Err(failure);
    } on Exception catch (error) {
      return Err(SwapsStorageFailure(error.runtimeType.toString()));
    }
  }
}
