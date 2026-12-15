import 'dart:async';
import 'dart:io';

import 'package:apocalypse/apocalypse.dart';
import 'package:bb_mobile/apocalypse_gate.dart';
import 'package:bb_mobile/locator.dart';
import 'package:bb_mobile/overview_router.dart';
import 'package:bb_mobile/router.dart';
import 'package:bull_ui/bull_ui.dart' show bullUiLocalizationsDelegates;
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:overview/overview.dart';
import 'package:post_apocalypse/post_apocalypse.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/secrets.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:sync/sync.dart';

import 'features/overview/support/overview_home_harness.dart';

const _btc = 'wpkh([73c5da0a/84h/1h/0h]):regtest';
const _liq = 'elwpkh([73c5da0a/84h/1h/0h]):regtest';

class _RealHttpOverrides extends HttpOverrides {}

class _FakeApoc extends Fake implements Apocalypse {
  @override
  final ValueNotifier<ApocalypseState> state = ValueNotifier(
    const ApocalypseState.initial(),
  );
  @override
  final ValueNotifier<bool> sendingOff = ValueNotifier(false);
  @override
  ValueNotifier<bool> get receivingOff => sendingOff;
  @override
  final ValueNotifier<bool> warningDismissed = ValueNotifier(false);
  @override
  void dismissWarning() => warningDismissed.value = true;
  @override
  Future<bool> sendingOffNow() async => sendingOff.value;
  void dispose() {
    state.dispose();
    sendingOff.dispose();
    warningDismissed.dispose();
  }
}

class _PrepApoc extends Fake implements Apocalypse {
  @override
  final ValueNotifier<bool> sendingOff = ValueNotifier(false);
  @override
  final ValueNotifier<bool> receivingOff = ValueNotifier(true);
  void dispose() {
    sendingOff.dispose();
    receivingOff.dispose();
  }
}

class _FakePa extends Fake implements PostApocalypse {
  @override
  final ValueNotifier<bool> activated = ValueNotifier(false);
  final handed = <String>{};
  @override
  bool handedOut(String address) => handed.contains(address);
  void dispose() => activated.dispose();
}

(_FakeApoc, _FakePa) _bindScope() {
  final apoc = _FakeApoc();
  final pa = _FakePa();
  locator
    ..pushNewScope()
    ..registerSingleton<Apocalypse>(apoc)
    ..registerSingleton<PostApocalypse>(pa);
  addTearDown(() async {
    await locator.popScope();
    apoc.dispose();
    pa.dispose();
  });
  return (apoc, pa);
}

