import 'dart:async';

import 'package:access/access.dart' show AppUnlockRouteData;
import 'package:bb_mobile/app.dart' show updatePaymentLinksOnAppLifecycle;
import 'package:bb_mobile/locator.dart' show locator;
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';
import 'package:preferences/preferences.dart' show Environment;
import 'package:preferences/testing.dart';
import 'package:primitives/primitives.dart'
    show BitcoinNetwork, NetworkEnv, Ok, Result;
import 'package:secrets/storage.dart' show SecretsInventory;
import 'package:send/send.dart' show SendRoute;
import 'package:send/setup.dart' show SendPaymentLinks;
import 'package:send/testing.dart' show SendRouteArgs;
import 'package:startup/setup.dart' show StartupFeature;
import 'package:startup/testing.dart' show AppStartupBloc, AppStartupState;
import 'package:silent/silent.dart'
    show Silent, SilentFailure, SilentSendLinkAvailability;

const _fixture = 'bitcoin:tb1qzyg3zyg3zyg3zyg3zyg3zyg3zyg3zyg3apj6d3';
const _next = '$_fixture?amount=0.001';
const _sp =
    'tsp1qqdpels3srq45dlezqvk20t3dlueftry6p5thc7msjm0s6jm3g84jzq5rxzzunfck6d45va2jcqxk429agt3e4klf3vzmcgp3zqthryhhqgnz4k3n';
const _spLink = 'bitcoin:?sp=$_sp&amount=0.00000001';
const _nextSpLink = 'bitcoin:?tsp=$_sp&amount=0.00012345';
const _pin = AppStartupState.success(
  isPinCodeSet: true,
  hasDefaultWallets: false,
);
const _ready = AppStartupState.success(
  isPinCodeSet: false,
  hasDefaultWallets: true,
);

final class _StartupBloc extends Mock implements AppStartupBloc {}

final class _Silent extends Mock implements Silent {}

final class _PreferencesDao extends Mock implements PreferencesDao {}

