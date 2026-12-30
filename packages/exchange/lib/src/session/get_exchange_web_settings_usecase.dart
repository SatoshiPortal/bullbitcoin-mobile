import 'package:bull_logger/bull_logger.dart';
import 'package:meta/meta.dart';
import 'package:preferences/preferences.dart';
import 'package:primitives/primitives.dart';

import '../domain/exchange_basic_auth.dart';
import '../domain/exchange_failure.dart';
import 'read_exchange_environment.dart';

class GetExchangeWebSettingsUsecase {
  final ActiveEnvironmentReader _environment;
  final ExchangeBasicAuthStore _basicAuth;
  final ExchangeBasicAuthStore? _regtestBasicAuth;

  GetExchangeWebSettingsUsecase({
    required this._environment,
    required this._basicAuth,
    this._regtestBasicAuth,
  });

  /// The credential of testnet or regtest is read only there. A failed read is
  /// reported: loading the WebView without it would look like a rejected login.
  @useResult
  Future<Result<ExchangeWebPreferences, ExchangeFailure>> execute() async {
    try {
      final Environment environment;
      switch (await _environment.readActiveEnvironment()) {
        case Ok(:final value):
          environment = value;
        case Err():
          log.warning('Could not load exchange web settings: preferences');
          return const Err(ExchangeUnexpectedFailure());
      }
      if (!exchangeNetworkAvailable(environment)) {
        return const Err(ExchangeUnsupportedNetworkFailure());
      }
      final store = switch (environment) {
        Environment.mainnet => null,
        Environment.testnet => _basicAuth,
        Environment.regtest => _regtestBasicAuth,
      };
      if (store == null) return Ok((environment: environment, basicAuth: null));
      switch (await store.read()) {
        case Err(:final failure):
          return Err(failure);
        case Ok(value: (username: final username?, password: final password?)):
          return Ok((
            environment: environment,
            basicAuth: (username: username, password: password),
          ));
        case Ok():
          if (environment == Environment.regtest && _regtestAsksForLogin) {
            return const Err(ExchangeServerLoginFailure());
          }
          return Ok((environment: environment, basicAuth: null));
      }
    } on Exception catch (exception, trace) {
      log.warning(
        'Could not load exchange web settings: ${exception.runtimeType}',
        trace: trace,
      );
      return const Err(ExchangeUnexpectedFailure());
    }
  }

  static bool get _regtestAsksForLogin =>
      switch (RegtestProfile.fromBuildEnvironment()?.exchange) {
        final exchange? => RegtestProfile.isBehindLogin(exchange.accounts),
        null => false,
      };
}
