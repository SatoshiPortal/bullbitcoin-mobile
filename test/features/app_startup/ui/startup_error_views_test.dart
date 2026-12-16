import 'package:startup/setup.dart' show StartupLocalizations;
import 'package:startup/startup.dart';
import 'package:bull_ui/app_theme.dart';
import 'package:bb_mobile/localizations.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  setUpAll(() async {
    await (FontLoader(
      'MaterialIcons',
    )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
    await (FontLoader(
      'Golos Text',
    )..addFont(rootBundle.load('assets/fonts/GolosText.ttf'))).load();
  });

  for (final theme in [AppThemeType.light, AppThemeType.dark]) {
    testWidgets('unknown route uses the localized error in ${theme.name}', (
      tester,
    ) async {
      _setDisplay(tester);
      final router = GoRouter(
        initialLocation: '/missing',
        routes: [
          GoRoute(path: '/', builder: (_, _) => const SizedBox.shrink()),
        ],
        errorBuilder: (_, _) => const RouteErrorView(),
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        MaterialApp.router(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.themeData(theme),
          localizationsDelegates: const [
            StartupLocalizations.delegate,
            ...appLocalizationsDelegates,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          routerConfig: router,
        ),
      );
      await tester.pumpAndSettle();
      final route = find.byType(RouteErrorView);
      expect(find.byType(BullScaffold), findsOneWidget);
      final loc = StartupLocalizations.of(tester.element(route));
      expect(find.text(loc.coreScreensPageNotFound), findsOneWidget);
      expect(find.byType(BullButton), findsNothing);
    });
  }
}

void _setDisplay(WidgetTester tester) {
  tester.platformDispatcher.localeTestValue = const Locale('en', 'US');
  addTearDown(tester.platformDispatcher.clearLocaleTestValue);
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}
