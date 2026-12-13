import 'package:bull_logger/bull_logger.dart';
import 'package:bull_tor/tor.dart';
import 'package:electrum/electrum.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:mempool/mempool.dart';
import 'package:meta/meta.dart';
import 'package:preferences/preferences.dart';
import 'package:primitives/primitives.dart';

import '../electrum_settings/domain/add_electrum_server_usecase.dart';
import '../electrum_settings/domain/update_electrum_settings_usecase.dart';
import '../mempool_settings/domain/usecases/set_custom_mempool_server_usecase.dart';
import '../mempool_settings/domain/mempool_settings_network.dart';
import '../tor_settings/presentation/tor_settings_cubit.dart';
import '../tor_settings/public/tor_settings_bottom_sheet.dart';
import 'network_privacy_failure.dart';
import 'onion_setup.dart';

/// Applies network privacy selections after app services are available.
final class NetworkPrivacy {
  final Preferences _preferences;
  final EmbeddedTor _tor;
  final ElectrumServers _electrum;
  final AddElectrumServerUsecase _addElectrum;
  final SetCustomMempoolServerUsecase _setMempool;
  final Mempool _mempool;
  final TorSettingsCubit Function() _createTorSettings;

  NetworkPrivacy._(
    this._preferences,
    this._tor,
    this._electrum,
    this._mempool,
    this._createTorSettings,
  ) : _addElectrum = AddElectrumServerUsecase(
        _electrum,
        UpdateElectrumSettingsUsecase(_electrum.options),
      ),
      _setMempool = SetCustomMempoolServerUsecase(_mempool, _preferences);

  Future<void> showTorSettings(BuildContext context) async {
    final cubit = _createTorSettings();
    try {
      await TorSettingsBottomSheet.show(context, cubit: cubit);
    } finally {
      await cubit.close();
    }
  }

  /// Installs the custom-only configuration before foreground networking.
  /// Bootstrap and probes are deferred until the host starts the session.
  @useResult
  Future<Result<OnionSetup?, NetworkPrivacyFailure>> prepareOnionSetup({
    required OnionAddress? electrum,
    required OnionAddress? mempool,
    required SavePendingOnion savePending,
  }) async {
    if (electrum == null && mempool == null) return const Ok(null);
    final environment = await _preferences.readActiveEnvironment();
    if (environment case Err()) {
      return const Err(NetworkPrivacyUnexpectedFailure());
    }
    final active = (environment as Ok<Environment, PreferencesFailure>).value;
    Future<StagedOnion?> stage(
      OnionService service,
      OnionAddress address,
    ) async {
      // Some developer profiles have no default for this service either.
      // Retain the intent and let the user dismiss it rather than strand them
      // on startup before they can reach the status sheet.
      StagedOnion unsupported() => StagedOnion(
        address,
        service.name,
        () async => OnionCheck.wrongNetwork,
        () async => true,
      );
      switch (service) {
        case OnionService.electrum:
          final ElectrumServerNetwork network;
          try {
            network = ElectrumServerNetwork.fromNetworkEnv(
              active.networkEnv,
              isLiquid: false,
            );
          } on ElectrumUnsupportedNetworkException {
            return unsupported();
          }
          final installed = await _electrum.stageOnion(
            address.url,
            network: network,
            enableSsl: address.enableSsl,
          );
          if (installed case Ok(:final value)) {
            return StagedOnion(
              address,
              value.url,
              () async => switch (await _electrum.verifyOnion(value)) {
                Ok() => OnionCheck.verified,
                Err(
                  failure: ElectrumProbeFailure(
                    kind: ElectrumProbeFailureKind.wrongNetwork,
                  ),
                ) =>
                  OnionCheck.wrongNetwork,
                Err() => OnionCheck.unreachable,
              },
              () async => (await _electrum.trash(
                value.url,
                network: network,
              )).fold((_) => true, (_) => false),
            );
          }
          return null;
        case OnionService.mempool:
          if (active.networkEnv != NetworkEnv.mainnet &&
              active.networkEnv != NetworkEnv.testnet) {
            return unsupported();
          }
          final result = await withMempoolSettingsNetwork<StagedOnion>(
            environment,
            network: BitcoinNetwork.mainnet,
            operation: (network) async {
              final parsed = MempoolServer.tryCreateCustom(
                url: address.url,
                network: network,
                enableSsl: address.enableSsl,
              );
              if (parsed case Err(:final failure)) return Err(failure);
              final server =
                  (parsed as Ok<MempoolServer, MempoolFailure>).value;
              return (await _mempool.servers.stageOnion(server)).map(
                (_) => StagedOnion(
                  (url: server.url, enableSsl: server.enableSsl),
                  // Replacing a Mempool selection writes the same slot.
                  'mempool',
                  () async => switch (await _mempool.servers.validate(server)) {
                    Ok() => OnionCheck.verified,
                    Err(failure: MempoolValidationNetworkMismatchFailure()) =>
                      OnionCheck.wrongNetwork,
                    Err() => OnionCheck.unreachable,
                  },
                  () async =>
                      (await _mempool.servers.trash(network: network))
                          .fold((_) => true, (_) => false),
                ),
              );
            },
          );
          return result.fold((value) => value, (_) => null);
      }
    }

    final selected = <OnionService, StagedOnion>{};
    if (electrum != null) {
      final staged = await stage(OnionService.electrum, electrum);
      if (staged == null) return const Err(NetworkPrivacyElectrumFailure());
      selected[OnionService.electrum] = staged;
    }
    if (mempool != null) {
      final staged = await stage(OnionService.mempool, mempool);
      if (staged == null) return const Err(NetworkPrivacyMempoolFailure());
      selected[OnionService.mempool] = staged;
    }
    return Ok(OnionSetup(_tor, selected, savePending, stage));
  }

