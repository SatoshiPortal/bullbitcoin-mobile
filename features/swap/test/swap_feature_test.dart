import 'package:bull_ui/bull_ui.dart' show bullUiLocalizationsDelegates;
import 'package:bull_ui/testing.dart';
import 'package:bull_ui/bull_ui.dart' show BullSwitch;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:preferences/preferences.dart'
    show
        Preferences,
        PreferencesReadFailure,
        PreferencesFailure,
        SettingsEntity;
import 'package:primitives/primitives.dart';
import 'package:swap_feature/swap_feature.dart';
import 'package:swap_feature/src/swap_feature.dart' show swapSettingsRoute;
import 'package:swap_feature/src/presentation/swap_settings_failure_l10n.dart';
import 'package:swap_feature/testing.dart'
    show
        AutoSwapSettingsCubit,
        LoadAutoswapSettingsUsecase,
        SaveAutoswapSettingsUsecase;
import 'package:swaps/swaps.dart';
import 'package:swap_pages/swap_pages.dart' show SwapLocalizations;

class _MockSwapRouting extends Mock implements SwapRouting {}

class _MockSwapServerSettings extends Mock implements SwapServerSettings {}

class _MockBoltzSwaps extends Mock implements BoltzSwaps {}

class _UnreadablePreferences extends Fake implements Preferences {
  @override
  Future<Result<SettingsEntity, PreferencesFailure>> fetch() async =>
      const Err(PreferencesReadFailure());
}

class _DefaultZeroConf implements ZeroConfPolicySettings {
  @override
  Future<Result<ZeroConfPolicy, SwapsFailure>> readZeroConf({
    required NetworkEnv environment,
  }) async => const Ok(ZeroConfPolicy());

  @override
  Future<Result<void, SwapsFailure>> saveZeroConf(
    ZeroConfPolicy policy, {
    required NetworkEnv environment,
  }) async => const Ok(null);
}

class _MockLoadAutoSwapSettings extends Mock
    implements LoadAutoswapSettingsUsecase {}

class _MockSaveAutoSwapSettings extends Mock
    implements SaveAutoswapSettingsUsecase {}

// BullTopBar renders its title in uppercase.
Finder _barTitle(String text) => find.text(text.toUpperCase());

