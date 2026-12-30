import 'package:bull_logger/bull_logger.dart';
import 'package:primitives/primitives.dart';
import 'package:synchronized/synchronized.dart';

import '../domain/exchange_basic_auth.dart';
import '../domain/exchange_failure.dart';
import 'storage/exchange_credential_storage.dart';

/// Basic Auth of the testnet or regtest servers in the module database. A read failure is reported, not
/// treated as an absent credential.
final class StoredExchangeBasicAuth implements ExchangeBasicAuthStore {
  final Future<ExchangeBasicAuthValues> Function() _read;
  final Future<void> Function({String? username, String? password}) _write;
  final _mutation = Lock();

  StoredExchangeBasicAuth.testnet(ExchangeCredentialStorage storage)
    : _read = storage.readBasicAuth,
      _write = storage.writeBasicAuth;

  StoredExchangeBasicAuth.regtest(ExchangeCredentialStorage storage)
    : _read = storage.readRegtestBasicAuth,
      _write = storage.writeRegtestBasicAuth;

  @override
  Future<Result<ExchangeBasicAuthValues, ExchangeFailure>> read() async {
    try {
      return Ok(await _read());
    } on Exception catch (error) {
      log.warning('Exchange basic auth read failed', error: error.runtimeType);
      return const Err(ExchangeCredentialReadFailure());
    }
  }

  @override
  Future<Result<void, ExchangeFailure>> save({
    String? username,
    String? password,
  }) => _mutation.synchronized(() async {
    try {
      await _write(username: username, password: password);
      return const Ok(null);
    } on Exception catch (error) {
      log.warning('Exchange basic auth write failed', error: error.runtimeType);
      return const Err(ExchangeBasicAuthSaveFailure());
    }
  });
}
