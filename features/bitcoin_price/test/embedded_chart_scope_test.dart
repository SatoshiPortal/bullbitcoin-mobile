import 'dart:async';

import 'package:bitcoin_price/bitcoin_price.dart';
import 'package:bull_pricer/bull_pricer.dart';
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

/// A home tab that reports whether the shared chart is open.
class _Home extends StatelessWidget {
  final String name;

  const _Home(this.name);

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Column(
      children: [
        Text(
          '$name chart '
          '${BitcoinPriceFeature.watchChartVisible(context) ? 'open' : 'closed'}',
        ),
        TextButton(
          onPressed: () => BitcoinPriceFeature.showChart(context),
          child: const Text('Show chart'),
        ),
      ],
    ),
  );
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
            GoRoute(path: '/wallet', builder: (_, _) => const _Home('Wallet')),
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
      feature.providePrices(child: MaterialApp.router(routerConfig: router)),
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

  testWidgets('going back from a pushed home closes its chart', (tester) async {
    await pumpHomes(tester);
    unawaited(router.push<void>('/exchange'));
    await tester.pumpAndSettle();
    await showChart(tester);
    expect(find.text('Exchange chart open'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Wallet chart closed'), findsOneWidget);

    unawaited(router.push<void>('/exchange'));
    await tester.pumpAndSettle();
    expect(find.text('Exchange chart closed'), findsOneWidget);
  });
}
