import 'dart:async';

import 'package:bb_mobile/localizations.dart';
import 'package:bb_mobile/locator.dart';
import 'package:bb_mobile/overview_router.dart';
import 'package:bb_mobile/post_apocalypse_move_in.dart';
import 'package:bitcoin_price/testing.dart';
import 'package:bull_quick_actions/bull_quick_actions.dart';
import 'package:bull_quick_actions/setup.dart';
import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart'
    show BullShimmerLine, bullUiLocalizationsDelegate;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:overview/overview.dart';
import 'package:overview/routes.dart';
import 'package:post_apocalypse/post_apocalypse.dart';
import 'package:preferences/preferences.dart';
import 'package:primitives/primitives.dart';
import 'package:receive/receive.dart';
import 'package:secrets/secrets.dart';
import 'package:secrets/testing.dart';
import 'package:send/send.dart' show Consolidation;
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:swap_feature/testing.dart';
import 'package:sync/sync.dart' show WalletKey;

import 'features/overview/support/overview_home_harness.dart';

class _Consolidation extends Mock implements Consolidation {}

class _MockTransferBloc extends Mock implements TransferBloc {}

class _FakeReceive extends Fake implements Receive {}

class _QaStorage extends Fake implements QuickActionsStorage {
  @override
  Future<String?> read(String key) async => null;
}

class _Env extends Fake implements ActiveEnvironmentReader {
  @override
  Future<Result<Environment, PreferencesFailure>>
  readActiveEnvironment() async => const Ok(Environment.regtest);
}

class _Inv extends Fake implements WalletInventory {
  Result<WalletSelection, SecretFailure> res = Ok(
    walletSelectionForTesting(const []),
  );
  @override
  Future<Result<WalletSelection, SecretFailure>> walletsForNetwork(
    Network _,
  ) async => res;
}

class _FakePa extends Fake implements PostApocalypse {
  @override
  final ValueNotifier<bool> activated = ValueNotifier<bool>(false);
  @override
  final ValueNotifier<int?> balanceSat = ValueNotifier<int?>(null);
  @override
  void rememberBalance(int? value) =>
      balanceSat.value = activated.value ? value : null;
  @override
  Future<Result<Never, PostApocalypseFailure>> syncedWallet() async =>
      const Err(PostApocalypseNoDefaultWallet());
  void dispose() {
    activated.dispose();
    balanceSat.dispose();
  }
}