void main() {
  for (final withdrawSuperuser in [false, true]) {
    testWidgets(
      '${withdrawSuperuser ? 'withdrawing superuser' : 'disabling dev mode'} admits Mainnet links only after the wallet refresh',
      (tester) async {
        const address =
            'sp1qqgste7k9hx0qftg6qmwlkqtwuy6cycyavzmzj85c6qdfhjdpdjtdgqjuexzk6murw56suy3e0rd2cgqvycxttddwsvgxe2usfpxumr70xc9pkqwv';
        final dao = _PreferencesDao();
        final preferences = PreferencesTesting.fromDao(dao);
        final write = Completer<void>();
        final refresh = Completer<NetworkEnv?>();
        var refreshStarted = false;
        when(() => dao.setIsDevMode(false)).thenAnswer((_) => write.future);
        when(() => dao.setIsSuperuser(false)).thenAnswer((_) => write.future);
        final source = StreamController<String>(sync: true);
        final links = SendPaymentLinks.capture(source: source.stream);
        final silent = _Silent();
        when(() => silent.sendLinkConfigurationChanges)
            .thenAnswer((_) => const Stream.empty());
        when(() => silent.validateSendLink(address, BitcoinNetwork.mainnet))
            .thenAnswer((_) async => const Ok(null));
        when(() => silent.canReceiveSendLink(BitcoinNetwork.mainnet))
            .thenAnswer(
              (_) async => const Ok(SilentSendLinkAvailability.available),
            );
        var sends = 0;
        final router = GoRouter(
          routes: [
            GoRoute(path: '/', builder: (_, _) => const Text('Home')),
            GoRoute(
              path: SendRoute.send.path,
              name: SendRoute.send.name,
              builder: (_, _) {
                sends++;
                return const Text('Recipient');
              },
            ),
          ],
        );
        addTearDown(() async {
          await links.close();
          router.dispose();
          await source.close();
          await preferences.close();
        });
        await tester.pumpWidget(
          WidgetsApp.router(
            color: const Color(0xff000000),
            routerConfig: router,
          ),
        );
        await tester.pumpAndSettle();
        links.attach(
          router: router,
          silent: silent,
          preferences: preferences,
          refreshPersistedNetwork: () {
            refreshStarted = true;
            return refresh.future;
          },
          readHostState: () => (
            network: links.appliedNetwork,
            foreground: true,
            unlocked: true,
            navigationReady: true,
            homeVisible: !router.canPop(),
            waitingForUnlock: false,
          ),
        );
        await links.applyWalletNetwork(
          () async => NetworkEnv.testnet,
          changingNetwork: false,
        );
        final pending = withdrawSuperuser
            ? preferences.setIsSuperuser(false)
            : preferences.setIsDevMode(false);
        final duringWrite = links.appliedNetwork;
        write.complete();
        expect(await pending, isA<Ok>());
        source.add(
          withdrawSuperuser
              ? 'bitcoin:1A1zP1eP5QGefi2DMPTfTL5SLmv7DivfNa'
              : 'bitcoin:?sp=$address',
        );
        await tester.pumpAndSettle();
        expect(sends, 0);
        expect(refreshStarted, isTrue);
        expect(duringWrite, isNull);
        verifyNever(
          () => silent.validateSendLink(address, BitcoinNetwork.mainnet),
        );
        refresh.complete(NetworkEnv.mainnet);
        await tester.pumpAndSettle();
        expect(links.appliedNetwork, NetworkEnv.mainnet);
        expect(sends, 1);
      },
    );
  }

  for (final afterPush in [false, true]) {
    testWidgets(
      'Preferences write start closes admission before the old ${afterPush ? 'recheck' : 'preflight'} completes',
      (tester) async {
        final source = StreamController<String>(sync: true);
        final links = SendPaymentLinks.capture(source: source.stream);
        final dao = _PreferencesDao();
        final preferences = PreferencesTesting.fromDao(dao);
        final writeB = Completer<void>();
        final writeA = Completer<void>();
        when(() => dao.setEnvironment(Environment.mainnet))
            .thenAnswer((_) => writeB.future);
        when(() => dao.setEnvironment(Environment.testnet))
            .thenAnswer((_) => writeA.future);
        final refreshB = Completer<NetworkEnv?>();
        final refreshA = Completer<NetworkEnv?>();
        final refreshes = [refreshB, refreshA];
        Future<NetworkEnv?> refresh() => refreshes.removeAt(0).future;
        final reading =
            Completer<Result<SilentSendLinkAvailability, SilentFailure>>();
        final silent = _Silent();
        when(() => silent.sendLinkConfigurationChanges)
            .thenAnswer((_) => const Stream.empty());
        when(() => silent.validateSendLink(_sp, BitcoinNetwork.testnet))
            .thenAnswer((_) async => const Ok(null));
        var availabilityReads = 0;
        when(
          () => silent.canReceiveSendLink(BitcoinNetwork.testnet),
        ).thenAnswer((_) {
          if (afterPush && availabilityReads++ == 0) {
            return Future.value(const Ok(SilentSendLinkAvailability.available));
          }
          return reading.future;
        });
        var mountedSends = 0;
        var publications = 0;
        final router = GoRouter(
          routes: [
            GoRoute(path: '/', builder: (_, _) => const Text('Home')),
            GoRoute(
              path: SendRoute.send.path,
              name: SendRoute.send.name,
              builder: (_, state) {
                mountedSends++;
                final args = state.extra;
                final claim = args is SendRouteArgs
                    ? args.claimRecipient?.call()
                    : null;
                if (claim != null) {
                  unawaited(() async {
                    if (await claim.recheckRail?.call() == true &&
                        claim.admitPublication()) {
                      publications++;
                    }
                  }());
                }
                return const Text('Recipient');
              },
            ),
          ],
        );
        addTearDown(() async {
          await links.close();
          router.dispose();
          await source.close();
          await preferences.close();
        });
        await tester.pumpWidget(
          WidgetsApp.router(
            color: const Color(0xff000000),
            routerConfig: router,
          ),
        );
        await tester.pumpAndSettle();
        links.attach(
          router: router,
          silent: silent,
          preferences: preferences,
          refreshPersistedNetwork: refresh,
          readHostState: () => (
            network: links.appliedNetwork,
            foreground: true,
            unlocked: true,
            navigationReady: true,
            homeVisible: !router.canPop(),
            waitingForUnlock: false,
          ),
        );
        await links.applyWalletNetwork(
          () async => NetworkEnv.testnet,
          changingNetwork: false,
        );
        source.add(_spLink);
        await tester.pumpAndSettle();
        final initialMounts = afterPush ? 1 : 0;
        expect(mountedSends, initialMounts);
        final b = preferences.setEnvironment(Environment.mainnet);
        expect(preferences.isEnvironmentChanging, isTrue);
        reading.complete(const Ok(SilentSendLinkAvailability.available));
        await tester.pumpAndSettle();
        expect(mountedSends, initialMounts);
        expect(publications, 0);
        if (afterPush) {
          router.pop();
          await tester.pumpAndSettle();
        }
        writeB.complete();
        expect(await b, isA<Ok>());
        final a = preferences.setEnvironment(Environment.testnet);
        writeA.complete();
        expect(await a, isA<Ok>());
        refreshB.complete(NetworkEnv.mainnet);
        await tester.pumpAndSettle();
        expect(links.appliedNetwork, isNull);
        refreshA.complete(NetworkEnv.testnet);
        await tester.pumpAndSettle();
        expect(links.appliedNetwork, NetworkEnv.testnet);
        expect(mountedSends, initialMounts);
        expect(publications, 0);
        source.add(_spLink);
        await tester.pumpAndSettle();
        expect(mountedSends, initialMounts + 1);
        expect(publications, 1);
        expect(refreshes, isEmpty);
      },
    );
  }

  for (final (scenario, sp) in [
    for (final scenario in [
      'cold PIN without departure',
      'cold PIN quick Home return',
      'cold inactive outside PIN',
      'warm PIN quick Home return',
      'new warm link before resumed',
      'new warm link after going inactive',
      'detach without inventory',
    ])
      (scenario, false),
    for (final scenario in [
      'cold PIN without departure',
      'cold PIN quick Home return',
      'warm PIN quick Home return',
      'new warm link before resumed',
      'new warm link after going inactive',
    ])
      (scenario, true),
  ]) {
    testWidgets(
      '${sp ? 'SP: ' : ''}$scenario: only an eligible payment link is published',
      (tester) async {
        final binding = tester.binding;
        final cold = scenario.startsWith('cold');
        final quickHome = scenario.contains('quick Home');
        final returningWarm = scenario.startsWith('new warm link');
        final beforePause = scenario == 'new warm link after going inactive';
        final detaching = scenario == 'detach without inventory';
        final startInactive = scenario == 'cold PIN without departure';
        final shouldDeliver = !quickHome && !detaching;
        binding.handleAppLifecycleStateChanged(
          startInactive
              ? AppLifecycleState.inactive
              : AppLifecycleState.resumed,
        );
        expect(locator.isRegistered<SecretsInventory>(), isFalse);

        var startupState = cold && scenario != 'cold inactive outside PIN'
            ? _pin
            : const AppStartupState.initial();
        final startup = _StartupBloc();
        final silent = sp ? _Silent() : null;
        if (silent != null) {
          when(() => silent.sendLinkConfigurationChanges)
              .thenAnswer((_) => const Stream.empty());
          when(() => silent.validateSendLink(_sp, BitcoinNetwork.testnet))
              .thenAnswer((_) async => const Ok(null));
          when(() => silent.canReceiveSendLink(BitcoinNetwork.testnet))
              .thenAnswer(
                (_) async => const Ok(SilentSendLinkAvailability.available),
              );
        }
        final first = sp ? _spLink : _fixture;
        final next = sp ? _nextSpLink : _next;
        final startupStates = StreamController<AppStartupState>.broadcast(
          sync: true,
        );
        when(() => startup.state).thenAnswer((_) => startupState);
        when(() => startup.stream).thenAnswer((_) => startupStates.stream);

        var startupPinVisible = false;
        var awaitingPin = !cold && quickHome;
        var admitted = returningWarm;
        var sendRoutes = 0;
        final published = <String>[];
        final amounts = <int?>[];
        final router = GoRouter(
          initialLocation: awaitingPin ? AppUnlockRouteData.path : '/wallet',
          routes: [
            GoRoute(
              path: AppUnlockRouteData.path,
              builder: (_, _) => const Text('Warm PIN'),
            ),
            GoRoute(
              path: '/wallet',
              name: 'wallet',
              builder: (_, _) => const Text('Wallet'),
            ),
            GoRoute(
              path: SendRoute.send.path,
              name: SendRoute.send.name,
              builder: (_, state) {
                sendRoutes++;
                final args = state.extra;
                final recipient = args is SendRouteArgs
                    ? args.claimRecipient?.call()
                    : null;
                if (recipient != null) {
                  if (sp) {
                    unawaited(() async {
                      if (await recipient.recheckRail?.call() == true &&
                          recipient.admitPublication()) {
                        published.add(recipient.input);
                        amounts.add(recipient.selectedRequest?.amountSat);
                      }
                    }());
                  } else if (recipient.admitPublication()) {
                    published.add(recipient.input);
                  }
                }
                return const Text('Recipient');
              },
            ),
          ],
        );
        String? visiblePath() => router
            .routerDelegate
            .currentConfiguration
            .lastOrNull
            ?.matchedLocation;
        final source = StreamController<String>(sync: true);
        final links = SendPaymentLinks.capture(source: source.stream);
        var previousState = binding.lifecycleState;
        final listener = AppLifecycleListener(
          onStateChange: (state) {
            updatePaymentLinksOnAppLifecycle(
              state,
              links,
              previousState: previousState,
              startupPinVisible: startupPinVisible,
              awaitingPin: awaitingPin,
              visiblePath: awaitingPin ? visiblePath() : null,
            );
            previousState = state;
          },
        );
        addTearDown(() {
          listener.dispose();
          unawaited(links.close());
          unawaited(source.close());
          unawaited(startupStates.close());
          router.dispose();
        });

        if (cold) source.add(first); // Captured before mounting the app.
        await tester.pumpWidget(
          BlocProvider<AppStartupBloc>.value(
            value: startup,
            child: WidgetsApp.router(
              color: const Color(0xff000000),
              routerConfig: router,
              builder: (context, child) {
                startupPinVisible = StartupFeature.pinGateVisibleOf(context);
                return startupPinVisible
                    ? const Text('Startup PIN')
                    : child ?? const SizedBox.shrink();
              },
            ),
          ),
        );
        links.attach(
          router: router,
          silent: silent,
          readHostState: () => (
            network: NetworkEnv.testnet,
            foreground: binding.lifecycleState == AppLifecycleState.resumed,
            unlocked: admitted,
            navigationReady: !startupPinVisible,
            homeVisible: visiblePath() == '/wallet' && !router.canPop(),
            waitingForUnlock: awaitingPin,
          ),
        );
        if (!cold) links.walletsReady();
        if (awaitingPin) source.add(first);
        await tester.pumpAndSettle();
        if (startupPinVisible) expect(find.text('Startup PIN'), findsOneWidget);
        if (awaitingPin) expect(find.text('Warm PIN'), findsOneWidget);
        expect(sendRoutes, 0);

        if (!startInactive) {
          binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
        }
        Future<void> receiveWarmLink() async {
          awaitingPin = true;
          admitted = false;
          router.go(AppUnlockRouteData.path);
          await tester.pump();
          source.add(first);
        }

        if (detaching || returningWarm) {
          if (beforePause) await receiveWarmLink();
          binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
          binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
          if (returningWarm && !beforePause) {
            await receiveWarmLink();
          }
          if (detaching) {
            source.add(first);
            binding.handleAppLifecycleStateChanged(AppLifecycleState.detached);
          } else {
            binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
            binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
          }
        }
        binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await tester.pumpAndSettle();
        if (startupPinVisible) expect(find.text('Startup PIN'), findsOneWidget);
        if (awaitingPin) expect(find.text('Warm PIN'), findsOneWidget);
        expect(published, isEmpty);
        expect(sendRoutes, 0);

        admitted = true;
        awaitingPin = false;
        startupState = _ready;
        startupStates.add(_ready);
        router.goNamed('wallet');
        links.walletsReady();
        await tester.pumpAndSettle();
        expect(published, shouldDeliver ? [sp ? _sp : _fixture] : isEmpty);
        if (sp) expect(amounts, shouldDeliver ? [1] : isEmpty);
        expect(sendRoutes, shouldDeliver ? 1 : 0);

        if (!shouldDeliver) {
          expect(find.text('Wallet'), findsOneWidget);
          source.add(next);
          await tester.pumpAndSettle();
          expect(published, [sp ? _sp : _next]);
          if (sp) expect(amounts, [12345]);
          expect(sendRoutes, 1);
        }
        unawaited(links.close());
      },
    );
  }
}
