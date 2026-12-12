import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:primitives/primitives.dart'
    show BitcoinNetwork, Err, NetworkEnv, Ok, Result;
import 'package:rust_bindings/rust_bindings.dart' show BullSdk;
import 'package:rust_bindings/bwk.dart' as bwk;
import 'package:send/src/payment/public/send_route.dart' show SendRoute;
import 'package:send/src/payment/public/send_route_args.dart'
    show SendRouteArgs;
import 'package:send/src/payment/send_payment_links.dart';
import 'package:silent/silent.dart';

const _bitcoin = 'tb1qzyg3zyg3zyg3zyg3zyg3zyg3zyg3zyg3apj6d3';
const _fixture = 'bitcoin:$_bitcoin';
const _available = SilentSendLinkAvailability.available;
const _absent = SilentSendLinkAvailability.absent;
// Same public address as the Rust binding's testnet fixture.
const _tsp =
    'tsp1qqdpels3srq45dlezqvk20t3dlueftry6p5thc7msjm0s6jm3g84jzq5rxzzunfck6d45va2jcqxk429agt3e4klf3vzmcgp3zqthryhhqgnz4k3n';
const _link = '$_fixture?sp=$_tsp&amount=0.00012345&label=%0APublic%20label';
const _tspAlias =
    '$_fixture?label=%0APublic%20label&amount=0.00012345&TSP=$_tsp';

class _Silent extends Mock implements Silent {}

