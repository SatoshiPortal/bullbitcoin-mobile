import 'package:bull_ui/bull_ui.dart' show BullIcons;
import 'package:primitives/primitives.dart' show BitcoinUnit, NetworkEnv;
import 'package:settings/testing.dart';
import 'package:preferences/preferences.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:mocktail/mocktail.dart';
import 'package:bull_ui/app_theme.dart';
import 'package:wallet_import/wallet_import.dart' show ImportNavigation;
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
      for (final id in [
        SettingsItemId.importWallet,
        SettingsItemId.broadcastTransaction,
        SettingsItemId.feeSource,
        SettingsItemId.payjoin,
        SettingsItemId.sp,
        SettingsItemId.swaps,
        SettingsItemId.electrum,
        SettingsItemId.mempool,
      ]) {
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

  test('registry items use BullIcons glyphs', () {
    final items = buildSettingsItems(
      environment: NetworkEnv.mainnet,
      localization: SettingsLocalizationsEn(),
    );
    expect(items.byId(SettingsItemId.appSettings).icon, BullIcons.device);
    expect(items.byId(SettingsItemId.backup).icon, BullIcons.backup);
    expect(
      items.byId(SettingsItemId.walletSettings).hubEntry().icon,
      BullIcons.walletOutlined,
    );
    expect(
      items.byId(SettingsItemId.servicesStatus).icon,
      BullIcons.monitorHeart,
    );
    expect(
      items.byId(SettingsItemId.termsOfService).icon,
      BullIcons.description,
    );
    expect(items.byId(SettingsItemId.sourceCode).icon, BullIcons.code);
    expect(
      items.byId(SettingsItemId.broadcastTransaction).icon,
      BullIcons.broadcast,
    );
    expect(items.byId(SettingsItemId.payjoin).icon, BullIcons.callMerge);
    expect(items.byId(SettingsItemId.mempool).icon, BullIcons.memory);
  });
}
