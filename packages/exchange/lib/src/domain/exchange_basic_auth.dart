import 'dart:convert';

import 'package:meta/meta.dart';
import 'package:preferences/preferences.dart' show Environment;
import 'package:primitives/primitives.dart';

import 'exchange_failure.dart';

typedef ExchangeBasicAuthValues = ({String? username, String? password});

extension ExchangeBasicAuthHeader on ExchangeBasicAuthValues {
  /// The `Authorization` header value, or null unless both values are set.
  String? get authorizationHeader => switch (this) {
    (username: final user?, password: final secret?) =>
      'Basic ${base64Encode(utf8.encode('$user:$secret'))}',
    _ => null,
  };
}

/// The settings the Exchange WebViews load: the active network and, on
/// testnet, the sandbox's Basic Auth.
typedef ExchangeWebPreferences = ({
  Environment environment,
  String? exchangeTestnetBasicAuthUsername,
  String? exchangeTestnetBasicAuthPassword,
});

/// Stored Basic Auth of the testnet or regtest servers.
abstract interface class ExchangeBasicAuthStore {
  @useResult
  Future<Result<ExchangeBasicAuthValues, ExchangeFailure>> read();

  @useResult
  Future<Result<void, ExchangeFailure>> save({
    String? username,
    String? password,
  });
}
