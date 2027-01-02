import 'dart:async';

import 'package:bull_pricer/src/data/models/price_history_response_model.dart';
import 'package:bull_pricer/src/data/models/price_response_model.dart';
import 'package:bull_pricer/src/domain/entities/price_history_interval.dart';
import 'package:bull_pricer/src/domain/entities/supported_currency.dart';
import 'package:dio/dio.dart';
import 'package:primitives/primitives.dart';

final class PricerApiDatasource {
  static const _pricePath = '/public/price';

  static const _mainnetBaseUrl = 'https://api.bullbitcoin.com';
  static const _testnetBaseUrl = 'https://api05.bullbitcoin.dev';

  static const _timeout = Duration(seconds: 10);

  /// Reads the login of Bull Bitcoin's regtest servers, as the value of an
  /// `Authorization` header; null when none is saved.
  final Future<String?> Function()? _readRegtestLogin;

  const PricerApiDatasource({this._readRegtestLogin});

  /// Public price: no account needed.
  Future<PriceResponseModel> indexPrice(
    BitcoinNetwork network,
    SupportedCurrency currency,
  ) async {
    final dio = _clientHttp(network);
    final params = {'fromCurrency': 'BTC', 'toCurrency': currency.code};
    final body = await _request(dio, 'getRate', params);
    return _priceFrom(body);
  }

  /// Public price history
  Future<PriceHistoryResponseModel> indexPriceHistory(
    BitcoinNetwork network,
    SupportedCurrency currency,
    PriceHistoryInterval interval, {
    required DateTime from,
    required DateTime to,
  }) async {
    final dio = _clientHttp(network);
    final params = {
      'fromCurrency': 'BTC',
      'toCurrency': currency.code,
      'interval': interval.code,
      'fromDate': '${from.millisecondsSinceEpoch}',
      'toDate': '${to.millisecondsSinceEpoch}',
    };
    final body = await _request(dio, 'getIndexRateHistory', params);
    return PriceHistoryResponseModel.fromJson(_elementOf(body));
  }

  Dio _clientHttp(BitcoinNetwork network) {
    return Dio(
      BaseOptions(
        baseUrl: _baseUrl(network),
        connectTimeout: _timeout,
        sendTimeout: _timeout,
        receiveTimeout: _timeout,
        contentType: Headers.jsonContentType,
      ),
    );
  }

  static String _baseUrl(BitcoinNetwork network) => switch (network) {
    BitcoinNetwork.mainnet => _mainnetBaseUrl,
    BitcoinNetwork.testnet => _testnetBaseUrl,
    BitcoinNetwork.regtest =>
      switch (RegtestProfile.fromBuildEnvironment()?.exchange) {
        final exchange? => exchange.api.toString(),
        null => throw PricerUnsupportedNetworkException(network),
      },
    BitcoinNetwork.signet => throw PricerUnsupportedNetworkException(network),
  };

  /// The regtest login goes only to the servers it belongs to, and no redirect
  /// carries it elsewhere.
  Future<Options?> _login(Dio clientHttp) async {
    if (!RegtestProfile.isBehindLogin(Uri.parse(clientHttp.options.baseUrl))) {
      return null;
    }
    return Options(
      headers: {'Authorization': ?await _readRegtestLogin?.call()},
      followRedirects: false,
    );
  }

  Future<Object?> _request(
    Dio clientHttp,
    String method,
    Map<String, String> params,
  ) async {
    final response = await clientHttp
        .post<Object?>(
          _pricePath,
          data: {
            'id': 1,
            'jsonrpc': '2.0',
            'method': method,
            'params': {'element': params},
          },
          options: await _login(clientHttp),
        )
        .timeout(_timeout);
    return response.data;
  }

  PriceResponseModel _priceFrom(Object? body) =>
      PriceResponseModel.fromJson(_elementOf(body));

  Map<String, dynamic> _elementOf(Object? body) => switch (body) {
    {'error': final Object error} => throw FormatException(
      'Price API error: $error',
      body,
    ),
    {'result': {'element': final Map<String, dynamic> element}} => element,
    _ => throw FormatException('No price in the answer', body),
  };
}

/// This network has no price service: the request was never sent.
final class PricerUnsupportedNetworkException implements Exception {
  final BitcoinNetwork network;

  const PricerUnsupportedNetworkException(this.network);
}
