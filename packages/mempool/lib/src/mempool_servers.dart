part of 'mempool.dart';

/// Local configuration and connectivity checks for Mempool servers.
class MempoolServerSettings {
  final MempoolServerRepository _repository;
  final GetActiveMempoolServerUsecase _activeServer;
  final MempoolServerValidatorPort _validator;

  const MempoolServerSettings._({
    required this._repository,
    required this._activeServer,
    required this._validator,
  });

  @useResult
  Future<Result<MempoolServerSelection, MempoolFailure>> fetch({
    required Network network,
  }) async {
    if (!_offersChoice(network)) {
      return Err(MempoolUnsupportedNetworkFailure(network));
    }
    return LoadMempoolServerDataUsecase(serverRepository: _repository)
        .execute(network);
  }

  /// Validates and replaces the custom server for its network.
  @useResult
  Future<Result<void, MempoolFailure>> store(MempoolServer server) async {
    if (!_offersChoice(server.network)) {
      return Err(MempoolUnsupportedNetworkFailure(server.network));
    }
    return SetCustomMempoolServerUsecase(
      serverRepository: _repository,
      validator: _validator,
    ).execute(server);
  }

  @useResult
  Future<Result<void, MempoolFailure>> trash({required Network network}) async {
    if (!_offersChoice(network)) {
      return Err(MempoolUnsupportedNetworkFailure(network));
    }
    return _repository.deleteCustomServer(network);
  }

  /// Installs an explicitly selected onion without waiting for the probe.
  /// Active selection is custom-only as soon as this write succeeds.
  @useResult
  Future<Result<void, MempoolFailure>> stageOnion(MempoolServer server) async {
    if (!_offersChoice(server.network)) {
      return Err(MempoolUnsupportedNetworkFailure(server.network));
    }
    if (!server.isCustom ||
        !Uri.parse(server.fullUrl).host.endsWith('.onion')) {
      return const Err(MempoolInvalidUrlFailure());
    }
    return _repository.save(server);
  }

  @useResult
  Future<Result<void, MempoolFailure>> validate(MempoolServer server) async {
    if (!_offersChoice(server.network)) {
      return Err(MempoolUnsupportedNetworkFailure(server.network));
    }
    return _validator.validateServer(
      url: server.url,
      network: server.network,
      enableSsl: server.enableSsl,
    );
  }

  /// Base URL for Bitcoin fee estimates. A failed custom lookup stops selection.
  @useResult
  Future<Result<Uri, MempoolFailure>> activeBase({
    required BitcoinNetwork network,
  }) async {
    return switch (await _activeServer.execute(network)) {
      Ok(:final value) => _parseMempoolUri(value.fullUrl),
      Err(:final failure) => Err(failure),
    };
  }

  /// Regtest's explorers come with the build, so its server is no choice, as
  /// in the settings.
  static bool _offersChoice(Network network) => NetworkCapabilities.supports(
    network,
    NetworkCapability.publicFeeEstimates,
  );
}