  /// Persists the mode before applying it to embedded Tor.
  @useResult
  Future<Result<void, NetworkPrivacyFailure>> setTorTransport(
    TorTransportMode mode,
  ) => _apply(() async {
    // Unlike the interactive toggle, a staged selection must report a
    // failed write so the caller can retain it and retry.
    if (await _preferences.setTorTransportMode(mode) case Err()) {
      return const NetworkPrivacyTorFailure();
    }
    try {
      return switch (await _tor.setMode(mode)) {
        TorReady() => null,
        _ => const NetworkPrivacyTorFailure(),
      };
    } on TorBackendException {
      return const NetworkPrivacyTorFailure();
    }
  });

  /// Probes and adds a custom Bitcoin server for the active environment.
  @useResult
  Future<Result<void, NetworkPrivacyFailure>> addElectrumServer({
    required String url,
    required bool enableSsl,
  }) => _apply(() async {
    final Environment environment;
    switch (await _preferences.readActiveEnvironment()) {
      case Ok(:final value):
        environment = value;
      case Err():
        return const NetworkPrivacyUnexpectedFailure();
    }

    final ElectrumServerNetwork network;
    try {
      network = ElectrumServerNetwork.fromNetworkEnv(
        environment.networkEnv,
        isLiquid: false,
      );
    } on ElectrumUnsupportedNetworkException {
      return const NetworkPrivacyElectrumFailure();
    }

    final int? lastPriority;
    switch (await _electrum.fetch(network: network)) {
      case Ok(:final value):
        lastPriority = value
            .where((server) => server.isCustom)
            .lastOrNull
            ?.priority;
      case Err():
        return const NetworkPrivacyElectrumFailure();
    }
    final ElectrumOptions options;
    switch (await _electrum.options.fetch(network: network)) {
      case Ok(:final value):
        options = value;
      case Err():
        return const NetworkPrivacyElectrumFailure();
    }
    return switch (await _addElectrum.execute(
      url: url,
      enableSsl: enableSsl,
      network: network,
      lastPriority: lastPriority,
      currentOptions: () => options,
    )) {
      Ok() => null,
      Err() => const NetworkPrivacyElectrumFailure(),
    };
  });

  /// Probes and replaces the custom Bitcoin explorer for the active environment.
  @useResult
  Future<Result<void, NetworkPrivacyFailure>> setMempoolServer({
    required String url,
    required bool enableSsl,
  }) => _apply(() async {
    // The use case resolves this Bitcoin chain marker against Preferences,
    // rejecting environments with no public explorer before it probes.
    return switch (await _setMempool.execute(
      url,
      network: BitcoinNetwork.mainnet,
      enableSsl: enableSsl,
    )) {
      Ok() => null,
      Err() => const NetworkPrivacyMempoolFailure(),
    };
  });

  Future<Result<void, NetworkPrivacyFailure>> _apply(
    Future<NetworkPrivacyFailure?> Function() operation,
  ) async {
    final NetworkPrivacyFailure? failure;
    try {
      failure = await operation();
    } on Exception {
      return _failed(const NetworkPrivacyUnexpectedFailure());
    }
    return failure == null ? const Ok(null) : _failed(failure);
  }

  Result<void, NetworkPrivacyFailure> _failed(NetworkPrivacyFailure failure) {
    log.warning('Network privacy update failed: ${failure.runtimeType}');
    return Err(failure);
  }
}

void setupNetworkPrivacy(GetIt services, Preferences preferences) {
  services.registerLazySingleton<NetworkPrivacy>(
    () => NetworkPrivacy._(
      preferences,
      services<Tor>().embedded,
      services<Electrum>().servers,
      services<Mempool>(),
      services.get<TorSettingsCubit>,
    ),
  );
}
