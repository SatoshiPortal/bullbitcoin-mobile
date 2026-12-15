import 'package:apocalypse/apocalypse.dart';
import 'package:bb_mobile/apocalypse_gate.dart';
import 'package:bull_ui/bull_ui.dart' show bullUiLocalizationsDelegates;
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:overview/overview.dart';
import 'package:post_apocalypse/post_apocalypse.dart';
import 'package:primitives/primitives.dart' show BitcoinNetwork, LiquidNetwork;

import 'features/overview/support/overview_home_harness.dart';

class _MockApocalypse extends Mock implements Apocalypse {}

class _MockPostApocalypse extends Mock implements PostApocalypse {}

void main() {
  testWidgets(
    'unlessSendingOff shows sheet and skips action when sendingOff is true, and runs action otherwise',
    (t) async {
      final services = GetIt.asNewInstance();
      addTearDown(services.reset);

      late BuildContext hostContext;
      await t.pumpWidget(
        MaterialApp(
          theme: ThemeData(
            extensions: testBullExtensions,
            textTheme: testBullTypography.toTextTheme(),
          ),
          localizationsDelegates: const [
            apocalypseLocalizationsDelegate,
            ...bullUiLocalizationsDelegates,
          ],
          supportedLocales: const [Locale('en')],
          home: Scaffold(
            body: Builder(
              builder: (context) {
                hostContext = context;
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );

      var ran = 0;
      unlessSendingOff(hostContext, () => ran++, services: services);
      expect(ran, 1);
      expect(find.text('Sending is off'), findsNothing);

      final sendingOff = ValueNotifier<bool>(false);
      addTearDown(sendingOff.dispose);
      final apocalypse = _MockApocalypse();
      when(() => apocalypse.sendingOff).thenReturn(sendingOff);
      services.registerSingleton<Apocalypse>(apocalypse);

      unlessSendingOff(hostContext, () => ran++, services: services);
      expect(ran, 2);
      expect(find.text('Sending is off'), findsNothing);

      sendingOff.value = true;
      unlessSendingOff(hostContext, () => ran++, services: services);
      await t.pumpAndSettle();
      expect(ran, 2);
      expect(find.text('Sending is off'), findsOneWidget);

      await t.tap(find.text('OK'));
      await t.pumpAndSettle();
      expect(find.text('Sending is off'), findsNothing);
    },
  );

  testWidgets(
    'unlessSendingOff offers Migrate only for funded default Bitcoin wallet when activated and opens transfer with max',
    (t) async {
      final services = GetIt.asNewInstance();
      final harness = OverviewHomeHarness();
      final sendingOff = ValueNotifier<bool>(true);
      final activated = ValueNotifier<bool>(false);
      addTearDown(() async {
        await services.reset();
        await t.runAsync(harness.close);
        sendingOff.dispose();
        activated.dispose();
      });

      final apocalypse = _MockApocalypse();
      when(() => apocalypse.sendingOff).thenReturn(sendingOff);
      final pa = _MockPostApocalypse();
      when(() => pa.activated).thenReturn(activated);
      services.registerSingleton<Apocalypse>(apocalypse);
      services.registerSingleton<PostApocalypse>(pa);
      services.registerSingleton<OverviewHomeController>(harness.controller);

      const defaultBtcId = 'wpkh([73c5da0a/84h/1h/0h]):regtest';
      const secondBtcId = 'wpkh([11111111/84h/1h/0h]):regtest';
      harness.source.publish(
        snapshot(OverviewCatalogueStatus.ready, [
          homeWallet(defaultBtcId, isDefault: true, balanceSat: 0),
          homeWallet(secondBtcId, balanceSat: 5000),
        ]),
      );
      await t.runAsync(flushEvents);

      Object? openedExtra;
      late BuildContext hostContext;
      final router = GoRouter(
        initialLocation: '/',
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) => Scaffold(
              body: Builder(
                builder: (c) {
                  hostContext = c;
                  return const SizedBox.shrink();
                },
              ),
            ),
          ),
          GoRoute(
            name: 'swap',
            path: '/swap',
            builder: (_, s) {
              openedExtra = s.extra;
              return const Scaffold(body: Text('Swap'));
            },
          ),
        ],
      );
      addTearDown(router.dispose);
      await t.pumpWidget(
        MaterialApp.router(
          routerConfig: router,
          theme: ThemeData(
            extensions: testBullExtensions,
            textTheme: testBullTypography.toTextTheme(),
          ),
          localizationsDelegates: const [
            apocalypseLocalizationsDelegate,
            ...bullUiLocalizationsDelegates,
          ],
          supportedLocales: const [Locale('en')],
        ),
      );
      await t.pumpAndSettle();

      Future<void> check({String? walletId, bool allowMigrate = true}) async {
        unlessSendingOff(
          hostContext,
          () {},
          walletId: walletId,
          allowMigrate: allowMigrate,
          services: services,
        );
        await t.pumpAndSettle();
        expect(find.text('Migrate wallet'), findsNothing);
        await t.tap(find.text('OK'));
        await t.pumpAndSettle();
      }

      await check();
      activated.value = true;
      await check();
      harness.source.publish(
        snapshot(OverviewCatalogueStatus.ready, [
          homeWallet(defaultBtcId, isDefault: true, balanceSat: 10000),
          homeWallet(secondBtcId, balanceSat: 5000),
        ]),
      );
      await t.runAsync(flushEvents);
      await check(walletId: secondBtcId);
      await check(allowMigrate: false);

      unlessSendingOff(
        hostContext,
        () {},
        walletId: defaultBtcId,
        services: services,
      );
      await t.pumpAndSettle();
      await t.tap(find.text('Migrate wallet'));
      await t.pumpAndSettle();
      expect(find.text('Swap'), findsOneWidget);
      expect(openedExtra, (
        fromWalletId: defaultBtcId,
        toWalletId: 'post_apocalypse',
        max: true,
        review: true,
      ));
      await t.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'unlessReceivingOff blocks only Bitcoin when receivingOff is true and allows null and Liquid',
    (t) async {
      final services = GetIt.asNewInstance();
      final sendingOff = ValueNotifier<bool>(false);
      final receivingOff = ValueNotifier<bool>(false);
      addTearDown(() async {
        await services.reset();
        sendingOff.dispose();
        receivingOff.dispose();
      });

      late BuildContext hostContext;
      final router = GoRouter(
        initialLocation: '/',
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) => Scaffold(
              body: Builder(
                builder: (c) {
                  hostContext = c;
                  return const SizedBox.shrink();
                },
              ),
            ),
          ),
          GoRoute(
            name: PostApocalypseNavigation.receiveName,
            path: PostApocalypseNavigation.receivePath,
            builder: (_, _) => const Scaffold(body: Text('PA Receive')),
          ),
        ],
      );
      addTearDown(router.dispose);
      await t.pumpWidget(
        MaterialApp.router(
          routerConfig: router,
          theme: ThemeData(
            extensions: testBullExtensions,
            textTheme: testBullTypography.toTextTheme(),
          ),
          localizationsDelegates: const [
            apocalypseLocalizationsDelegate,
            ...bullUiLocalizationsDelegates,
          ],
          supportedLocales: const [Locale('en')],
        ),
      );
      await t.pumpAndSettle();

      var ran = 0;
      await unlessReceivingOff(hostContext, () => ran++, services: services);
      expect(ran, 1);

      final apocalypse = _MockApocalypse();
      when(() => apocalypse.sendingOff).thenReturn(sendingOff);
      when(() => apocalypse.receivingOff).thenReturn(receivingOff);
      when(apocalypse.sendingOffNow).thenAnswer((_) async => sendingOff.value);
      services.registerSingleton<Apocalypse>(apocalypse);

      await unlessReceivingOff(
        hostContext,
        () => ran++,
        network: BitcoinNetwork.regtest,
        services: services,
      );
      expect(ran, 2);

      // Preparation: receivingOff is true while sendingOff is false.
      receivingOff.value = true;
      await unlessSendingOff(hostContext, () => ran++, services: services);
      expect(ran, 3);
      expect(find.text('Sending is off'), findsNothing);

      final pa = _MockPostApocalypse();
      when(() => pa.handedOut(any())).thenReturn(false);
      final policy = ApocalypseSigningPolicy(
        apocalypse: apocalypse,
        postApocalypse: pa,
      );
      expect(
        await policy.allows(
          walletId: 'w',
          network: BitcoinNetwork.regtest,
          outputAddresses: const ['bcrt1qother'],
        ),
        isTrue,
      );
      expect(
        await policy.allows(
          walletId: 'w',
          network: LiquidNetwork.regtest,
          outputAddresses: const [],
        ),
        isTrue,
      );

      await unlessReceivingOff(
        hostContext,
        () => ran++,
        network: LiquidNetwork.regtest,
        services: services,
      );
      expect(ran, 4);
      expect(find.text('Receiving is off'), findsNothing);

      unlessReceivingOff(hostContext, () => ran++, services: services);
      await t.pumpAndSettle();
      expect(ran, 5);
      expect(find.text('Receiving is off'), findsNothing);

      unlessReceivingOff(
        hostContext,
        () => ran++,
        network: BitcoinNetwork.regtest,
        services: services,
      );
      await t.pumpAndSettle();
      expect(ran, 5);
      expect(find.text('Receiving is off'), findsOneWidget);
      await t.tap(find.text('OK'));
      await t.pumpAndSettle();
      expect(find.text('Receiving is off'), findsNothing);
      expect(find.text('PA Receive'), findsNothing);

      unlessReceivingOff(
        hostContext,
        () => ran++,
        network: BitcoinNetwork.regtest,
        services: services,
      );
      await t.pumpAndSettle();
      expect(ran, 5);
      expect(find.text('Receiving is off'), findsOneWidget);
      await t.tap(find.text('Receive to Post-Apocalypse'));
      await t.pumpAndSettle();
      expect(find.text('Receiving is off'), findsNothing);
      expect(find.text('PA Receive'), findsOneWidget);

      // Post-apocalypse: sendingOff also turns on.
      sendingOff.value = true;
      expect(
        await policy.allows(
          walletId: 'w',
          network: BitcoinNetwork.regtest,
          outputAddresses: const ['bcrt1qother'],
        ),
        isFalse,
      );
      expect(
        await policy.allows(
          walletId: 'w',
          network: LiquidNetwork.regtest,
          outputAddresses: const ['bcrt1qother'],
        ),
        isFalse,
      );

      await t.pumpWidget(const SizedBox.shrink());
    },
  );
}
