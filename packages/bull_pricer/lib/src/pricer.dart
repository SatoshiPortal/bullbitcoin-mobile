import 'package:bull_pricer/src/data/datasources/pricer_api_datasource.dart';
import 'package:bull_pricer/src/data/datasources/pricer_cache_datasource.dart';
import 'package:bull_pricer/src/data/pricer_database.dart';
import 'package:bull_pricer/src/data/pricer_repository.dart';
import 'package:bull_pricer/src/domain/entities/bitcoin_price.dart';
import 'package:bull_pricer/src/domain/entities/price_point.dart';
import 'package:bull_pricer/src/domain/entities/supported_currency.dart';
import 'package:bull_pricer/src/domain/pricer_failure.dart';
import 'package:meta/meta.dart';
import 'package:primitives/primitives.dart';

abstract final class Pricer {
  static PricerRepository? _repository;

  /// [readRegtestLogin] reads the login of Bull Bitcoin's regtest servers, as
  /// the value of an `Authorization` header.
  static Future<void> init({
    required String databasePath,
    Future<String?> Function()? readRegtestLogin,
  }) async {
    if (_repository != null) return;

    final database = PricerDatabase.open(databasePath);

    _repository = PricerRepository(
      pricerCacheDatasource: PricerCacheDatasource(database),
      pricerApiDatasource: PricerApiDatasource(
        readRegtestLogin: readRegtestLogin,
      ),
    );
  }

  /// The approximate price of one bitcoin, the same for everyone; works
  /// without login.
  @useResult
  static Future<Result<BitcoinPrice, PricerFailure>> getIndexPrice({
    required BitcoinNetwork network,
    required SupportedCurrency currency,
  }) => _call(
    (repository) => repository.indexPrice(network: network, currency: currency),
  );

  /// Available index quotes for one captured network. Individual failures never borrow another currency's price.
  @useResult
  static Future<Result<Map<SupportedCurrency, BitcoinPrice>, PricerFailure>>
  getIndexPrices({required BitcoinNetwork network}) =>
      _call((repository) => repository.indexPrices(network: network));

  /// The price history of a chart, oldest first: the daily prices of the
  /// last 90 days and those of the last 15 minutes, fetched and stored. When
  /// a fetch fails, the stored history is used; when one of the two is still
  /// unavailable, the other is returned alone.
  @useResult
  static Future<Result<List<PricePoint>, PricerFailure>> getPriceHistory({
    required BitcoinNetwork network,
    required SupportedCurrency currency,
  }) => _call(
    (repository) =>
        repository.priceHistory(network: network, currency: currency),
  );

  static Future<Result<T, PricerFailure>> _call<T>(
    Future<Result<T, PricerFailure>> Function(PricerRepository) action,
  ) {
    final repository = _repository;
    if (repository == null) {
      throw StateError('Pricer.init was not called');
    }
    return action(repository);
  }
}
