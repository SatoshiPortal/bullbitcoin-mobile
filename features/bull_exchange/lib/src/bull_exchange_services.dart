import 'package:exchange/exchange.dart';
import 'package:exchange/setup.dart';
import 'package:preferences/preferences.dart';
import 'package:primitives/primitives.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:webview_flutter/webview_flutter.dart';

/// Opens the Exchange capability with its session, credentials and platform
/// policy. Storage, WebView cookies and the platform belong to this feature;
/// the host supplies only the admitted credential store and the preferences.
abstract final class BullExchangeServices {
  static Exchange open({
    required ExchangeCredentialStorage storage,
    required Preferences preferences,
    ExchangePlatform? platform,
  }) {
    final credentials = ExchangeCredentials.open(storage);
    final basicAuth = ExchangeCredentials.openBasicAuth(storage);
    final activePlatform = platform ?? ExchangePlatform.current;
    // The lifecycle and the capability call each other only after opening.
    late final Exchange exchange;
    final access = ExchangeAccessLifecycle.open(
      apiKeyRepository: credentials,
      readEnvironment: () async => exchangeEnvironmentOf(
        (await preferences.fetch()).fold(
          (value) => value.environment,
          (failure) => throw Exception('Preferences read failed'),
        ),
      ),
      platformAllowed: () =>
          _platformAllowed(activePlatform, preferences: preferences),
      disconnectNotifications: () async => exchange.disconnectNotifications(),
      connectNotifications: (environment, {required reconnect}) async {
        final _ = reconnect
            ? await exchange.reconnectNotifications(environment)
            : await exchange.connectNotifications(environment);
      },
      clearCookies: () async {
        await WebViewCookieManager().clearCookies();
      },
      readPreference: () async => (await SharedPreferences.getInstance()).get(
        ExchangeAccessLifecycle.preferenceKey,
      ),
      writePreference: (value) async => (await SharedPreferences.getInstance())
          .setString(ExchangeAccessLifecycle.preferenceKey, value),
    );
    final regtest = RegtestProfile.fromBuildEnvironment()?.exchange;
    exchange = Exchange.open(
      mainnetEndpoint: Uri.parse(ExchangeDefaults.bbApiUrl),
      testnetEndpoint: Uri.parse(ExchangeDefaults.bbApiTestUrl),
      regtestEndpoint: regtest?.api,
      paymentReturnUrl: Uri.parse(ExchangeDefaults.bbAppUrl),
      regtestPaymentReturnUrl: regtest?.app,
      access: access,
      credentialStorage: storage,
      sessionPreferences: preferences,
      basicAuth: basicAuth,
      regtestBasicAuth: ExchangeCredentials.openRegtestBasicAuth(storage),
      webAuthEndpoints: (
        mainnet: Uri.parse(ExchangeDefaults.bbAuthUrl),
        testnet: Uri.parse(ExchangeDefaults.bbAuthTestUrl),
        regtest: regtest?.accounts,
      ),
      kyc: (
        mainnetUrl: Uri.parse(ExchangeDefaults.bbKycUrl),
        testnetUrl: Uri.parse(ExchangeDefaults.bbKycTestUrl),
        regtestUrl: regtest?.app.resolve('/kyc'),
      ),
      readSession: () => readLegacyExchangeSession(
        preferences: preferences,
        readSession: () => access.session,
        readKey: credentials.readActiveApiKey,
      ),
      notifications: (
        readKey: ({required environment}) =>
            credentials.readActiveApiKey(environment: environment),
      ),
    );
    return exchange;
  }

  /// iOS allows trading only to superusers; an unreadable preference hides it.
  static Future<bool> _platformAllowed(
    ExchangePlatform platform, {
    required Preferences preferences,
  }) async {
    if (ExchangeAvailability.platformAllowed(platform)) return true;
    final isSuperuser = switch (await preferences.fetch()) {
      Ok(:final value) => value.isSuperuser == true,
      Err() => false,
    };
    return ExchangeAvailability.platformAllowed(
      platform,
      isSuperuser: isSuperuser,
    );
  }
}
