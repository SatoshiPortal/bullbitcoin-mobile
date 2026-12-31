import 'dart:io';

import 'package:bull_ui/app_theme.dart';
import 'package:settings/testing.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:preferences/preferences.dart';
import 'package:primitives/primitives.dart' show BitcoinUnit;

class _Settings extends Mock implements SettingsCubit {}

void main() {
  setUpAll(() async {
    await (FontLoader(
      'MaterialIcons',
    )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
    await (FontLoader('Golos Text')..addFont(
          Future.value(
            ByteData.sublistView(
              await File('../../assets/fonts/GolosText.ttf').readAsBytes(),
            ),
          ),
        ))
        .load();
  });

  for (final theme in [AppThemeType.light, AppThemeType.dark]) {
    testWidgets('developer mode warning in ${theme.name}', (tester) async {
      final settings = _Settings();
      when(() => settings.state).thenReturn(_flags(experimental: false));
      when(() => settings.stream).thenAnswer((_) => const Stream.empty());
      when(() => settings.toggleDevMode(true)).thenAnswer((_) async {});
      final loc = await _pump(
        tester,
        theme,
        const Scaffold(body: Center(child: DevModeSwitch())),
        wrap: (child) =>
            BlocProvider<SettingsCubit>.value(value: settings, child: child),
      );
      final toggle = find.byType(Switch);
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      final sheet = find.byType(BullBottomSheet);
      expect(sheet, findsOneWidget);
      expect(
        find.text(loc.appSettingsDevModeTitle.toUpperCase()),
        findsOneWidget,
      );
      verifyNever(() => settings.toggleDevMode(true));

      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      expect(sheet, findsNothing);
      verifyNever(() => settings.toggleDevMode(true));

      await tester.tap(toggle);
      await tester.pumpAndSettle();
      await tester.tap(
        find.text(loc.settingsDevModeUnderstandButton.toUpperCase()),
      );
      await tester.pumpAndSettle();
      expect(sheet, findsNothing);
      verify(() => settings.toggleDevMode(true)).called(1);
    });
  }

  testWidgets('turning off experimental features waits for confirmation', (
    tester,
  ) async {
    final settings = _Settings();
    when(() => settings.state).thenReturn(_flags(experimental: true));
    when(() => settings.stream).thenAnswer((_) => const Stream.empty());
    when(() => settings.toggleDevMode(false)).thenAnswer((_) async {});
    final loc = await _pump(
      tester,
      AppThemeType.light,
      const Scaffold(body: Center(child: DevModeSwitch())),
      wrap: (child) =>
          BlocProvider<SettingsCubit>.value(value: settings, child: child),
    );
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(
      find.text(loc.settingsExperimentalOffTitle.toUpperCase()),
      findsOneWidget,
    );
    expect(find.text(loc.settingsExperimentalOffMessage), findsOneWidget);
    await tester.tap(find.text(loc.errorReportingCancelButton.toUpperCase()));
    await tester.pumpAndSettle();
    verifyNever(() => settings.toggleDevMode(false));
    expect(tester.widget<Switch>(find.byType(Switch)).value, isTrue);

    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    await tester.tap(find.text(loc.settingsExperimentalTurnOff.toUpperCase()));
    await tester.pumpAndSettle();
    verify(() => settings.toggleDevMode(false)).called(1);
  });
}

SettingsState _flags({required bool experimental}) => SettingsState(
  storedSettings: SettingsEntity(
    environment: Environment.testnet,
    bitcoinUnit: BitcoinUnit.sats,
    currencyCode: 'USD',
    isSuperuser: true,
    isDevModeEnabled: experimental,
  ),
);

Future<SettingsLocalizations> _pump(
  WidgetTester tester,
  AppThemeType theme,
  Widget screen, {
  Widget Function(Widget)? wrap,
}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final router = GoRouter(
    routes: [GoRoute(path: '/', builder: (_, _) => screen)],
  );
  addTearDown(router.dispose);
  final app = MaterialApp.router(
    debugShowCheckedModeBanner: false,
    theme: AppTheme.themeData(theme),
    localizationsDelegates: const [
      bullUiLocalizationsDelegate,
      ...settingsTestLocalizationsDelegates,
    ],
    supportedLocales: SettingsLocalizations.supportedLocales,
    routerConfig: router,
  );
  await tester.pumpWidget(wrap?.call(app) ?? app);
  await tester.pumpAndSettle();
  return SettingsLocalizations.of(tester.element(find.byType(Scaffold)));
}
