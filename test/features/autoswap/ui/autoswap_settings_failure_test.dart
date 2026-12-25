import 'dart:async';

import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart' show bullUiLocalizationsDelegate;
import 'package:primitives/primitives.dart';
import 'package:swaps/swaps.dart';
import 'package:swap_feature/testing.dart';
import 'package:swap_pages/swap_pages.dart' show SwapLocalizations;
import 'package:bb_mobile/localizations.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';
import 'package:secrets/testing.dart';

class MockLoadAutoswapSettingsUsecase extends Mock
    implements LoadAutoswapSettingsUsecase {}

class MockSaveAutoswapSettingsUsecase extends Mock
    implements SaveAutoswapSettingsUsecase {}

class MockAutoSwapSettings extends Mock implements AutoSwapSettings {}

void main() {
  late MockLoadAutoswapSettingsUsecase load;
  late MockSaveAutoswapSettingsUsecase save;

  AutoSwapSettingsCubit buildCubit({Stream<bool>? transitions}) =>
      AutoSwapSettingsCubit(
        loadAutoswapSettingsUsecase: load,
        saveAutoswapSettingsUsecase: save,
        environmentTransitions: transitions,
      );

  AutoswapSettingsData form(LiquidNetwork network) {
    final mainnet = network == LiquidNetwork.mainnet;
    final id = mainnet ? 'main-default' : 'test-default';
    SwapWallet wallet(String id, String label) => SwapWallet(
      walletRegistrationForTesting(
        id: id,
        label: label,
        network: mainnet ? BitcoinNetwork.mainnet : BitcoinNetwork.testnet,
      ),
      null,
      false,
    );
    return (
      network: network,
      settings: AutoSwap(showWarning: false, recipientWalletId: id),
      bitcoinUnit: BitcoinUnit.sats,
      bitcoinWallets: [
        wallet(id, mainnet ? 'Main default' : 'Test default'),
        wallet(
          mainnet ? 'main-alternate' : 'test-alternate',
          mainnet ? 'Main alternate' : 'Test alternate',
        ),
      ],
      recipientWalletId: id,
    );
  }

  Widget app(Widget child) => MaterialApp(
    theme: AppTheme.themeData(AppThemeType.light),
    localizationsDelegates: [
      bullUiLocalizationsDelegate,
      SwapLocalizations.delegate,
      ...appLocalizationsDelegates,
    ],
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(body: child),
  );

  setUp(() {
    load = MockLoadAutoswapSettingsUsecase();
    save = MockSaveAutoswapSettingsUsecase();
    when(() => load.execute()).thenAnswer(
      (_) async => const Err(AutoswapSettingsUnavailableFailure('_Exception')),
    );
  });
  setUpAll(() {
    registerFallbackValue(const AutoSwap());
    registerFallbackValue(LiquidNetwork.mainnet);
  });

  testWidgets('the editor rejects fees above ten percent before saving', (
    tester,
  ) async {
    final settings = MockAutoSwapSettings();
    when(() => load.execute())
        .thenAnswer((_) async => Ok(form(LiquidNetwork.mainnet)));
    when(
      () => settings.saveAutoSwap(
        any(),
        network: LiquidNetwork.mainnet,
        canCommit: any(named: 'canCommit'),
      ),
    ).thenAnswer((_) async => const Ok(null));
    final cubit = AutoSwapSettingsCubit(
      loadAutoswapSettingsUsecase: load,
      saveAutoswapSettingsUsecase: SaveAutoswapSettingsUsecase(settings),
    );
    addTearDown(cubit.close);
    await tester.pumpWidget(
      app(
        BlocProvider.value(
          value: cubit..loadSettings(),
          child: const AutoSwapSettingsView(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final fee = find.byType(TextField).last;
    final error = find.text('Maximum fee threshold is 10%');
    await tester.enterText(fee, '11');
    await tester.pump(const Duration(milliseconds: 499));
    expect(error, findsNothing);
    await tester.pump(const Duration(milliseconds: 1));
    expect(error, findsOneWidget);
    verifyZeroInteractions(settings);

    await tester.enterText(fee, '10');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(error, findsNothing);
    verify(
      () => settings.saveAutoSwap(
        any(
          that: isA<AutoSwap>().having((s) => s.feeThresholdPercent, 'fee', 10),
        ),
        network: LiquidNetwork.mainnet,
        canCommit: any(named: 'canCommit'),
      ),
    ).called(1);
  });

  testWidgets('a recipient picker open during a network change cannot save', (
    tester,
  ) async {
    final transitions = StreamController<bool>.broadcast(sync: true);
    addTearDown(transitions.close);
    var network = LiquidNetwork.mainnet;
    when(() => load.execute()).thenAnswer((_) async => Ok(form(network)));
    when(
      () => save.execute(
        any(),
        network: any(named: 'network'),
        canCommit: any(named: 'canCommit'),
      ),
    ).thenAnswer((_) async => const Ok(null));
    final cubit = buildCubit(transitions: transitions.stream);
    addTearDown(cubit.close);
    await tester.pumpWidget(
      app(
        BlocProvider.value(
          value: cubit..loadSettings(),
          child: const AutoSwapSettingsView(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Main default'));
    await tester.pumpAndSettle();
    final stale = find.text('Main alternate');
    expect(stale, findsOneWidget);

    transitions.add(true);
    network = LiquidNetwork.testnet;
    transitions.add(false);
    await tester.pumpAndSettle();
    await tester.tap(stale);
    await tester.pumpAndSettle();

    verifyZeroInteractions(save);
    expect(cubit.state.selectedBitcoinWalletId, 'test-default');
    await tester.tap(find.text('Test default'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Test alternate'));
    await tester.pumpAndSettle();
    final picked =
        verify(
              () => save.execute(
                captureAny(),
                network: LiquidNetwork.testnet,
                canCommit: any(named: 'canCommit'),
              ),
            ).captured.single
            as AutoSwap;
    expect(picked.recipientWalletId, 'test-alternate');
  });

  for (final pendingDebounce in [false, true]) {
    testWidgets(
      'system Back flushes ${pendingDebounce ? 'a debounced edit' : 'an active save'}',
      (tester) async {
        when(() => load.execute())
            .thenAnswer((_) async => Ok(form(LiquidNetwork.mainnet)));
        final started = Completer<bool Function()>();
        final settle = Completer<Result<void, AutoswapFailure>>();
        when(
          () => save.execute(
            any(),
            network: LiquidNetwork.mainnet,
            canCommit: any(named: 'canCommit'),
          ),
        ).thenAnswer((invocation) {
          started.complete(
            invocation.namedArguments[#canCommit] as bool Function(),
          );
          return settle.future;
        });
        final cubit = buildCubit();
        final router = GoRouter(
          initialLocation: '/editor',
          routes: [
            GoRoute(
              path: '/',
              builder: (_, _) => const Scaffold(body: Text('Settings home')),
              routes: [
                GoRoute(
                  path: 'editor',
                  builder: (_, _) => BlocProvider.value(
                    value: cubit..loadSettings(),
                    child: const AutoSwapSettingsView(),
                  ),
                ),
              ],
            ),
          ],
        );
        addTearDown(router.dispose);
        addTearDown(cubit.close);
        await tester.pumpWidget(
          MaterialApp.router(
            theme: AppTheme.themeData(AppThemeType.light),
            localizationsDelegates: [
              bullUiLocalizationsDelegate,
              SwapLocalizations.delegate,
              ...appLocalizationsDelegates,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            routerConfig: router,
          ),
        );
        await tester.pumpAndSettle();
        try {
          if (pendingDebounce) {
            await tester.enterText(find.byType(TextField).last, '4');
            await tester.pump();
            expect(started.isCompleted, isFalse);
          } else {
            await tester.tap(find.text('Main default'));
            await tester.pumpAndSettle();
            await tester.tap(find.text('Main alternate'));
            await tester.pumpAndSettle();
            expect(started.isCompleted, isTrue);
          }
          await tester.binding.handlePopRoute();
          await tester.pump();
          expect(started.isCompleted, isTrue);
          final canCommit = await started.future;
          expect(canCommit(), isTrue);
          expect(find.byType(AutoSwapSettingsView), findsOneWidget);
        } finally {
          settle.complete(const Ok(null));
          await tester.pumpAndSettle();
        }
        await tester.pumpAndSettle();
        expect(find.text('Settings home'), findsOneWidget);
        expect(cubit.state.successfullySaved, isTrue);
        expect(
          cubit.state.settings?.feeThresholdPercent,
          pendingDebounce ? 4 : 3,
        );
      },
    );
  }

  testWidgets('renders a shared failure on the settings screen', (
    tester,
  ) async {
    await tester.pumpWidget(
      app(
        BlocProvider(
          create: (_) => buildCubit()..loadSettings(),
          child: const AutoSwapSettingsView(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Failed to load auto swap settings'), findsOneWidget);
  });

  testWidgets('renders a shared failure in the settings bottom sheet', (
    tester,
  ) async {
    final cubit = buildCubit();
    addTearDown(cubit.close);
    await cubit.loadSettings();

    await tester.pumpWidget(
      app(
        BlocProvider.value(
          value: cubit,
          child: const AutoSwapSettingsContent(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Failed to load auto swap settings'), findsOneWidget);
  });
}
