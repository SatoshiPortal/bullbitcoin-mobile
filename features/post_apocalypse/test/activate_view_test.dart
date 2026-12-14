import 'dart:async';

import 'package:apocalypse/apocalypse.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hashcover/hashcover.dart';
import 'package:material_ui/material_ui.dart';
import 'package:post_apocalypse/post_apocalypse.dart';
import 'package:post_apocalypse/src/post_apocalypse_feature.dart';
import 'package:preferences/preferences.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/secrets.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

class _Wallet extends Fake implements HashcoverWallet {
  @override
  Future<HashcoverBalance> balance() async =>
      HashcoverBalance(confirmedSat: BigInt.zero, pendingSat: BigInt.zero);

  @override
  Future<List<HashcoverTx>> transactions() async => const [];

  @override
  void dispose() {}
}

class _Apocalypse extends Fake implements Apocalypse {
  @override
  final ValueNotifier<ApocalypseState> state = ValueNotifier(
    const ApocalypseState(applies: true, on: false, lastSeen: null),
  );

  @override
  final ValueNotifier<bool> sendingOff = ValueNotifier(false);

  @override
  final ValueNotifier<bool> warningDismissed = ValueNotifier(false);

  void dispose() {
    state.dispose();
    sendingOff.dispose();
    warningDismissed.dispose();
  }
}

class _Fake implements PostApocalypse {
  @override
  final ValueNotifier<bool> activated = ValueNotifier<bool>(false);
  @override
  final ValueNotifier<int?> balanceSat = ValueNotifier<int?>(null);
  @override
  void rememberBalance(int? value) =>
      balanceSat.value = activated.value ? value : null;
  final HashcoverWallet _wallet = _Wallet();
  Future<Result<void, PostApocalypseFailure>> Function()? onAct;
  @override
  Future<Result<void, PostApocalypseFailure>> activate() async {
    final res =
        await (onAct?.call() ??
            Future.value(const Ok<void, PostApocalypseFailure>(null)));
    if (res is Ok) activated.value = true;
    return res;
  }

  @override
  Future<Result<HashcoverWallet, PostApocalypseFailure>> wallet() async =>
      Ok(_wallet);

  @override
  Future<Result<HashcoverWallet, PostApocalypseFailure>> syncedWallet() =>
      wallet();

  @override
  bool handedOut(String address) => false;
  @override
  Future<Fingerprint?> activatedFingerprint() async => null;

  @override
  Future<bool> anotherPhoneSigned() async => false;

  void dispose() {
    activated.dispose();
    balanceSat.dispose();
  }
}

class _Env extends Fake implements ActiveEnvironmentReader {
  @override
  Future<Result<Environment, PreferencesFailure>>
  readActiveEnvironment() async => const Ok(Environment.regtest);
}

