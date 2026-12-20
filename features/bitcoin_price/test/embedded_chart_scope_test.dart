import 'dart:async';

import 'package:bitcoin_price/bitcoin_price.dart';
import 'package:bull_pricer/bull_pricer.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:preferences/preferences.dart';
import 'package:primitives/primitives.dart';

class _Preferences extends Mock
    implements
        ActiveEnvironmentReader,
        AmountDisplayPreferencesReader,
        RuntimeDisplayPreferencesReader {}

/// A home tab that reports whether the shared chart is open and, like the
/// app's homes, mounts the chart in its own route while it is.
class _Home extends StatelessWidget {
  final String name;

  /// Wallet Home never pops: its page answers system back itself.
  final bool blocksBack;

  const _Home(this.name, {this.blocksBack = false});

  @override
  Widget build(BuildContext context) {
    final open = BitcoinPriceFeature.watchChartVisible(context);
    return PopScope(
      canPop: !blocksBack,
      child: Scaffold(
        body: Column(
          children: [
            Text('$name chart ${open ? 'open' : 'closed'}'),
            TextButton(
              onPressed: () => BitcoinPriceFeature.showChart(context),
              child: const Text('Show chart'),
            ),
            if (open) const Expanded(child: PriceChartWidget()),
          ],
        ),
      ),
    );
  }
}

void main() {
  late GoRouter router;

  Future<void> pumpHomes(WidgetTester tester) async {
    final preferences = _Preferences();
    when(preferences.readActiveEnvironment)
        .thenAnswer((_) async => const Ok(Environment.mainnet));
    when(preferences.readCurrency).thenAnswer((_) async => const Ok('CAD'));
    when(() => preferences.currencyChangeStream)
        .thenAnswer((_) => const Stream.empty());
    when(preferences.watchDisplayPreferences)
        .thenAnswer((_) => const Stream.empty());
    final feature = BitcoinPriceFeature.mount(
      environment: preferences,
      amountDisplay: preferences,
      display: preferences,
      getIndexPrice: ({required network, required currency}) async =>
          const Err(PricerNetworkFailure()),
      getPriceHistory: ({required network, required currency}) async =>
          const Err(PricerNetworkFailure()),
    );
    router = GoRouter(
      initialLocation: '/wallet',
      routes: [
        ShellRoute(
          builder: (context, state, child) =>
              feature.provideEmbeddedChart(child: child),
          routes: [
            GoRoute(
              path: '/wallet',
              builder: (_, _) => const _Home('Wallet', blocksBack: true),
            ),
            GoRoute(
              path: '/exchange',
              builder: (_, _) => const _Home('Exchange'),
            ),
          ],
        ),
        GoRoute(
          path: '/settings',
          builder: (_, _) => const Scaffold(body: Text('Settings')),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      feature.providePrices(
        child: MaterialApp.router(
          routerConfig: router,
          theme: ThemeData(extensions: testBullExtensions),
          localizationsDelegates:
              BitcoinPriceLocalizations.localizationsDelegates,
          supportedLocales: BitcoinPriceLocalizations.supportedLocales,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> showChart(WidgetTester tester) async {
    await tester.tap(find.text('Show chart'));
    await tester.pumpAndSettle();
  }

  testWidgets('the chart stays open while its home is shown', (tester) async {
    await pumpHomes(tester);

    await showChart(tester);
    await tester.pumpAndSettle();

    expect(find.text('Wallet chart open'), findsOneWidget);
  });

  testWidgets('switching to the other home closes the chart', (tester) async {
    await pumpHomes(tester);
    await showChart(tester);

    router.go('/exchange');
    await tester.pumpAndSettle();
    expect(find.text('Exchange chart closed'), findsOneWidget);

    await showChart(tester);
    router.go('/wallet');
    await tester.pumpAndSettle();
    expect(find.text('Wallet chart closed'), findsOneWidget);
  });

  testWidgets('opening another screen closes the chart', (tester) async {
    await pumpHomes(tester);
    await showChart(tester);

    unawaited(router.push<void>('/settings'));
    await tester.pumpAndSettle();
    expect(find.text('Settings'), findsOneWidget);

    router.pop();
    await tester.pumpAndSettle();
    expect(find.text('Wallet chart closed'), findsOneWidget);
  });

  testWidgets('pushing the other home inside the shell closes the chart', (
    tester,
  ) async {
    await pumpHomes(tester);
    await showChart(tester);

    unawaited(router.push<void>('/exchange'));
    await tester.pumpAndSettle();
    expect(find.text('Exchange chart closed'), findsOneWidget);
  });

  testWidgets('system back closes the chart and stays on Wallet Home', (
    tester,
  ) async {
    await pumpHomes(tester);
    await showChart(tester);
    expect(find.text('Wallet chart open'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Wallet chart closed'), findsOneWidget);
  });

  testWidgets('on a pushed home, back closes the chart before leaving', (
    tester,
  ) async {
    await pumpHomes(tester);
    unawaited(router.push<void>('/exchange'));
    await tester.pumpAndSettle();
    await showChart(tester);
    expect(find.text('Exchange chart open'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Exchange chart closed'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Wallet chart closed'), findsOneWidget);
  });
}
