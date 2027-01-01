import 'package:exchange/exchange.dart' show Exchange, ExchangeBasicAuthHeader;
import 'package:preferences/preferences.dart';
import 'package:settings/src/data/recoverbull_settings_adapter.dart';
import 'package:bull_recoverbull/bull_recoverbull.dart';
import 'package:bull_tor/tor.dart';
import 'package:get_it/get_it.dart';
import 'package:meta/meta.dart' show visibleForTesting;
import 'package:primitives/primitives.dart';

/// Registers the one RecoverBull settings adapter for every network.
///
/// Network only selects the server and transport at each call; no storage
/// path, database family or server is captured here.
final class SettingsRecoverBullBindings {
  static Future<void> setup(
    GetIt locator, {
    @visibleForTesting RegtestProfile? Function()? regtestProfileResolver,
  }) async {
    final adapter = RecoverBullSettingsAdapter(
      locator<Preferences>(),
      locator<RecoverBullPreferences>(),
      locator<Tor>().embedded,
      locator<Tor>(),
      regtestLogin: () async =>
          (await locator<Exchange>().readRegtestBasicAuth()).fold(
            (values) => Ok(values.authorizationHeader),
            (_) => const Err(VaultStorageFailure()),
          ),
      regtestProfileResolver: regtestProfileResolver,
    );
    locator.registerSingleton<RecoverBullRoutePort>(
      adapter,
      dispose: (_) => adapter.close(),
    );
    locator.registerSingleton<RecoverBullEnvironmentPort>(adapter);
    locator.registerSingleton<RecoverBullPermissionPort>(adapter);
  }
}
