import 'package:bull_logs/bull_logs.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('publishes the route through the feature facade', () {
    const facade = LogsFeature();

    expect(facade.route.name, 'logs');
    expect(facade.route.path, 'logs');
  });

  testWidgets('publishes a localized Settings entry that opens Logs', (
    tester,
  ) async {
    const feature = LogsFeature();
    final route = feature.route;
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (context, _) {
            final entry = LogsFeature.settingsEntry(context);
            return Scaffold(
              body: TextButton(
                onPressed: entry.onOpen,
                child: Text(entry.label),
              ),
            );
          },
          routes: [
            GoRoute(
              name: route.name,
              path: route.path,
              builder: (_, _) => const Text('Logs destination'),
            ),
          ],
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      MaterialApp.router(
        routerConfig: router,
        locale: const Locale('fr'),
        supportedLocales: const [Locale('fr')],
        localizationsDelegates: [
          LogsLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
      ),
    );
    await tester.pumpAndSettle();
    final label = (await LogsLocalizations.delegate.load(const Locale('fr')))
        .logSettingsLogsTitle;
    expect(find.text(label), findsOneWidget);
    await tester.tap(find.text(label));
    await tester.pumpAndSettle();
    expect(find.text('Logs destination'), findsOneWidget);
  });

  test('registers a resolvable runtime facade', () async {
    final locator = GetIt.asNewInstance();
    addTearDown(locator.reset);

    const LogsFeature().setup(locator);

    expect(locator<LogsFacade>(), isA<LogsFacade>());
  });

  test('loads package translations and falls back to the template', () async {
    final french = await LogsLocalizations.delegate.load(const Locale('fr'));
    final unsupported = await LogsLocalizations.delegate.load(
      const Locale('en', 'GB'),
    );

    expect(french.logsShareOptionShare, isNotEmpty);
    expect(unsupported.logsShareOptionShare, 'Share');
  });
}