void main() {
  setUpAll(BullSdk.init);
  tearDownAll(BullSdk.dispose);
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
  late bool backup;
  late bool useAppliedNetwork;
  late _Silent silent;
  late StreamController<SilentSendLinkChange> configuration;

  void checksumTests({
    required Future<void> Function(WidgetTester) mount,
    required void Function() attach,
  }) {
    for (final availability in [_available, _absent]) {
      testWidgets(
        'legacy Bech32 checksum cannot open Send with ${availability.name} SP',
        (tester) async {
          const legacy =
              'sp1qqgste7k9hx0qftg6qmwlkqtwuy6cycyavzmzj85c6qdfhjdpdjtdgqjuexzk6murw56suy3e0rd2cgqvycxttddwsvgxe2usfpxumr70xcsaxvtw';
          await mount(tester);
          network = NetworkEnv.mainnet;
          final validated = await tester.runAsync<Result<void, SilentFailure>>(
            () async {
              try {
                final kind = await bwk.validateRecipientAddress(
                  address: legacy,
                  network: bwk.SpNetwork.bitcoin,
                );
                return kind == bwk.SpRecipientAddressKind.sp
                    ? const Ok(null)
                    : const Err(SilentInvalidAddress('not SP'));
              } on String catch (failure) {
                expect(failure, 'invalid SP address checksum');
                return const Err(SilentInvalidAddress('invalid SP checksum'));
              }
            },
          );
          if (validated == null) fail('FFI validator did not return');
          when(() => silent.validateSendLink(legacy, BitcoinNetwork.mainnet))
              .thenAnswer((_) async => validated);
          when(() => silent.canReceiveSendLink(BitcoinNetwork.mainnet))
              .thenAnswer((_) async => Ok(availability));
          attach();
          links.walletsReady();
          source.add('bitcoin:1A1zP1eP5QGefi2DMPTfTL5SLmv7DivfNa?sp=$legacy');
          await tester.pumpAndSettle();
          verify(() => silent.validateSendLink(legacy, BitcoinNetwork.mainnet))
              .called(1);
          expect(sends, isEmpty);
          verifyNever(() => silent.canReceiveSendLink(BitcoinNetwork.mainnet));
          verifyNever(silent.refresh);
        },
      );
    }
  }

  void attach() => links.attach(
    router: router,
    silent: silent,
    readHostState: () => (
      network: useAppliedNetwork ? links.appliedNetwork : network,
      foreground: foreground,
      unlocked: unlocked,
      navigationReady: navigationReady,
      homeVisible:
          router.routerDelegate.currentConfiguration.lastOrNull?.route.name ==
              'wallet' &&
          !router.canPop() &&
          !backup,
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
    backup = false;
    useAppliedNetwork = false;
    silent = _Silent();
    configuration = StreamController<SilentSendLinkChange>.broadcast(
      sync: true,
    );
    when(() => silent.sendLinkConfigurationChanges)
        .thenAnswer((_) => configuration.stream);
    when(() => silent.validateSendLink(_tsp, BitcoinNetwork.testnet))
        .thenAnswer((_) async => const Ok(null));
    when(() => silent.canReceiveSendLink(BitcoinNetwork.testnet))
        .thenAnswer((_) async => const Ok(_available));
    router = GoRouter(
      observers: [links.observeNavigator()],
      initialLocation: '/wallet',
      routes: [
        ShellRoute(
          observers: [links.observeNavigator()],
          builder: (_, _, child) => child,
          routes: [
            GoRoute(
              name: 'wallet',
              path: '/wallet',
              builder: (context, _) {
                home = context;
                return const Scaffold(body: Text('Wallet'));
              },
            ),
          ],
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
      unawaited(configuration.close());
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

  checksumTests(mount: mount, attach: attach);

  testWidgets('SP Regtest uses the exact network for selection and recheck', (
    tester,
  ) async {
    await mount(tester);
    network = NetworkEnv.regtest;
    final address = await tester.runAsync(() async {
      final address = await bwk.deriveSpAddressFromSeed(
        seed: Uint8List(64),
        network: bwk.SpNetwork.regtest,
      );
      expect(address, startsWith('sprt1'));
      expect(
        await bwk.validateRecipientAddress(
          address: address,
          network: bwk.SpNetwork.regtest,
        ),
        bwk.SpRecipientAddressKind.sp,
      );
      return address;
    });
    if (address == null) fail('BWK did not return the Regtest fixture');

    registerFallbackValue(BitcoinNetwork.regtest);
    when(() => silent.validateSendLink(address, any()))
        .thenAnswer((_) async => const Ok(null));
    when(() => silent.canReceiveSendLink(BitcoinNetwork.regtest))
        .thenAnswer((_) async => const Ok(_available));
    attach();
    links.walletsReady();
    source.add('bitcoin:?sp=$address&amount=0.00012345');
    await tester.pumpAndSettle();

    expect(sends, hasLength(1));
    final args = sends.single;
    expect(args?.isSpMode, isTrue);
    final token = args?.claimRecipient?.call();
    expect(token?.selectedRequest?.address, address);
    verify(() => silent.validateSendLink(address, BitcoinNetwork.regtest))
        .called(1);
    verify(() => silent.canReceiveSendLink(BitcoinNetwork.regtest)).called(1);
    expect(token?.selectedRequest?.network, BitcoinNetwork.regtest);
    expect(token?.selectedRequest?.amountSat, 12345);
    expect(await token?.recheckRail?.call(), isTrue);
    verify(() => silent.canReceiveSendLink(BitcoinNetwork.regtest)).called(1);
    verifyNever(() => silent.canReceiveSendLink(BitcoinNetwork.testnet));
    expect(token?.admitPublication(), isTrue);
  });

  testWidgets(
    'SP deduplicates scheme, body case and alias without changing the BWK input',
    (tester) async {
      await mount(tester);
      attach();
      links.walletsReady();
      final upper = _tsp.toUpperCase();
      when(() => silent.validateSendLink(upper, BitcoinNetwork.testnet))
          .thenAnswer((_) async => const Ok(null));
      source.add(
        'BITCOIN:${_bitcoin.toUpperCase()}?TSP=$upper&amount=0.00012345&label=%0APublic%20label',
      );
      await tester.pumpAndSettle();
      final token = sends.single?.claimRecipient?.call();
      expect(token?.input, upper);
      verify(() => silent.validateSendLink(upper, BitcoinNetwork.testnet))
          .called(1);
      expect(await token?.recheckRail?.call(), isTrue);
      expect(token?.admitPublication(), isTrue);
      router.pop();
      await tester.pumpAndSettle();
      source.add(_link);
      await tester.pumpAndSettle();
      expect(sends, hasLength(1));
      verifyNever(() => silent.validateSendLink(_tsp, BitcoinNetwork.testnet));
      await tester.pump(const Duration(seconds: 2));
      source.add(_link);
      await tester.pumpAndSettle();
      expect(sends, hasLength(2));
      expect(sends.last?.claimRecipient?.call()?.input, _tsp);
    },
  );

  testWidgets('SP wins, with a canonical duplicate across alias and rail', (
    tester,
  ) async {
    final console = <String>[];
    final previousPrint = debugPrint;
    debugPrint = (message, {wrapWidth}) {
      if (message != null) console.add(message);
    };
    addTearDown(() => debugPrint = previousPrint);
    await mount(tester);
    attach();
    links.walletsReady();
    source
      ..add(_link)
      ..add(_tspAlias);
    await tester.pumpAndSettle();
    final args = sends.single;
    expect(args?.isSpMode, isTrue);
    final claim = args?.claimRecipient?.call();
    expect(claim?.selectedRequest?.address, _tsp);
    expect(claim?.selectedRequest?.amountSat, 12345);
    expect(claim?.selectedRequest?.label, isEmpty);
    expect(claim?.selectedRequest?.uri, isEmpty);
    expect(await claim?.recheckRail?.call(), isTrue);
    final clock = tester.binding.clock;
    final published = clock.now();
    expect(claim?.admitPublication(), isTrue);

    router.pop();
    await tester.pumpAndSettle();
    when(() => silent.canReceiveSendLink(BitcoinNetwork.testnet))
        .thenAnswer((_) async => const Ok(_absent));
    await tester.pump(
      const Duration(milliseconds: 1999) - clock.now().difference(published),
    );
    source.add(_tspAlias);
    await tester.pump();
    expect(sends, hasLength(1));
    await tester.pump(const Duration(milliseconds: 1));
    source.add(_tspAlias);
    await tester.pumpAndSettle();
    expect(sends, hasLength(2));
    expect(sends.last?.isSpMode, isFalse);
    final fallback = sends.last?.claimRecipient?.call();
    expect(fallback?.selectedRequest?.address, _bitcoin);
    expect(fallback?.selectedRequest?.amountSat, 12345);
    expect(fallback?.selectedRequest?.label, 'Public label');
    expect(fallback?.selectedRequest?.lightning, isEmpty);
    expect(await fallback?.recheckRail?.call(), isTrue);
    expect(fallback?.admitPublication(), isTrue);
    verifyNever(silent.refresh);
    for (final value in [_tsp, _bitcoin, '12345', 'Public label', _link]) {
      expect(console.join('\n'), isNot(contains(value)));
      expect(args.toString(), isNot(contains(value)));
      expect(sends.last.toString(), isNot(contains(value)));
    }
  });

  testWidgets(
    'an inconclusive recheck waits and never publishes a stale fallback',
    (tester) async {
      await mount(tester);
      attach();
      links.walletsReady();
      when(() => silent.canReceiveSendLink(BitcoinNetwork.testnet))
          .thenAnswer((_) async => const Ok(_absent));
      source.add(_link);
      await tester.pumpAndSettle();
      final args = sends.single;
      expect(args?.isSpMode, isFalse);
      final token = args?.claimRecipient?.call();
      expect(token, isNotNull);
      when(() => silent.canReceiveSendLink(BitcoinNetwork.testnet)).thenAnswer(
        (_) async => const Err(SilentSessionBusy('config reread pending')),
      );
      final reread = token?.recheckRail?.call();
      var settled = false;
      unawaited(
        reread?.then<void>((_) {
          settled = true;
        }),
      );
      await tester.pumpAndSettle();
      expect(settled, isFalse);
      when(() => silent.canReceiveSendLink(BitcoinNetwork.testnet))
          .thenAnswer((_) async => const Ok(_available));
      configuration.add(SilentSendLinkChange.configuration);
      expect(await reread, isFalse);
      expect(token?.admitPublication(), isFalse);
      expect(sends, hasLength(1));
    },
  );

  testWidgets(
    'a wallet revoke signal kills a suspended preflight even if its snapshot returns available',
    (tester) async {
      await mount(tester);
      attach();
      links.walletsReady();
      final read =
          Completer<Result<SilentSendLinkAvailability, SilentFailure>>();
      when(() => silent.canReceiveSendLink(BitcoinNetwork.testnet))
          .thenAnswer((_) => read.future);
      source.add(_link);
      await tester.pumpAndSettle();
      verify(() => silent.canReceiveSendLink(BitcoinNetwork.testnet)).called(1);
      configuration.add(SilentSendLinkChange.revocation);
      configuration.add(SilentSendLinkChange.configuration);
      read.complete(const Ok(_available));
      await tester.pumpAndSettle();
      expect(sends, isEmpty);
    },
  );

  testWidgets('a changed local decision revokes rather than switching rail', (
    tester,
  ) async {
    await mount(tester);
    attach();
    links.walletsReady();
    source.add(_link);
    await tester.pumpAndSettle();
    final args = sends.single;
    expect(args?.isSpMode, isTrue);
    final recipient = args?.claimRecipient?.call();
    expect(recipient, isNotNull);
    when(() => silent.canReceiveSendLink(BitcoinNetwork.testnet))
        .thenAnswer((_) async => const Ok(_absent));
    expect(await recipient?.recheckRail?.call(), isFalse);
    expect(recipient?.admitPublication(), isFalse);
    expect(sends, hasLength(1));
  });

  testWidgets(
    'revocation during selection and after deletion is never fallback',
    (tester) async {
      await mount(tester);
      attach();
      links.walletsReady();
      final suspended =
          Completer<Result<SilentSendLinkAvailability, SilentFailure>>();
      when(() => silent.canReceiveSendLink(BitcoinNetwork.testnet))
          .thenAnswer((_) => suspended.future);
      source.add(_link);
      await tester.pumpAndSettle();
      verify(() => silent.canReceiveSendLink(BitcoinNetwork.testnet)).called(1);
      suspended.complete(const Ok(SilentSendLinkAvailability.revoked));
      await tester.pumpAndSettle();
      expect(sends, isEmpty);
      source.add(_tspAlias);
      await tester.pumpAndSettle();
      expect(sends, isEmpty);
      expect(find.text('Wallet'), findsOneWidget);
      verifyNever(silent.refresh);
    },
  );

  for (final (encoded, decoded) in [
    ('A+B', 'A+B'),
    ('A%2BB', 'A+B'),
    ('A%20B', 'A B'),
  ]) {
    testWidgets('fallback label decodes once: $encoded', (tester) async {
      await mount(tester);
      attach();
      links.walletsReady();
      when(() => silent.canReceiveSendLink(BitcoinNetwork.testnet))
          .thenAnswer((_) async => const Ok(_absent));
      source.add('$_fixture?%53P=$_tsp&%6Cabel=$encoded');
      await tester.pumpAndSettle();
      final token = sends.single?.claimRecipient?.call();
      expect(token?.selectedRequest?.label, decoded);
      expect(await token?.recheckRail?.call(), isTrue);
      expect(token?.admitPublication(), isTrue);
    });
  }

  testWidgets('leaving visible Home revokes even before wallet readiness', (
    tester,
  ) async {
    await mount(tester);
    attach();
    source.add(_link);
    await tester.pumpAndSettle();
    expect(sends, isEmpty);
    router.go('/other');
    await tester.pumpAndSettle();
    router.go('/wallet');
    await tester.pumpAndSettle();
    links.walletsReady();
    await tester.pumpAndSettle();
    expect(sends, isEmpty);
  });

  testWidgets(
    'error or loading never falls back, but a later observation resumes',
    (tester) async {
      await mount(tester);
      attach();
      links.walletsReady();
      final reading =
          Completer<Result<SilentSendLinkAvailability, SilentFailure>>();
      when(() => silent.canReceiveSendLink(BitcoinNetwork.testnet))
          .thenAnswer((_) => reading.future);
      source.add(_link);
      await tester.pumpAndSettle();
      expect(sends, isEmpty);
      reading.complete(const Err(SilentSessionBusy('configuration unread')));
      await tester.pumpAndSettle();
      expect(sends, isEmpty);
      when(() => silent.canReceiveSendLink(BitcoinNetwork.testnet))
          .thenAnswer((_) async => const Ok(_available));
      configuration.add(SilentSendLinkChange.configuration);
      await tester.pumpAndSettle();
      expect(sends.single?.isSpMode, isTrue);
      verifyNever(silent.refresh);
    },
  );

  testWidgets(
    'invalid SP, malformed or wrong-network Bitcoin, and no repli stay home',
    (tester) async {
      await mount(tester);
      attach();
      links.walletsReady();
      for (final body in ['address', '1BoatSLRHtKNngkdXEeobR76b53LETtpyT']) {
        source.add('bitcoin:$body?sp=$_tsp');
        await tester.pumpAndSettle();
        expect(sends, isEmpty);
      }
      verifyNever(() => silent.canReceiveSendLink(BitcoinNetwork.testnet));
      when(() => silent.validateSendLink(_tsp, BitcoinNetwork.testnet))
          .thenAnswer((_) async => const Err(SilentInvalidAddress('invalid')));
      source.add(_link);
      await tester.pumpAndSettle();
      expect(sends, isEmpty);
      verifyNever(() => silent.canReceiveSendLink(BitcoinNetwork.testnet));
      when(() => silent.validateSendLink(_tsp, BitcoinNetwork.testnet))
          .thenAnswer((_) async => const Ok(null));
      when(() => silent.canReceiveSendLink(BitcoinNetwork.testnet))
          .thenAnswer((_) async => const Ok(_absent));
      source.add('bitcoin:?tsp=$_tsp');
      await tester.pumpAndSettle();
      expect(sends, isEmpty);
    },
  );

  for (final event in [
    'root modal',
    'shell modal',
    'page',
    'backup',
    'foreground',
    'network',
  ]) {
    testWidgets('$event round trip revokes a pending selection', (
      tester,
    ) async {
      await mount(tester);
      attach();
      links.walletsReady();
      useAppliedNetwork = true;
      await links.applyWalletNetwork(
        () async => NetworkEnv.testnet,
        changingNetwork: false,
      );
      final reading =
          Completer<Result<SilentSendLinkAvailability, SilentFailure>>();
      when(() => silent.canReceiveSendLink(BitcoinNetwork.testnet))
          .thenAnswer((_) => reading.future);
      source.add(_link);
      await tester.pumpAndSettle();
      verify(() => silent.canReceiveSendLink(BitcoinNetwork.testnet)).called(1);

      switch (event) {
        case 'root modal' || 'shell modal':
          final root = event == 'root modal';
          unawaited(
            showDialog<void>(
              context: home,
              useRootNavigator: root,
              builder: (_) => const Dialog(child: Text('Revoking modal')),
            ),
          );
          await tester.pumpAndSettle();
          expect(find.text('Revoking modal'), findsOneWidget);
          Navigator.of(home, rootNavigator: root).pop();
          await tester.pumpAndSettle();
        case 'page':
          router.go('/other');
          await tester.pumpAndSettle();
          router.go('/wallet');
          await tester.pumpAndSettle();
        case 'backup':
          backup = true;
          links.admissionChanged();
          backup = false;
        case 'foreground':
          foreground = false;
          links.leftForeground();
          foreground = true;
        case 'network':
          final intermediate = Completer<NetworkEnv>();
          final finalRefresh = Completer<NetworkEnv>();
          final first = links.applyWalletNetwork(
            () => intermediate.future,
            changingNetwork: true,
          );
          final last = links.applyWalletNetwork(
            () => finalRefresh.future,
            changingNetwork: true,
          );
          expect(links.appliedNetwork, isNull);
          intermediate.complete(NetworkEnv.mainnet);
          await first;
          expect(links.appliedNetwork, isNull);
          finalRefresh.complete(NetworkEnv.testnet);
          await last;
          expect(links.appliedNetwork, NetworkEnv.testnet);
      }
      reading.complete(const Ok(_available));
      links.admissionChanged();
      await tester.pumpAndSettle();
      expect(sends, isEmpty);
      expect(find.text('Wallet'), findsOneWidget);
    });
  }

  testWidgets('a modal invalidates a recheck in the owning Send occurrence', (
    tester,
  ) async {
    await mount(tester);
    attach();
    links.walletsReady();
    source.add(_link);
    await tester.pumpAndSettle();
    final recipient = sends.single?.claimRecipient?.call();
    expect(recipient, isNotNull);
    final local =
        Completer<Result<SilentSendLinkAvailability, SilentFailure>>();
    when(() => silent.canReceiveSendLink(BitcoinNetwork.testnet))
        .thenAnswer((_) => local.future);
    final recheck = recipient?.recheckRail?.call();
    final send = tester.element(find.text('Send draft'));
    unawaited(
      showDialog<void>(
        context: send,
        builder: (_) => const Dialog(child: Text('Send modal')),
      ),
    );
    await tester.pumpAndSettle();
    Navigator.of(send).pop();
    await tester.pumpAndSettle();
    local.complete(const Ok(_available));
    expect(await recheck, isFalse);
    expect(recipient?.admitPublication(), isFalse);
  });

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
