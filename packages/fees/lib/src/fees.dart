import 'package:dio/dio.dart';
import 'package:mempool/mempool.dart';
import 'package:meta/meta.dart';
import 'package:primitives/primitives.dart';
import 'package:sync/setup.dart' show WalletConnectionPort;

import 'data/electrum_fee_source.dart';
import 'data/mempool_fees_datasource.dart';
import 'data/mempool_fees_mapper.dart';
import 'domain/fees_entity.dart';
import 'domain/fees_failure.dart';

enum FeeSource { electrum, mempool }

typedef _SourceSelection = ({FeeSource source, Uri? base});

/// Provides fee estimates for the requested network.
class Fees {
  final ElectrumFeeSource _electrum;
  final Mempool _mempool;
  final FeesDatasource _http;
  final Future<String?> Function(String key) _readPreference;
  final Future<void> Function(String key, String value) _writePreference;
  final Future<bool> Function(BitcoinNetwork network) _allowsDirectFees;

  static const _sourceKey = 'bitcoinFeeSource';

  Fees._(
    this._electrum,
    this._mempool,
    this._http,
    this._readPreference,
    this._writePreference,
    this._allowsDirectFees,
  );

  static Fees open({
    required WalletConnectionPort connections,
    required Mempool mempool,
    required Future<String?> Function(String key) readPreference,
    required Future<void> Function(String key, String value) writePreference,
    required Future<bool> Function(BitcoinNetwork network) allowsDirectFees,
    Dio Function(String baseUrl)? mempoolHttpClient,
  }) => Fees._(
    ElectrumFeeSource(connections),
    mempool,
    FeesDatasource(dioBuilder: mempoolHttpClient),
    readPreference,
    writePreference,
    allowsDirectFees,
  );

  @useResult
  Future<Result<FeeSource, FeesFailure>> readSource({
    required BitcoinNetwork network,
  }) async => (await _selectSource(network)).map((choice) => choice.source);

  /// The selected source and the network default, even if they differ.
  @useResult
  Future<Result<({FeeSource selected, FeeSource defaultSource}), FeesFailure>>
  readSourceSettings({required BitcoinNetwork network}) async {
    switch (await _readSavedSource()) {
      case Err(:final failure):
        return Err(failure);
      case Ok(value: final saved):
        final defaultSource = (await _defaultSelection(network)).source;
        return Ok((
          selected: saved ?? defaultSource,
          defaultSource: defaultSource,
        ));
    }
  }

  Future<Result<FeeSource?, FeesFailure>> _readSavedSource() async {
    try {
      final saved = await _readPreference(_sourceKey);
      return Ok(switch (saved) {
        null => null,
        final value when value == FeeSource.mempool.name => FeeSource.mempool,
        _ => FeeSource.electrum,
      });
    } on Exception {
      return const Err(FeeSourceReadFailure());
    }
  }

  Future<Result<_SourceSelection, FeesFailure>> _selectSource(
    BitcoinNetwork network,
  ) async => switch (await _readSavedSource()) {
    Ok(value: final source?) => Ok((source: source, base: null)),
    Ok() => Ok(await _defaultSelection(network)),
    Err(:final failure) => Err(failure),
  };

  Future<_SourceSelection> _defaultSelection(BitcoinNetwork network) async {
    const electrum = (source: FeeSource.electrum, base: null);
    if (!NetworkCapabilities.supports(
      network,
      NetworkCapability.publicFeeEstimates,
    )) {
      return electrum;
    }
    try {
      if (!await _allowsDirectFees(network)) return electrum;
      if (await _mempool.servers.activeBase(network: network)
          case Ok(:final value) when !_isOnion(value)) {
        return (source: FeeSource.mempool, base: value);
      }
    } on Exception {
      // Unknown routing must not turn an unsaved choice into direct HTTP.
      return electrum;
    }
    return electrum;
  }

  @useResult
  Future<Result<void, FeesFailure>> saveSource(FeeSource source) async {
    try {
      await _writePreference(_sourceKey, source.name);
      return const Ok(null);
    } on Exception {
      return const Err(FeeSourceWriteFailure());
    }
  }

  /// Electrum alone, for headless callers that open no mempool store.
  /// Liquid uses its relay floor.
  @useResult
  static Future<Result<FeeOptions, FeesFailure>> estimateWithElectrum(
    WalletConnectionPort connections,
    Network network,
  ) => switch (network) {
    LiquidNetwork() => Future.value(const Ok(_liquidFees)),
    BitcoinNetwork.signet => Future.value(
      const Err(FeeEstimateUnavailableFailure()),
    ),
    final BitcoinNetwork bitcoin => ElectrumFeeSource(
      connections,
    ).estimate(bitcoin),
  };

  /// Liquid uses its relay floor and regtest always uses local Electrum.
  @useResult
  Future<Result<FeeOptions, FeesFailure>> estimate(
    Network network, {
    FeeSource? source,
  }) => switch (network) {
    LiquidNetwork() => Future.value(const Ok(_liquidFees)),
    BitcoinNetwork.regtest => _electrum.estimate(BitcoinNetwork.regtest),
    BitcoinNetwork.signet => Future.value(
      const Err(FeeEstimateUnavailableFailure()),
    ),
    final BitcoinNetwork bitcoin => _estimateBitcoin(bitcoin, source),
  };

  Future<Result<FeeOptions, FeesFailure>> _estimateBitcoin(
    BitcoinNetwork network,
    FeeSource? override,
  ) async {
    final Result<_SourceSelection, FeesFailure> source = override == null
        ? await _selectSource(network)
        : Ok((source: override, base: null));
    return switch (source) {
      Err(:final failure) => Err(failure),
      Ok(value: (source: FeeSource.electrum, base: _)) => _electrum.estimate(
        network,
      ),
      Ok(value: (source: FeeSource.mempool, :final base)) => _estimateMempool(
        network,
        base,
      ),
    };
  }

  Future<Result<FeeOptions, FeesFailure>> _estimateMempool(
    BitcoinNetwork network,
    Uri? base,
  ) async {
    try {
      final selection = base == null
          ? await _mempool.servers.activeBase(network: network)
          : Ok<Uri, MempoolFailure>(base);
      switch (selection) {
        case Err():
          return const Err(FeeEstimateUnavailableFailure());
        case Ok(:final value):
          if (_isOnion(value)) {
            return const Err(FeeEstimateUnavailableFailure());
          }
          final fees = await _http.fetchBitcoinNetworkFees(
            baseUrl: value.toString(),
          );
          return Ok(MempoolFeesMapper.toFeeOptions(fees));
      }
    } on Exception {
      return const Err(FeeEstimateUnavailableFailure());
    }
  }

  static bool _isOnion(Uri base) =>
      base.host.endsWith('.onion') || base.host.endsWith('.onion.');

  static const _liquidFees = FeeOptions(
    fastest: NetworkFeeRelayPolicy.minRelay,
    economic: NetworkFeeRelayPolicy.minRelay,
    slow: NetworkFeeRelayPolicy.minRelay,
    minRelay: NetworkFeeRelayPolicy.minRelay,
  );
}