void main() {
  setUpAll(() => registerFallbackValue(const TransferStarted()));

  testWidgets(
    'hasDefaultBitcoinWallet, Home Receive routing, and move-in MAX transfer',
    (tester) async {
      final prev = SharedPreferencesAsyncPlatform.instance;
      SharedPreferencesAsyncPlatform.instance =
          InMemorySharedPreferencesAsync.empty();
      addTearDown(() => SharedPreferencesAsyncPlatform.instance = prev);
      final home = OverviewHomeHarness();
      home.source.publish(
        snapshot(.ready, [homeWallet('btc', isDefault: true)]),
      );
      home.amountPreferences.publish((
        bitcoinUnit: .sats,
        currencyCode: 'CAD',
        hideAmounts: false,
      ));
      final qa = QuickActionsFeature.mount(
        storage: _QaStorage(),
        warning: (_) {},
        isIOS: false,
        exchangeVisible: () => Stream.value(false),
        exchangeEntry: () => const Stream.empty(),
        exchangeOffered: () => const Stream.empty(),
      );
      final pa = _FakePa();
      final env = _Env();
      final dr = PostApocalypseDefaultReceive(activeEnvironment: env);
      final inv = _Inv();
      final events = <TransferEvent>[];
      final bloc = _MockTransferBloc();
      final loadArk = LoadInternalArkTransferUsecase(() => null);
      final ark = InternalArkTransferCubit(
        loadArk,
        ReviewInternalArkTransferUsecase(loadArk, _FakeReceive()),
      );
      when(() => bloc.state).thenReturn(const TransferState(isStarting: false));
      when(() => bloc.stream).thenAnswer((_) => const Stream.empty());
      when(() => bloc.add(any())).thenAnswer(
        (i) => events.add(i.positionalArguments.first as TransferEvent),
      );
      when(() => bloc.close()).thenAnswer((_) async {});
      addTearDown(() {
        qa.close();
        pa.dispose();
        dr.dispose();
      });
      locator.pushNewScope();
      addTearDown(() async => locator.popScope());
      locator
        ..registerSingleton<OverviewHomeController>(home.controller)
        ..registerSingleton<PostApocalypse>(pa)
        ..registerSingleton<PostApocalypseDefaultReceive>(dr);

      final router = GoRouter(
        initialLocation: WalletRoute.walletHome.path,
        routes: [
          ShellRoute(
            builder: (_, _, child) => Scaffold(body: child),
            routes: [
              OverviewRouter.walletHomeRoute(
                arkHost: null,
                quickActions: () => qa.quickActions,
                exchangePrompt: () => qa.exchangePrompt,
                onQuickAction: (_, _) {},
                onCustomizeQuickActions: (_) {},
                onActivateExchange: (_) {},
                watchUnreadSupportMessages: (_) => 0,
                announcements: () => const SizedBox.shrink(),
                networkWalletProvisioning: () => throw StateError('unused'),
              ),
            ],
          ),
          GoRoute(
            name: 'receiveBitcoin',
            path: '/receive/bitcoin',
            builder: (_, s) => Text('Normal:${s.extra == null}'),
          ),
          GoRoute(
            name: PostApocalypseNavigation.receiveName,
            path: PostApocalypseNavigation.receivePath,
            builder: (_, _) => const Text('PA Receive'),
          ),
          SwapRouter.route(createTransfer: () => bloc, createArk: () => ark),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        MultiBlocProvider(
          providers: [
            RepositoryProvider<Consolidation>.value(value: _Consolidation()),
            BitcoinPriceFixture.prices(loadingPrice: true),
            BitcoinPriceFixture.chart(),
          ],
          child: MaterialApp.router(
            routerConfig: router,
            theme: AppTheme.themeData(AppThemeType.light),
            locale: const Locale('en'),
            localizationsDelegates: [
              ...appLocalizationsDelegates,
              bullUiLocalizationsDelegate,
              QuickActionsLocalizations.delegate,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 400));

      Future<void> pumpNav() async {
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pump();
      }

      Future<void> check(Future<void> Function() act, String expected) async {
        await act();
        await pumpNav();
        expect(find.text(expected), findsOneWidget);
        router.pop();
        await pumpNav();
      }

      Future<void> checkTap(String expected) =>
          check(() => tester.tap(find.text('Receive')), expected);

      final b1 = homeWallet('b1', isDefault: true);
      final l1 = homeWallet(
        'l1',
        network: LiquidNetwork.regtest,
        isDefault: true,
      );
      final b2 = homeWallet('b2', isDefault: true);
      for (final (st, rows, want) in [
        (OverviewCatalogueStatus.replacing, [b1], false),
        (OverviewCatalogueStatus.ready, [l1], false),
        (OverviewCatalogueStatus.ready, [b1, b2], false),
        (OverviewCatalogueStatus.ready, [b1, l1], true),
      ]) {
        home.source.publish(snapshot(st, rows));
        await tester.pump();
        expect(hasDefaultBitcoinWallet(home.controller.value), want);
      }

      await checkTap('Normal:true');
      await dr.setEnabled(true);
      await checkTap('Normal:true');
      await dr.setEnabled(false);
      pa.activated.value = true;
      await checkTap('Normal:true');
      await dr.setEnabled(true);
      await checkTap('PA Receive');
      final ctx = tester.element(find.text('Receive'));
      await check(
        () async => openOverviewReceiveForTest(ctx, (
          key: WalletKey(id: 'btc', network: BitcoinNetwork.regtest),
          scriptType: ScriptType.bip84,
          signsLocally: true,
        )),
        'Normal:false',
      );

      await openPostApocalypseMoveIn(ctx, environment: env, inventory: inv);
      expect(events, isEmpty);
      inv.res = Ok(
        walletSelectionForTesting([
          walletRegistrationForTesting(
            id: 'btc-1',
            network: BitcoinNetwork.regtest,
            isDefault: true,
          ),
        ]),
      );
      unawaited(
        openPostApocalypseMoveIn(ctx, environment: env, inventory: inv),
      );
      await pumpNav();
      expect(
        events,
        contains(
          const TransferStarted(
            fromWalletId: 'btc-1',
            toWalletId: 'post_apocalypse',
            max: true,
            review: true,
          ),
        ),
      );
      expect(find.byType(BullShimmerLine), findsOneWidget);
      expect(find.byType(SwapView), findsNothing);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(home.close);
    },
  );
}