void main() {
  setUpAll(() => registerFallbackValue(const AutoSwap()));

  test('resolves existing locale variants and falls back to English', () {
    expect(SwapNavigation.settingsTitle('es_MX'), 'Intercambios');
    expect(SwapNavigation.settingsTitle('xx'), 'Swaps');
  });

  testWidgets('keeps the specific server error labels', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Column(
            children: [
              Text(const SwapsBusyFailure().toTranslated(context)),
              Text(
                const SwapsUnsupportedNetworkFailure().toTranslated(context),
              ),
            ],
          ),
        ),
      ),
    );
    expect(
      find.text('Finish your ongoing swaps before changing the swap server.'),
      findsOneWidget,
    );
    expect(
      find.text('This feature is unavailable on the selected network.'),
      findsOneWidget,
    );
  });

  testWidgets(
    'opens the existing settings route and stores the chosen provider',
    (tester) async {
      final routing = _MockSwapRouting();
      final servers = _MockSwapServerSettings();
      when(servers.readServer).thenAnswer(
        (_) async => const Ok((
          server: SwapServer.mainnetDefault,
          environment: NetworkEnv.mainnet,
        )),
      );
      when(
        routing.readRouteSettings,
      ).thenAnswer((_) async => const Ok((override: SwapRouteOverride.boltz)));
      when(() => routing.setRouteOverride(SwapRouteOverride.exchange))
          .thenAnswer((_) async => const Ok(null));
      final load = _MockLoadAutoSwapSettings();
      when(load.execute).thenAnswer(
        (_) async => const Err(AutoswapSettingsUnavailableFailure()),
      );

      final settings = swapSettingsRoute(
        routing,
        servers,
        _MockBoltzSwaps(),
        zeroConf: _DefaultZeroConf(),
        preferences: _UnreadablePreferences(),
        createAutoSwapSettings: () => AutoSwapSettingsCubit(
          loadAutoswapSettingsUsecase: load,
          saveAutoswapSettingsUsecase: _MockSaveAutoSwapSettings(),
        )..loadSettings(),
      );
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (context, _) => Scaffold(
              body: TextButton(
                onPressed: () => SwapNavigation.openSettings(context),
                child: const Text('Open settings'),
              ),
            ),
          ),
          settings,
          GoRoute(
            name: 'swapRestore',
            path: '/settings/swap-restore',
            builder: (_, _) => const Scaffold(body: Text('Recovery route')),
          ),
        ],
      );
      addTearDown(router.dispose);
      final semantics = tester.ensureSemantics();

      try {
        await tester.pumpWidget(
          MaterialApp.router(
            localizationsDelegates: const [
              SwapLocalizations.delegate,
              ...bullUiLocalizationsDelegates,
            ],
            theme: ThemeData(extensions: testBullExtensions),
            routerConfig: router,
          ),
        );
        verifyZeroInteractions(routing);
        await tester.tap(find.text('Open settings'));
        await tester.pumpAndSettle();

        expect(router.namedLocation('swapSettings'), '/swap-settings');
        expect(_barTitle('Swaps'), findsOneWidget);
        expect(find.bySemanticsLabel('Fallback swap provider'), findsNothing);
        expect(find.text('Trusted provider'), findsNothing);
        await tester.tap(find.text('Swap provider'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Trusted provider'));
        await tester.pumpAndSettle();
        verify(() => routing.setRouteOverride(SwapRouteOverride.exchange))
            .called(1);
        expect(find.text('Trusted provider'), findsOneWidget);
        expect(find.text('Failed to load auto swap settings'), findsOneWidget);
        expect(find.text('Auto swap settings'), findsNothing);
        final recover = find.text('Recover a swap');
        await tester.ensureVisible(recover);
        await tester.tap(recover);
        await tester.pumpAndSettle();
        expect(find.text('Recovery route'), findsOneWidget);
      } finally {
        semantics.dispose();
      }
    },
  );

  testWidgets('auto swap switch persists the setting and gates the editor', (
    tester,
  ) async {
    final routing = _MockSwapRouting();
    final servers = _MockSwapServerSettings();
    when(servers.readServer).thenAnswer(
      (_) async => const Ok((
        server: SwapServer.mainnetDefault,
        environment: NetworkEnv.mainnet,
      )),
    );
    when(routing.readRouteSettings)
        .thenAnswer((_) async => const Ok((override: SwapRouteOverride.boltz)));
    final load = _MockLoadAutoSwapSettings();
    const initial = AutoSwap(
      enabled: false,
      recipientWalletId: 'destination',
      balanceThresholdSats: 50000,
      triggerBalanceSats: 150000,
      feeThresholdPercent: 1.5,
    );
    when(load.execute).thenAnswer(
      (_) async => const Ok((
        network: LiquidNetwork.mainnet,
        settings: initial,
        bitcoinUnit: BitcoinUnit.sats,
        bitcoinWallets: [],
        recipientWalletId: 'destination',
      )),
    );
    final save = _MockSaveAutoSwapSettings();
    when(
      () => save.execute(
        any(),
        network: LiquidNetwork.mainnet,
        canCommit: any(named: 'canCommit'),
      ),
    ).thenAnswer((_) async => const Ok(null));
    final router = GoRouter(
      initialLocation: '/swap-settings',
      routes: [
        swapSettingsRoute(
          routing,
          servers,
          _MockBoltzSwaps(),
          zeroConf: _DefaultZeroConf(),
          preferences: _UnreadablePreferences(),
          createAutoSwapSettings: () => AutoSwapSettingsCubit(
            loadAutoswapSettingsUsecase: load,
            saveAutoswapSettingsUsecase: save,
          )..loadSettings(),
        ),
        GoRoute(
          name: 'autoswapSettings',
          path: '/settings/autoswap-settings',
          builder: (_, _) => const Scaffold(body: Text('Auto swap editor')),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      MaterialApp.router(
        localizationsDelegates: const [
          SwapLocalizations.delegate,
          ...bullUiLocalizationsDelegates,
        ],
        theme: ThemeData(extensions: testBullExtensions),
        routerConfig: router,
      ),
    );
    await tester.pumpAndSettle();

    final toggle = find.byWidgetPredicate(
      (widget) => widget is BullSwitch && widget.semanticLabel == 'Auto swap',
    );
    final edit = find.text('Auto swap settings');
    expect(edit, findsNothing);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(edit, findsOneWidget);
    expect(find.textContaining('1.5%'), findsOneWidget);
    await tester.tap(edit);
    await tester.pumpAndSettle();
    expect(find.text('Auto swap editor'), findsOneWidget);
    final saved =
        verify(
              () => save.execute(
                captureAny(),
                network: LiquidNetwork.mainnet,
                canCommit: any(named: 'canCommit'),
              ),
            ).captured.single
            as AutoSwap;
    expect(saved, initial.copyWith(enabled: true, showWarning: false));
  });
}
