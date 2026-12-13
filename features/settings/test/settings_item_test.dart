import 'package:primitives/primitives.dart' show BitcoinUnit, NetworkEnv;
import 'package:settings/testing.dart';
import 'package:preferences/preferences.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:mocktail/mocktail.dart';
import 'package:bull_ui/app_theme.dart';
import 'package:wallet_import/wallet_import.dart' show ImportNavigation;
import 'package:post_apocalypse/post_apocalypse.dart'
    show PostApocalypseNavigation;
import 'package:settings/generated/l10n/settings_localizations_en.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

class _Settings extends Mock implements SettingsCubit {}

void main() {
  for (final environment in Environment.values) {
    testWidgets('wallet settings skip unavailable entries on $environment', (
      tester,
    ) async {
      final cubit = _Settings();
      when(() => cubit.state).thenReturn(
        SettingsState(
          storedSettings: SettingsEntity(
            environment: environment,
            bitcoinUnit: BitcoinUnit.sats,
            currencyCode: 'USD',
          ),
        ),
      );
      when(() => cubit.stream).thenAnswer((_) => const Stream.empty());
      when(cubit.checkSpWalletSetup).thenAnswer((_) async {});
      await tester.pumpWidget(
        BlocProvider<SettingsCubit>.value(
          value: cubit,
          child: MaterialApp(
            theme: AppTheme.themeData(AppThemeType.light),
            localizationsDelegates: settingsTestLocalizationsDelegates,
            supportedLocales: SettingsLocalizations.supportedLocales,
            home: const WalletSettingsView(),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      final items = buildSettingsItems(
        localization: SettingsLocalizationsEn(),
        environment: environment.networkEnv,
      );
      var previousY = double.negativeInfinity;
      for (final id in walletSettingsItemOrder) {
        final available = items.where((item) => item.id == id);
        if (available.isNotEmpty) {
          final tile = find.text(available.single.title);
          expect(tile, findsOneWidget);
          final y = tester.getTopLeft(tile).dy;
          expect(y, greaterThan(previousY));
          previousY = y;
        }
      }
    });
  }

  testWidgets('a registry item opens its dedicated route directly', (
    tester,
  ) async {
    final localization = SettingsLocalizationsEn();
    final item = buildSettingsItems(
      environment: NetworkEnv.mainnet,
      localization: localization,
    ).byId(SettingsItemId.importWallet);
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (context, state) => Scaffold(body: item.buildTile(context)),
        ),
        GoRoute(
          name: ImportNavigation.homeName,
          path: ImportNavigation.homePath,
          builder: (context, state) => const Text('Import wallet destination'),
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(
      MaterialApp.router(
        theme: AppTheme.themeData(AppThemeType.light),
        routerConfig: router,
        localizationsDelegates: settingsTestLocalizationsDelegates,
        supportedLocales: SettingsLocalizations.supportedLocales,
      ),
    );

    await tester.tap(find.text(localization.walletSettingsImportWalletTitle));
    await tester.pumpAndSettle();

    expect(find.text('Import wallet destination'), findsOneWidget);
  });

  testWidgets('postApocalypse gates on regtest superuser devMode', (t) async {
    final l = SettingsLocalizationsEn();
    List<SettingsItem> b(bool s, bool d, NetworkEnv? e) => buildSettingsItems(
      localization: l,
      isSuperuser: s,
      isDevModeEnabled: d,
      environment: e,
    );
    bool has(bool s, bool d, NetworkEnv? e) =>
        b(s, d, e).any((i) => i.id == SettingsItemId.postApocalypse);
    final reg = b(true, true, NetworkEnv.regtest);
    final idx = reg.indexWhere((i) => i.id == SettingsItemId.postApocalypse);
    final item = reg[idx];
    expect(idx, reg.indexWhere((i) => i.id == SettingsItemId.bip85) + 1);
    expect(item.title, 'Post Quantum');
    expect(item.icon, Icons.science);
    expect(item.isSuperuser, isTrue);
    expect(has(true, true, NetworkEnv.testnet), isTrue);
    expect(
      [
        for (final e in NetworkEnv.values)
          if (e != NetworkEnv.regtest && e != NetworkEnv.testnet)
            has(true, true, e),
        has(true, true, null),
        has(false, true, NetworkEnv.regtest),
        has(true, false, NetworkEnv.regtest),
        has(false, true, NetworkEnv.testnet),
        has(true, false, NetworkEnv.testnet),
      ].any((v) => v),
      isFalse,
    );
    final r = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (c, _) => Scaffold(body: item.buildTile(c)),
        ),
        GoRoute(
          name: PostApocalypseNavigation.activateName,
          path: PostApocalypseNavigation.activatePath,
          builder: (_, _) => const Text('PA target'),
        ),
      ],
    );
    addTearDown(r.dispose);
    await t.pumpWidget(
      MaterialApp.router(
        theme: AppTheme.themeData(AppThemeType.light),
        routerConfig: r,
        localizationsDelegates: settingsTestLocalizationsDelegates,
        supportedLocales: SettingsLocalizations.supportedLocales,
      ),
    );
    await t.tap(find.text('Post Quantum'));
    await t.pumpAndSettle();
    expect(find.text('PA target'), findsOneWidget);
  });
}
