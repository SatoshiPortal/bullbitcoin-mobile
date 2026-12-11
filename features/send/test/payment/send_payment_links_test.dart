import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart' show NetworkEnv;
import 'package:send/src/payment/public/send_route.dart' show SendRoute;
import 'package:send/src/payment/public/send_route_args.dart'
    show SendRouteArgs;
import 'package:send/src/payment/send_payment_links.dart';

const _fixture = 'bitcoin:tb1qzyg3zyg3zyg3zyg3zyg3zyg3zyg3zyg3apj6d3';

void main() {
  late StreamController<String> source;
  late SendPaymentLinks links;
  late GoRouter router;
  late List<SendRouteArgs?> sends;
  late BuildContext home;
  late NetworkEnv network;
  late bool foreground;
  late bool unlocked;
  late bool authenticating;
  late bool navigationReady;

  void attach() => links.attach(
    router: router,
    readHostState: () => (
      network: network,
      foreground: foreground,
      unlocked: unlocked,
      navigationReady: navigationReady,
      homeVisible:
          router.routerDelegate.currentConfiguration.lastOrNull?.route.name ==
              'wallet' &&
          !router.canPop(),
      waitingForUnlock: authenticating,
    ),
  );

  Future<void> mount(WidgetTester tester) async {
    source = StreamController<String>(sync: true);
    links = SendPaymentLinks.capture(source: source.stream);
    sends = [];
    network = NetworkEnv.testnet;
    foreground = true;
    unlocked = true;
    authenticating = false;
    navigationReady = true;
    router = GoRouter(
      initialLocation: '/wallet',
      routes: [
        GoRoute(
          name: 'wallet',
          path: '/wallet',
          builder: (context, _) {
            home = context;
            return const Scaffold(body: Text('Wallet'));
          },
        ),
        GoRoute(path: '/pin', builder: (_, _) => const Text('PIN')),
        GoRoute(path: '/other', builder: (_, _) => const Text('Other')),
        GoRoute(
          name: SendRoute.send.name,
          path: SendRoute.send.path,
          builder: (_, state) {
            expect(state.uri.path, SendRoute.send.path);
            expect(state.uri.hasQuery, isFalse);
            final extra = state.extra;
            sends.add(extra is SendRouteArgs ? extra : null);
            return const Scaffold(body: Text('Send draft'));
          },
        ),
      ],
    );
    // Timers belong to the widget's fake clock, so close before fake-async ends.
    addTearDown(() {
      unawaited(links.close());
      router.dispose();
      unawaited(source.close());
    });
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();
  }

  String? claim() {
    final args = sends.single;
    final recipient = args?.claimRecipient?.call();
    if (recipient == null) return null;
    expect(recipient.admitPublication(), isTrue);
    expect(recipient.admitPublication(), isFalse);
    return recipient.input;
  }

  testWidgets('cold event before attach waits for wallet and foreground', (
    tester,
  ) async {
    await mount(tester);
    source.add(_fixture);
    foreground = false;
    navigationReady = false;
    attach();
    await tester.pumpAndSettle();
    links.walletsReady();
    await tester.pumpAndSettle();
    expect(sends, isEmpty);
    foreground = true;
    links.admissionChanged();
    await tester.pumpAndSettle();
    expect(sends, isEmpty);
    navigationReady = true;
    links.admissionChanged();
    await tester.pumpAndSettle();
    expect(claim(), _fixture);
    expect(claim(), isNull);
    unawaited(links.close());
  });

  testWidgets('warm duplicate is consumed once; a later open is a new event', (
    tester,
  ) async {
    await mount(tester);
    attach();
    links.walletsReady();
    source
      ..add(_fixture)
      ..add(_fixture);
    await tester.pumpAndSettle();
    expect(claim(), _fixture);
    router.pop();
    await tester.pumpAndSettle();
    source.add(_fixture);
    await tester.pumpAndSettle();
    expect(sends, hasLength(1));
    await tester.pump(const Duration(seconds: 2));
    source.add(_fixture);
    await tester.pumpAndSettle();
    expect(sends, hasLength(2));
    unawaited(links.close());
  });

  testWidgets(
    'publishing B does not forget A inside its own duplicate window',
    (tester) async {
      await mount(tester);
      attach();
      links.walletsReady();
      const other = '$_fixture?label=other';

      for (final input in [_fixture, other]) {
        source.add(input);
        await tester.pumpAndSettle();
        final recipient = sends.last?.claimRecipient?.call();
        expect(recipient?.input, input);
        expect(recipient?.admitPublication(), isTrue);
        router.pop();
        await tester.pumpAndSettle();
      }
      source.add(_fixture);
      await tester.pumpAndSettle();
      expect(sends, hasLength(2));

      await tester.pump(const Duration(seconds: 2));
      source.add(_fixture);
      await tester.pumpAndSettle();
      expect(sends, hasLength(3));
      final reopened = sends.last?.claimRecipient?.call();
      expect(reopened?.input, _fixture);
      expect(reopened?.admitPublication(), isTrue);
      unawaited(links.close());
    },
  );

  testWidgets(
    'publication timers expire independently and none survive close',
    (tester) async {
      await mount(tester);
      attach();
      links.walletsReady();
      final timers = <Timer>[];
      var expirations = 0;

      Future<void> publish(String input) async {
        source.add(input);
        await tester.pumpAndSettle();
        final recipient = sends.last?.claimRecipient?.call();
        if (recipient == null) fail('Expected a new claim');
        expect(
          runZoned(
            recipient.admitPublication,
            zoneSpecification: ZoneSpecification(
              createTimer: (self, parent, zone, duration, callback) {
                final timer = parent.createTimer(zone, duration, () {
                  expirations++;
                  callback();
                });
                timers.add(timer);
                return timer;
              },
            ),
          ),
          isTrue,
        );
        router.pop();
        await tester.pumpAndSettle();
      }

      Iterable<Timer> active() => timers.where((timer) => timer.isActive);
      for (var batch = 0; batch < 3; batch++) {
        await publish('$_fixture?label=$batch-A');
        await publish('$_fixture?label=$batch-B');
        expect(active(), hasLength(2));
        await tester.pump(const Duration(seconds: 2));
        expect(active(), isEmpty);
        expect(expirations, (batch + 1) * 2);
      }
      await publish(_fixture);
      expect(active(), hasLength(1));
      unawaited(links.close());
      await tester.pump(const Duration(seconds: 2));
      expect(active(), isEmpty);
      expect(expirations, 6);
    },
  );

  testWidgets('unlocked notification alone cannot deliver from the PIN route', (
    tester,
  ) async {
    await mount(tester);
    attach();
    links.walletsReady();
    unlocked = false;
    authenticating = true;
    router.go('/pin');
    await tester.pumpAndSettle();
    source.add(_fixture);
    await tester.pumpAndSettle();
    unlocked = true;
    links.admissionChanged();
    await tester.pumpAndSettle();
    expect(sends, isEmpty);
    authenticating = false;
    router.go('/wallet');
    await tester.pumpAndSettle();
    expect(claim(), _fixture);
    unawaited(links.close());
  });

  testWidgets(
    'onboarding, abandoned PIN, network change and expiry abandon a pending link',
    (tester) async {
      await mount(tester);
      attach();
      source.add(_fixture);
      links.onboardingStarted();
      source.add(_fixture);
      links.walletsReady();
      await tester.pumpAndSettle();
      expect(sends, isEmpty);

      unlocked = false;
      authenticating = true;
      router.go('/pin');
      await tester.pumpAndSettle();
      source.add(_fixture);
      links.discard(); // Host abandons authentication.
      unlocked = true;
      authenticating = false;
      router.go('/wallet');
      await tester.pumpAndSettle();
      expect(sends, isEmpty);

      foreground = false;
      source.add(_fixture);
      links.discard(); // Host changes network.
      network = NetworkEnv.mainnet;
      foreground = true;
      links.admissionChanged();
      await tester.pumpAndSettle();
      expect(sends, isEmpty);

      network = NetworkEnv.testnet;
      foreground = false;
      source.add(_fixture);
      await tester.pump(const Duration(minutes: 5));
      foreground = true;
      links.admissionChanged();
      await tester.pumpAndSettle();
      expect(sends, isEmpty);

      source.add(_fixture);
      await tester.pumpAndSettle();
      expect(claim(), _fixture);
      unawaited(links.close());
    },
  );

  testWidgets('draft, dialog and another page neither deliver nor queue', (
    tester,
  ) async {
    await mount(tester);
    attach();
    links.walletsReady();
    unawaited(router.pushNamed<void>(SendRoute.send.name));
    await tester.pumpAndSettle();
    source.add(_fixture);
    await tester.pumpAndSettle();
    expect(sends, [null]);
    router.pop();
    await tester.pumpAndSettle();

    unawaited(
      showDialog<void>(
        context: home,
        builder: (_) => const Dialog(child: Text('Modal')),
      ),
    );
    await tester.pumpAndSettle();
    source.add(_fixture);
    await tester.pumpAndSettle();
    expect(find.text('Modal'), findsOneWidget);
    expect(sends, hasLength(1));
    router.pop();
    await tester.pumpAndSettle();

    router.go('/other');
    await tester.pumpAndSettle();
    source.add(_fixture);
    router.go('/wallet');
    await tester.pumpAndSettle();
    expect(sends, hasLength(1));
    unawaited(links.close());
  });

  testWidgets('revokes an unclaimed extra on lock and on remount', (
    tester,
  ) async {
    await mount(tester);
    attach();
    links.walletsReady();
    source.add(_fixture);
    await tester.pumpAndSettle();
    unlocked = false;
    links.revokeDelivery();
    expect(claim(), isNull);
    links.detach();
    attach();
    unlocked = true;
    router.pop();
    await tester.pumpAndSettle();
    expect(sends, hasLength(1));
    unawaited(links.close());
  });
}