void main() {
  testWidgets(
    'activates with busy state, inline error, and active wallet redirect',
    (t) async {
      final prev = SharedPreferencesAsyncPlatform.instance;
      SharedPreferencesAsyncPlatform.instance =
          InMemorySharedPreferencesAsync.empty();
      addTearDown(() => SharedPreferencesAsyncPlatform.instance = prev);
      final defaultReceive = PostApocalypseDefaultReceive(
        activeEnvironment: _Env(),
      );
      addTearDown(defaultReceive.dispose);
      final c = Completer<Result<void, PostApocalypseFailure>>();
      final f = _Fake()..onAct = () => c.future;
      final apocalypse = _Apocalypse();
      final router = GoRouter(
        initialLocation: '/',
        routes: [
          GoRoute(
            path: '/',
            builder: (ctx, _) => Scaffold(
              body: TextButton(
                onPressed: () => PostApocalypseNavigation.open(ctx),
                child: const Text('Open'),
              ),
            ),
          ),
          GoRoute(
            path: '/wallet',
            builder: (_, _) => const Text('Wallet Home'),
          ),
          ...postApocalypseRoutes(
            facade: f,
            defaultReceive: defaultReceive,
            apocalypse: apocalypse,
            refreshActivated: () async {},
            homePath: '/wallet',
          ),
        ],
      );
      addTearDown(() {
        f.dispose();
        apocalypse.dispose();
        router.dispose();
      });
      await t.pumpWidget(
        BullAmountScope(
          snapshot: const BullAmountSnapshot(
            unit: BitcoinUnit.sats,
            hideAmounts: false,
            isReady: true,
          ),
          writeUnit: (_) async => true,
          child: MaterialApp.router(
            theme: ThemeData(
              extensions: testBullExtensions,
              textTheme: testBullTypography.toTextTheme(),
            ),
            localizationsDelegates: bullUiLocalizationsDelegates,
            routerConfig: router,
          ),
        ),
      );
      await t.tap(find.text('Open'));
      await t.pumpAndSettle();
      final btn = find.text('Activate');
      expect(find.text('Post Quantum'), findsOneWidget);
      const body =
          "Creates the Post-Apocalypse wallet from your default wallet's recovery phrase. It pays with your usual ECC key until a quantum apocalypse is detected, then with post-quantum signatures.";
      expect(find.text(body), findsOneWidget);
      final ink = find.ancestor(of: btn, matching: find.byType(InkWell)).first;
      expect(t.getSize(ink).height, greaterThanOrEqualTo(48));
      await t.tap(btn);
      await t.pump();
      final spin = find.descendant(
        of: find.byType(BullButton),
        matching: find.byType(LinearProgressIndicator),
      );
      expect(spin, findsOneWidget);
      c.complete(const Err(PostApocalypseNoDefaultWallet()));
      await t.pumpAndSettle();
      const noDef = 'You need a default Bitcoin wallet first.';
      expect(find.text(noDef), findsOneWidget);
      for (final x in <PostApocalypseFailure>[
        const PostApocalypseUnsupportedNetwork(),
        PostApocalypseSecretFailure(const UseSecretFailure()),
        const PostApocalypsePreferencesFailure(),
        const PostApocalypseStorageFailure(),
      ]) {
        f.onAct = () async => Err<void, PostApocalypseFailure>(x);
        await t.tap(btn);
        await t.pumpAndSettle();
        const msg = 'Could not create the wallet. Try again.';
        expect(find.text(msg), findsOneWidget);
      }
      f.onAct = () async => const Ok<void, PostApocalypseFailure>(null);
      await t.tap(btn);
      await t.pumpAndSettle();
      expect(find.text('Wallet Home'), findsOneWidget);
      await t.pumpWidget(
        BullAmountScope(
          snapshot: const BullAmountSnapshot(
            unit: BitcoinUnit.sats,
            hideAmounts: false,
            isReady: true,
          ),
          writeUnit: (_) async => true,
          child: MaterialApp.router(
            locale: const Locale('fr'),
            theme: ThemeData(
              extensions: testBullExtensions,
              textTheme: testBullTypography.toTextTheme(),
            ),
            localizationsDelegates: bullUiLocalizationsDelegates,
            routerConfig: router,
          ),
        ),
      );
      router.go('/');
      await t.pumpAndSettle();
      await t.tap(find.text('Open'));
      await t.pumpAndSettle();
      expect(find.text('The Post-Apocalypse wallet is active.'), findsNothing);
      expect(find.text('Done'), findsNothing);
      expect(find.text('Post-Apocalypse'), findsOneWidget);
      expect(find.text('No transactions yet.'), findsOneWidget);
    },
  );

  Future<GoRouter> pumpActivate(
    WidgetTester t, {
    bool? Function()? dataBackupEnabled,
    Future<void> Function(BuildContext context)? openDataBackup,
    _Fake? facade,
    List<NavigatorObserver> observers = const [],
  }) async {
    final f = facade ?? _Fake();
    final apocalypse = _Apocalypse();
    final prev = SharedPreferencesAsyncPlatform.instance;
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    addTearDown(() => SharedPreferencesAsyncPlatform.instance = prev);
    final defaultReceive = PostApocalypseDefaultReceive(
      activeEnvironment: _Env(),
    );
    addTearDown(defaultReceive.dispose);
    final router = GoRouter(
      initialLocation: '/',
      observers: observers,
      routes: [
        GoRoute(
          path: '/',
          builder: (ctx, _) => Scaffold(
            body: TextButton(
              onPressed: () => PostApocalypseNavigation.open(ctx),
              child: const Text('Open'),
            ),
          ),
        ),
        GoRoute(path: '/wallet', builder: (_, _) => const Text('Wallet Home')),
        ...postApocalypseRoutes(
          facade: f,
          defaultReceive: defaultReceive,
          apocalypse: apocalypse,
          refreshActivated: () async {},
          homePath: '/wallet',
          dataBackupEnabled: dataBackupEnabled,
          openDataBackup: openDataBackup,
        ),
      ],
    );
    addTearDown(() {
      if (facade == null) f.dispose();
      apocalypse.dispose();
      router.dispose();
    });
    await t.pumpWidget(
      BullAmountScope(
        snapshot: const BullAmountSnapshot(
          unit: BitcoinUnit.sats,
          hideAmounts: false,
          isReady: true,
        ),
        writeUnit: (_) async => true,
        child: MaterialApp.router(
          theme: ThemeData(
            extensions: testBullExtensions,
            textTheme: testBullTypography.toTextTheme(),
          ),
          localizationsDelegates: bullUiLocalizationsDelegates,
          routerConfig: router,
        ),
      ),
    );
    await t.tap(find.text('Open'));
    await t.pumpAndSettle();
    return router;
  }

  testWidgets(
    'Data backup off shows sheet; Turn on opens after pop then continues; Not now continues without opening',
    (t) async {
      const title = 'Lower fees with Data backup';
      const body =
          'Turn on Data backup and post-quantum payments from this wallet cost about 5 times less. Without it they still work, at the normal post-quantum fee.';
      final events = <String>[];
      final openDone = Completer<void>();
      bool? enabled;
      final f = _Fake()
        ..onAct = () async {
          enabled = false;
          return const Ok<void, PostApocalypseFailure>(null);
        };
      addTearDown(f.dispose);
      await pumpActivate(
        t,
        facade: f,
        observers: [_PopRecorder(events)],
        dataBackupEnabled: () => enabled,
        openDataBackup: (ctx) {
          expect(ctx.mounted, isTrue);
          events.add('open');
          return openDone.future;
        },
      );
      expect(enabled, isNull);
      await t.tap(find.text('Activate'));
      await t.pumpAndSettle();

      expect(find.text(title), findsOneWidget);
      expect(find.text(body), findsOneWidget);
      final turnOnBtn = find.text('Turn on Data backup');
      final notNowBtn = find.text('Not now');
      expect(turnOnBtn, findsOneWidget);
      expect(notNowBtn, findsOneWidget);
      expect(
        t
            .getSize(
              find
                  .ancestor(of: turnOnBtn, matching: find.byType(InkWell))
                  .first,
            )
            .height,
        greaterThanOrEqualTo(48),
      );
      expect(
        t
            .getSize(
              find
                  .ancestor(of: notNowBtn, matching: find.byType(InkWell))
                  .first,
            )
            .height,
        greaterThanOrEqualTo(48),
      );

      events.clear();
      await t.tap(turnOnBtn);
      await t.pumpAndSettle();
      expect(find.text(title), findsNothing);
      expect(events, ['pop', 'open']);
      expect(find.text('Wallet Home'), findsNothing);

      openDone.complete();
      await t.pumpAndSettle();
      expect(find.text('Wallet Home'), findsOneWidget);

      var openCalls = 0;
      await pumpActivate(
        t,
        dataBackupEnabled: () => false,
        openDataBackup: (_) async => openCalls++,
      );
      await t.tap(find.text('Activate'));
      await t.pumpAndSettle();
      expect(find.text(title), findsOneWidget);
      await t.tap(find.text('Not now'));
      await t.pumpAndSettle();
      expect(find.text(title), findsNothing);
      expect(openCalls, 0);
      expect(find.text('Wallet Home'), findsOneWidget);

      final gone = Completer<void>();
      final router = await pumpActivate(
        t,
        dataBackupEnabled: () => false,
        openDataBackup: (ctx) {
          ctx.go('/');
          return gone.future;
        },
      );
      await t.tap(find.text('Activate'));
      await t.pumpAndSettle();
      await t.tap(find.text('Turn on Data backup'));
      await t.pumpAndSettle();
      gone.complete();
      await t.pumpAndSettle();
      expect(router.state.matchedLocation, '/');
    },
  );

  testWidgets('Data backup on or null inputs show no sheet and continue', (
    t,
  ) async {
    const title = 'Lower fees with Data backup';
    for (final enabled in <bool? Function()?>[() => true, null, () => null]) {
      var openCalls = 0;
      await pumpActivate(
        t,
        dataBackupEnabled: enabled,
        openDataBackup: (_) async => openCalls++,
      );
      await t.tap(find.text('Activate'));
      await t.pumpAndSettle();
      expect(find.text(title), findsNothing);
      expect(openCalls, 0);
      expect(find.text('Wallet Home'), findsOneWidget);
    }

    await pumpActivate(t, dataBackupEnabled: () => false);
    await t.tap(find.text('Activate'));
    await t.pumpAndSettle();
    expect(find.text(title), findsNothing);
    expect(find.text('Wallet Home'), findsOneWidget);
  });
}

class _PopRecorder extends NavigatorObserver {
  final List<String> events;
  _PopRecorder(this.events);
  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    events.add('pop');
  }
}
