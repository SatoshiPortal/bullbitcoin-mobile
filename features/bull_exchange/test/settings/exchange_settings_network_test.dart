import 'package:bull_exchange/bull_exchange.dart';
import 'package:bull_exchange/src/settings/exchange_settings_router.dart';
import 'package:bull_ui/bull_ui.dart' show BullButton, BullSwitch;
import 'package:bull_ui/testing.dart';
import 'package:exchange/exchange.dart';
import 'package:exchange/setup.dart';
import 'package:exchange/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:preferences/preferences.dart';
import 'package:primitives/primitives.dart';

class _Credentials extends Mock implements ExchangeCredentials {}

void main() {
  for (final path in [
    '/settings/exchange-access',
    '/settings/exchange-settings',
  ]) {
    testWidgets('Regtest deep link $path exposes no actions', (tester) async {
      NetworkCapabilities.regtestExchange = false;
      addTearDown(() => NetworkCapabilities.regtestExchange = null);
      final credentials = _Credentials();
      final access = ExchangeAccessLifecycle.open(
        apiKeyRepository: credentials,
        readEnvironment: () async => exchangeEnvironmentOf(Environment.regtest),
        platformAllowed: () async => true,
        disconnectNotifications: () async {},
        clearCookies: () async {},
        readPreference: () async => null,
        writePreference: (_) async => true,
      );
      expect(await access.resolve(), isA<Err<void, ExchangeFailure>>());
      expect(access.current, isA<ExchangeAccessUnreadable>());
      final exchange = exchangeForTesting(access: access);
      var openings = 0;
      final router = GoRouter(
        initialLocation: path,
        routes: [
          GoRoute(
            path: '/settings',
            builder: (_, _) => const SizedBox.shrink(),
            routes: ExchangeSettingsRouter.routes(
              ExchangeSettingsHost(
                networkOf: (_) => NetworkEnv.regtest,
                isSuperuser: (_) => true,
                onOpenRecipients: (_) => fail('Trade is unavailable'),
                onOpenTransactions: (_) => fail('Trade is unavailable'),
              ),
              exchange: () {
                openings++;
                return exchange;
              },
              preferences: () => throw StateError('Unexpected preferences'),
              homePath: '/wallet',
              payoutFields: (
                validate: (_, _) async => null,
                buildField: ({
                  required type,
                  required value,
                  required label,
                  required hint,
                  required enabled,
                  required onChanged,
                  required onValidationChanged,
                }) => const SizedBox.shrink(),
              ),
            ),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        MaterialApp.router(
          routerConfig: router,
          theme: ThemeData(extensions: testBullExtensions),
          locale: const Locale('en'),
          localizationsDelegates: ExchangeLocalizations.localizationsDelegates,
          supportedLocales: ExchangeLocalizations.supportedLocales,
        ),
      );
      await tester.pumpAndSettle();
      verifyNever(
        () =>
            credentials.deleteApiKey(environment: ExchangeEnvironment.testnet),
      );
      verifyNever(
        () =>
            credentials.deleteApiKey(environment: ExchangeEnvironment.mainnet),
      );
      expect(find.text('Reset exchange access'), findsNothing);
      expect(find.byType(BullButton), findsNothing);
      expect(
        tester.widget<BullSwitch>(find.byType(BullSwitch)).onChanged,
        isNull,
      );
      expect(find.text('Trading is unavailable.'), findsOneWidget);
      expect(openings, 0);
    });
  }
}
