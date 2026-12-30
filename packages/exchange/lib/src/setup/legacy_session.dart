import 'package:preferences/preferences.dart';
import 'package:primitives/primitives.dart';

import '../domain/exchange_access.dart';
import '../domain/exchange_environment.dart';
import '../domain/exchange_failure.dart';
import '../session/read_exchange_environment.dart';

/// Captures the environment and credential under the same session. The epoch
/// is the current session's, or 0 while no session is signed in.
Future<
  Result<
    ({ExchangeEnvironment environment, int epoch, String? apiKey}),
    ExchangeFailure
  >
>
readLegacyExchangeSession({
  required Preferences preferences,
  required ExchangeSession? Function() readSession,
  required Future<Result<String?, Failure>> Function({
    required ExchangeEnvironment environment,
  })
  readKey,
}) async {
  final session = readSession();
  final epoch = session?.epoch ?? 0;
  final ExchangeEnvironment environment;
  switch (await readLegacyExchangeEnvironment(preferences)) {
    case Ok(:final value):
      environment = value;
    case Err(:final failure):
      return Err(failure);
  }
  final key = await readKey(environment: environment);
  if (readSession() != session) {
    return const Err(ExchangeOperationStaleFailure());
  }
  return switch (key) {
    Ok(value: final apiKey) => Ok((
      environment: environment,
      epoch: epoch,
      apiKey: apiKey,
    )),
    Err() => const Err(ExchangeCredentialReadFailure()),
  };
}

Future<Result<ExchangeEnvironment, ExchangeFailure>>
readLegacyExchangeEnvironment(Preferences preferences) async =>
    switch (await preferences.fetch()) {
      Err() => const Err(ExchangeAccountUnavailableFailure()),
      Ok(value: SettingsEntity(:final environment))
          when exchangeNetworkAvailable(environment) =>
        Ok(exchangeEnvironmentOf(environment)),
      Ok() => const Err(ExchangeUnsupportedNetworkFailure()),
    };
