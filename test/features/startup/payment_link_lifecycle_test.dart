import 'dart:async';

import 'package:access/access.dart' show AppUnlockRouteData;
import 'package:bb_mobile/app.dart' show updatePaymentLinksOnAppLifecycle;
import 'package:bb_mobile/locator.dart' show locator;
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';
import 'package:primitives/primitives.dart' show NetworkEnv;
import 'package:secrets/storage.dart' show SecretsInventory;
import 'package:send/send.dart' show SendRoute;
import 'package:send/setup.dart' show SendPaymentLinks;
import 'package:send/testing.dart' show SendRouteArgs;
import 'package:startup/setup.dart' show StartupFeature;
import 'package:startup/testing.dart' show AppStartupBloc, AppStartupState;

const _fixture = 'bitcoin:tb1qzyg3zyg3zyg3zyg3zyg3zyg3zyg3zyg3apj6d3';
const _next = '$_fixture?amount=0.001';
const _pin = AppStartupState.success(
  isPinCodeSet: true,
  hasDefaultWallets: false,
);
const _ready = AppStartupState.success(
  isPinCodeSet: false,
  hasDefaultWallets: true,
);

final class _StartupBloc extends Mock implements AppStartupBloc {}

void main() {
  for (final scenario in [
    'cold PIN without departure',
    'cold PIN quick Home return',
    'cold inactive outside PIN',
    'warm PIN quick Home return',
    'new warm link before resumed',
    'new warm link after going inactive',
    'detach without inventory',
  ]) {
    testWidgets('$scenario: only an eligible payment link is published', (
      tester,
    ) async {
      final binding = tester.binding;
      final cold = scenario.startsWith('cold');
      final quickHome = scenario.contains('quick Home');
      final returningWarm = scenario.startsWith('new warm link');
      final beforePause = scenario == 'new warm link after going inactive';
      final detaching = scenario == 'detach without inventory';
      final startInactive = scenario == 'cold PIN without departure';
      final shouldDeliver = !quickHome && !detaching;
      binding.handleAppLifecycleStateChanged(
        startInactive ? AppLifecycleState.inactive : AppLifecycleState.resumed,
      );
      expect(locator.isRegistered<SecretsInventory>(), isFalse);

      var startupState = cold && scenario != 'cold inactive outside PIN'
          ? _pin
          : const AppStartupState.initial();
      final startup = _StartupBloc();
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
              if (recipient != null && recipient.admitPublication()) {
                published.add(recipient.input);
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

      if (cold) source.add(_fixture); // Captured before mounting the app.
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
      if (awaitingPin) source.add(_fixture);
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
        source.add(_fixture);
      }

      if (detaching || returningWarm) {
        if (beforePause) await receiveWarmLink();
        binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
        binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        if (returningWarm && !beforePause) {
          await receiveWarmLink();
        }
        if (detaching) {
          source.add(_fixture);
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
      expect(published, shouldDeliver ? [_fixture] : isEmpty);
      expect(sendRoutes, shouldDeliver ? 1 : 0);

      if (!shouldDeliver) {
        expect(find.text('Wallet'), findsOneWidget);
        source.add(_next);
        await tester.pumpAndSettle();
        expect(published, [_next]);
        expect(sendRoutes, 1);
      }
      unawaited(links.close());
    });
  }
}