Future<Object? Function()> _mountSwapApp(WidgetTester t, Widget home) async {
  Object? extra;
  final router = GoRouter(
    initialLocation: '/',
    routes: [
      GoRoute(path: '/', builder: (_, _) => home),
      GoRoute(
        name: 'swap',
        path: '/swap',
        builder: (_, s) {
          extra = s.extra;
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
  return () => extra;
}

void main() {
  test('policy allows off and only handed-out BTC outputs on', () async {
    final apoc = _FakeApoc();
    final pa = _FakePa()..handed.addAll(['bc1pa1', 'bc1pa2']);
    addTearDown(() {
      apoc.dispose();
      pa.dispose();
    });
    final p = ApocalypseSigningPolicy(apocalypse: apoc, postApocalypse: pa);
    Future<bool> ok(Network n, List<String> a) =>
        p.allows(walletId: 'w', network: n, outputAddresses: a);
    expect(
      [
        await ok(BitcoinNetwork.regtest, const ['x']),
        await ok(BitcoinNetwork.regtest, const []),
        await ok(LiquidNetwork.regtest, const []),
      ],
      [true, true, true],
    );
    apoc.sendingOff.value = true;
    expect(
      [
        await ok(BitcoinNetwork.regtest, const ['bc1pa1', 'bc1pa2']),
        await ok(BitcoinNetwork.regtest, const ['bc1pa1', 'bad']),
        await ok(BitcoinNetwork.regtest, const []),
        await ok(LiquidNetwork.regtest, const []),
        await ok(LiquidNetwork.regtest, const ['bc1pa1']),
      ],
      [true, false, false, false, false],
    );
  });

  Future<bool> freshPolicyAllowsWithStalledCanary({
    required bool savedOn,
    bool openFirst = true,
  }) => HttpOverrides.runZoned(() async {
    final prev = SharedPreferencesAsyncPlatform.instance;
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    addTearDown(() => SharedPreferencesAsyncPlatform.instance = prev);
    await SharedPreferencesAsync().setBool('apocalypse.on', savedOn);

    final hit = Completer<void>();
    final gate = Completer<void>();
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() async {
      if (!gate.isCompleted) gate.complete();
      await server.close(force: true);
    });
    server.listen((r) async {
      if (!hit.isCompleted) hit.complete();
      await gate.future;
      r.response
        ..statusCode = HttpStatus.ok
        ..write(savedOn ? '1' : '0');
      unawaited(r.response.close());
    });

    final apoc = Apocalypse.open(
      applies: () async => true,
      url: 'http://127.0.0.1:${server.port}/status',
    );
    final pa = _FakePa();
    addTearDown(pa.dispose);
    final policy = ApocalypseSigningPolicy(
      apocalypse: apoc,
      postApocalypse: pa,
    );
    Future<ApocalypseState>? opening;
    if (openFirst) {
      opening = apoc.opened();
      await hit.future;
    }
    final allowed = await policy.allows(
      walletId: 'w',
      network: BitcoinNetwork.regtest,
      outputAddresses: const ['bc1qnotpa'],
    );
    gate.complete();
    if (opening != null) await opening;
    return allowed;
  }, createHttpClient: _RealHttpOverrides().createHttpClient);

  test('policy refuses ECC payment on fresh instance with saved on and stalled canary', () async {
    expect(await freshPolicyAllowsWithStalledCanary(savedOn: true), isFalse);
  });

  test('policy allows ECC payment on fresh instance with saved off and stalled canary', () async {
    expect(await freshPolicyAllowsWithStalledCanary(savedOn: false), isTrue);
  });

  test(
    'policy refuses ECC payment on fresh instance without prior call',
    () async {
      expect(
        await freshPolicyAllowsWithStalledCanary(
          savedOn: true,
          openFirst: false,
        ),
        isFalse,
      );
    },
  );

  testWidgets('withApocalypseWarning offers Migrate only when funded+active', (
    t,
  ) async {
    final (apoc, pa) = _bindScope();
    apoc.state.value = const ApocalypseState(applies: true, on: true);
    final home = OverviewHomeHarness();
    locator.registerSingleton<OverviewHomeController>(home.controller);
    addTearDown(() => t.runAsync(home.close));
    home.source.publish(
      snapshot(OverviewCatalogueStatus.ready, [
        homeWallet(_btc, isDefault: true, balanceSat: 0),
        homeWallet(
          _liq,
          network: LiquidNetwork.regtest,
          isDefault: true,
          balanceSat: 5000,
        ),
      ]),
    );
    await t.runAsync(flushEvents);
    final extra = await _mountSwapApp(
      t,
      AppRouter.withApocalypseWarning(const Scaffold(body: Text('H'))),
    );
    await t.pumpAndSettle();
    expect(find.text('Quantum apocalypse detected'), findsOneWidget);
    expect(find.text('Migrate wallet'), findsNothing);
    pa.activated.value = true;
    await t.pumpAndSettle();
    expect(find.text('Migrate wallet'), findsNothing);
    home.source.publish(
      snapshot(OverviewCatalogueStatus.ready, [
        homeWallet(_btc, isDefault: true, balanceSat: 12000),
      ]),
    );
    await t.runAsync(flushEvents);
    await t.pumpAndSettle();
    await t.tap(find.text('Migrate wallet'));
    await t.pumpAndSettle();
    expect(extra(), (
      fromWalletId: _btc,
      toWalletId: 'post_apocalypse',
      max: true,
      review: true,
    ));
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'wallet notice offers Migrate only for funded default BTC+active',
    (t) async {
      final (apoc, pa) = _bindScope();
      apoc.sendingOff.value = true;
      final cases = ValueNotifier((
        id: _btc,
        net: BitcoinNetwork.regtest as Network,
        d: true,
        sat: BigInt.zero,
      ));
      addTearDown(cases.dispose);
      final extra = await _mountSwapApp(
        t,
        ValueListenableBuilder(
          valueListenable: cases,
          builder: (c, v, _) => Scaffold(
            body: OverviewRouter.sendingOffNoticeForWallet(
              c,
              key: WalletKey(id: v.id, network: v.net),
              signer: WalletSigner.local,
              isDefault: v.d,
              balanceSat: v.sat,
            ),
          ),
        ),
      );
      expect(
        find.textContaining('Sending and receiving are off.'),
        findsOneWidget,
      );
      expect(find.text('Migrate wallet'), findsNothing);
      pa.activated.value = true;
      for (final v in [
        (
          id: _btc,
          net: BitcoinNetwork.regtest as Network,
          d: true,
          sat: BigInt.zero,
        ),
        (
          id: 'sec',
          net: BitcoinNetwork.regtest as Network,
          d: false,
          sat: BigInt.from(5000),
        ),
        (
          id: _liq,
          net: LiquidNetwork.regtest as Network,
          d: true,
          sat: BigInt.from(7000),
        ),
      ]) {
        cases.value = v;
        await t.pump();
        expect(find.text('Migrate wallet'), findsNothing);
      }
      cases.value = (
        id: _btc,
        net: BitcoinNetwork.regtest,
        d: true,
        sat: BigInt.from(9000),
      );
      await t.pump();
      await t.tap(find.text('Migrate wallet'));
      await t.pumpAndSettle();
      expect(extra(), (
        fromWalletId: _btc,
        toWalletId: 'post_apocalypse',
        max: true,
        review: true,
      ));
    },
  );

  testWidgets(
    'wallet notice in preparation shows Receiving is off with Migrate for funded default Bitcoin wallet and no notice for Liquid',
    (t) async {
      final apoc = _PrepApoc();
      final pa = _FakePa()..activated.value = true;
      locator
        ..pushNewScope()
        ..registerSingleton<Apocalypse>(apoc)
        ..registerSingleton<PostApocalypse>(pa);
      addTearDown(() async {
        await locator.popScope();
        apoc.dispose();
        pa.dispose();
      });

      final cases = ValueNotifier((
        id: _btc,
        net: BitcoinNetwork.regtest as Network,
        d: true,
        sat: BigInt.from(9000),
      ));
      addTearDown(cases.dispose);
      final extra = await _mountSwapApp(
        t,
        ValueListenableBuilder(
          valueListenable: cases,
          builder: (c, v, _) => Scaffold(
            body: OverviewRouter.sendingOffNoticeForWallet(
              c,
              key: WalletKey(id: v.id, network: v.net),
              signer: WalletSigner.local,
              isDefault: v.d,
              balanceSat: v.sat,
            ),
          ),
        ),
      );
      expect(
        find.text(
          'Receiving is off. Apocalypse mode is on, so new coins go to your Post-Apocalypse wallet. Move its coins to your Post-Apocalypse wallet.',
        ),
        findsOneWidget,
      );
      expect(find.text('Migrate wallet'), findsOneWidget);

      cases.value = (
        id: _liq,
        net: LiquidNetwork.regtest,
        d: true,
        sat: BigInt.from(7000),
      );
      await t.pump();
      expect(find.byType(SendingOffNotice), findsNothing);
      expect(find.text('Migrate wallet'), findsNothing);

      cases.value = (
        id: _btc,
        net: BitcoinNetwork.regtest,
        d: true,
        sat: BigInt.from(9000),
      );
      await t.pump();
      await t.tap(find.text('Migrate wallet'));
      await t.pumpAndSettle();
      expect(extra(), (
        fromWalletId: _btc,
        toWalletId: 'post_apocalypse',
        max: true,
        review: true,
      ));
    },
  );
}
