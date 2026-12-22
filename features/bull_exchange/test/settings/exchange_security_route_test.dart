import 'package:bull_exchange/bull_exchange.dart';
import 'package:bull_exchange/src/settings/exchange_settings_router.dart';
import 'package:bull_exchange/src/settings/views/security_view.dart';
import 'package:bull_ui/bull_ui.dart'
    show BullButton, BullUiLocalizations, bullUiLocalizationsDelegate;
import 'package:bull_ui/testing.dart';
import 'package:exchange/testing.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/button_finder.dart';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart';
import 'package:webview_flutter/webview_flutter.dart';

void main() {
  for (final (network, expected) in <(NetworkEnv?, String?)>[
    (NetworkEnv.mainnet, 'https://accounts.bullbitcoin.com/settings'),
    (NetworkEnv.testnet, 'https://accounts05.bullbitcoin.dev/settings'),
    (null, null),
    (NetworkEnv.regtest, null),
    (NetworkEnv.signet, null),
  ]) {
    testWidgets('security route uses the exact endpoint for $network', (
      tester,
    ) async {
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
          localizationsDelegates: [
            ...ExchangeLocalizations.localizationsDelegates,
            bullUiLocalizationsDelegate,
          ],
          supportedLocales: ExchangeLocalizations.supportedLocales,
        ),
      );
      await tester.pumpAndSettle();

      final screen = tester.widget<ExchangeSecurityView>(
        find.byType(ExchangeSecurityView),
      );
      expect(screen.securityUrl?.toString(), expected);
      final context = tester.element(find.byType(ExchangeSecurityView));
      final button = buttonLabeled(
        BullUiLocalizations.of(context).exchangeSecurityAccessSettingsButton,
      );
      expect(tester.widget<BullButton>(button).disabled, expected == null);
      if (expected == null) {
        await tester.tap(button, warnIfMissed: false);
        await tester.pumpAndSettle();
        expect(find.byType(WebViewWidget), findsNothing);
      }
    });
  }
}
