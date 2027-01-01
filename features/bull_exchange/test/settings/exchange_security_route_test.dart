import 'package:bull_exchange/bull_exchange.dart';
import 'package:bull_exchange/src/settings/exchange_settings_router.dart';
import 'package:bull_exchange/src/settings/views/security_view.dart';
import 'package:bull_ui/testing.dart';
import 'package:exchange/testing.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart';
import 'package:webview_flutter/webview_flutter.dart';

void main() {
  // Mainnet and Testnet load the web settings: the app's settings navigation
  // test covers their addresses with a fake web view.
  for (final network in [null, NetworkEnv.regtest, NetworkEnv.signet]) {
    testWidgets('security opens no web page for $network', (tester) async {
      final exchange = exchangeForTesting();
      final routes = ExchangeSettingsRouter.routes(
        ExchangeSettingsHost(
          networkOf: (_) => network,
          isSuperuser: (_) => false,
          onOpenRecipients: (_) async {},
          onOpenTransactions: (_) async {},
        ),
        exchange: () => exchange,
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
      );
      final router = GoRouter(
        initialLocation: '/settings/exchange-security',
        routes: [
          GoRoute(
            path: '/settings',
            builder: (_, _) => const SizedBox.shrink(),
            routes: routes,
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        MaterialApp.router(
          routerConfig: router,
          theme: ThemeData(extensions: testBullExtensions),
          localizationsDelegates: ExchangeLocalizations.localizationsDelegates,
          supportedLocales: ExchangeLocalizations.supportedLocales,
        ),
      );
      await tester.pumpAndSettle();

      final screen = tester.widget<ExchangeSecurityView>(
        find.byType(ExchangeSecurityView),
      );
      expect(screen.securityUrl, isNull);
      expect(
        find.text('This feature is unavailable on the selected network.'),
        findsOneWidget,
      );
      expect(find.byType(WebViewWidget), findsNothing);
    });
  }
}
