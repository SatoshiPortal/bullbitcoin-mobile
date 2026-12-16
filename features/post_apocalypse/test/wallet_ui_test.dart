import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:address_view/address_view.dart';
import 'package:address_view/routes.dart';
import 'package:apocalypse/apocalypse.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/pages.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hashcover/hashcover.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:material_ui/material_ui.dart';
import 'package:post_apocalypse/post_apocalypse.dart';
import 'package:post_apocalypse/src/home_card.dart';
import 'package:post_apocalypse/src/post_apocalypse_feature.dart';
import 'package:post_apocalypse/src/post_apocalypse_l10n.dart';
import 'package:post_apocalypse/src/send_view.dart';
import 'package:post_apocalypse/src/wallet_view.dart';
import 'package:preferences/preferences.dart' hide Language;
import 'package:primitives/primitives.dart';
import 'package:secrets/secrets.dart';
import 'package:secrets/testing.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

const _k1 =
    '0123456789abcdef0123456789abcdef0123456789abcdef'
    '0123456789abcdef0123456789abcdef0123456789abcdef';

Finder _barTitle(String text) => find.text(text.toUpperCase());

class _UnusedElectrum implements PostApocalypseElectrum {
  @override
  Future<Result<T, PostApocalypseFailure>> run<T>({
    required BitcoinNetwork network,
    required Future<T> Function(ElectrumConnection connection) operation,
  }) async => const Err(PostApocalypseSyncFailure());
}

class _FakeWallet extends Fake implements HashcoverWallet {
  HashcoverBalance currentBalance = HashcoverBalance(
    confirmedSat: BigInt.from(1000),
    pendingSat: BigInt.from(500),
  );
  List<HashcoverTx> txs = const [];
  String address = 'bcrt1qpostapocalypse00000000000000000000';
  int nextAddressCalls = 0;

  @override
  Future<String> shrincsPublicKeyHex() async => _k1;
  @override
  Future<CounterState> counterState() async => const CounterState.unknown();
  @override
  Future<BigInt> statefulCapacity() async => BigInt.from(256);

  @override
  Future<HashcoverBalance> balance() async => currentBalance;

  @override
  Future<List<HashcoverTx>> transactions() async => txs;

  @override
  Future<String> nextAddress() async {
    nextAddressCalls++;
    return address;
  }

  @override
  void dispose() {}
}

class _FakePostApocalypse implements PostApocalypse {
  @override
  final ValueNotifier<bool> activated = ValueNotifier<bool>(false);
  @override
  final ValueNotifier<int?> balanceSat = ValueNotifier<int?>(null);
  @override
  void rememberBalance(int? value) =>
      balanceSat.value = activated.value ? value : null;
  final _FakeWallet fakeWallet;
  Future<Result<HashcoverWallet, PostApocalypseFailure>> Function()? onWallet;
  Future<Result<HashcoverWallet, PostApocalypseFailure>> Function()? onSynced;
  int syncedCalls = 0;

  _FakePostApocalypse(this.fakeWallet);

  @override
  Future<Result<void, PostApocalypseFailure>> activate() async =>
      const Ok<void, PostApocalypseFailure>(null);

  @override
  Future<Result<HashcoverWallet, PostApocalypseFailure>> wallet() async =>
      await (onWallet?.call() ?? Future.value(Ok(fakeWallet)));

  @override
  Future<Result<HashcoverWallet, PostApocalypseFailure>> syncedWallet() async {
    syncedCalls++;
    return await (onSynced?.call() ?? Future.value(Ok(fakeWallet)));
  }

  @override
  bool handedOut(String address) => false;
  @override
  Future<Fingerprint?> activatedFingerprint() async => null;

  bool otherPhoneSigned = false;
  @override
  Future<bool> anotherPhoneSigned() async => otherPhoneSigned;

  void dispose() {
    activated.dispose();
    balanceSat.dispose();
  }
}

class _FakeApocalypse extends Fake implements Apocalypse {
  @override
  final ValueNotifier<ApocalypseState> state = ValueNotifier(
    const ApocalypseState(applies: true, on: false, lastSeen: null),
  );

  @override
  final ValueNotifier<bool> sendingOff = ValueNotifier(false);

  @override
  Future<ApocalypseState> refresh() async => state.value;

  Future<void> _set(bool on) async {
    state.value = ApocalypseState(applies: true, on: on, lastSeen: null);
    sendingOff.value = on;
  }

  @override
  Future<void> turnOff() => _set(false);
  @override
  Future<void> turnOn() => _set(true);
  void dispose() {
    state.dispose();
    sendingOff.dispose();
  }
}

class _FakeEnv extends Fake implements ActiveEnvironmentReader {
  @override
  Future<Result<Environment, PreferencesFailure>>
  readActiveEnvironment() async => const Ok(Environment.regtest);
}

class _Env extends Fake implements ActiveEnvironmentReader {
  @override
  Future<Result<Environment, PreferencesFailure>>
  readActiveEnvironment() async => const Ok(Environment.regtest);
}

Widget _wrapApp({GoRouter? router, Widget? home}) {
  final theme = ThemeData(
    extensions: testBullExtensions,
    textTheme: testBullTypography.toTextTheme(),
  );
  return BullAmountScope(
    snapshot: const BullAmountSnapshot(
      unit: BitcoinUnit.sats,
      hideAmounts: false,
      isReady: true,
    ),
    writeUnit: (_) async => true,
    child: router != null
        ? MaterialApp.router(
            theme: theme,
            localizationsDelegates: const [
              AddressViewLocalizations.delegate,
              ...bullUiLocalizationsDelegates,
            ],
            routerConfig: router,
          )
        : MaterialApp(
            theme: theme,
            localizationsDelegates: const [
              AddressViewLocalizations.delegate,
              ...bullUiLocalizationsDelegates,
            ],
            home: home,
          ),
  );
}

const _testCardBgBytes =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAAC0lEQVR4nGNgAAIAAAUAAXpeqz8AAAAASUVORK5CYII=';

final _testCardBg = MemoryImage(base64Decode(_testCardBgBytes));

GoRouter _buildRouter(
  _FakePostApocalypse facade,
  PostApocalypseDefaultReceive defaultReceive,
  _FakeApocalypse apocalypse, {
  WidgetBuilder? homeBuilder,
  List<GoRoute> extraRoutes = const [],
  VoidCallback? onMoveIn,
  void Function(BuildContext)? onOtherReceive,
  WalletDetailBalanceCard Function(BuildContext, BigInt?, bool)? balanceCard,
  Widget Function(BuildContext)? settingsIcon,
}) => GoRouter(
  initialLocation: '/home',
  routes: [
    GoRoute(
      path: '/home',
      builder: (ctx, _) => Scaffold(
        body:
            homeBuilder?.call(ctx) ??
            TextButton(
              onPressed: () => PostApocalypseNavigation.openWallet(ctx),
              child: const Text('Wallet'),
            ),
      ),
    ),
    ...postApocalypseRoutes(
      facade: facade,
      defaultReceive: defaultReceive,
      apocalypse: apocalypse,
      refreshActivated: () async {},
      homePath: '/home',
      onMoveIn: onMoveIn == null ? null : (_) => onMoveIn,
      onOtherReceive: onOtherReceive,
      balanceCard: balanceCard,
      settingsIcon: settingsIcon,
    ),
    ...extraRoutes,
  ],
);

void main() {
  late PostApocalypseDefaultReceive defaultReceive;

  setUp(() {
    final prev = SharedPreferencesAsyncPlatform.instance;
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    addTearDown(() => SharedPreferencesAsyncPlatform.instance = prev);
    defaultReceive = PostApocalypseDefaultReceive(activeEnvironment: _Env());
    addTearDown(defaultReceive.dispose);
  });

  testWidgets(
    'home card is shown only while activated, keeps last balance, and opens wallet',
    (t) async {
      final wallet = _FakeWallet();
      final facade = _FakePostApocalypse(wallet);
      final apocalypse = _FakeApocalypse();
      final router = _buildRouter(
        facade,
        defaultReceive,
        apocalypse,
        homeBuilder: (_) => PostApocalypseHomeCard(facade: facade, refresh: 0),
      );
      addTearDown(() {
        facade.dispose();
        apocalypse.dispose();
        router.dispose();
      });

      await t.pumpWidget(_wrapApp(router: router));
      await t.pumpAndSettle();

      expect(find.byType(WalletCard), findsNothing);
      expect(find.text('Post-Apocalypse'), findsNothing);

      facade.activated.value = true;
      await t.pumpAndSettle();

      expect(find.text('Post-Apocalypse'), findsOneWidget);
      expect(find.text('Quantum and ECC break protection'), findsOneWidget);
      expect(find.text('1,500 sats'), findsOneWidget);

      final gate = Completer<Result<HashcoverWallet, PostApocalypseFailure>>();
      facade.onSynced = () => gate.future;
      await t.pumpWidget(
        _wrapApp(
          home: Scaffold(
            body: PostApocalypseHomeCard(facade: facade, refresh: 1),
          ),
        ),
      );
      await t.pump();
      expect(find.text('1,500 sats'), findsOneWidget);

      gate.complete(const Err(PostApocalypseSyncFailure()));
      await t.pumpAndSettle();
      expect(find.text('1,500 sats'), findsOneWidget);

      facade.onSynced = null;
      await t.pumpWidget(_wrapApp(router: router));
      await t.pumpAndSettle();

      await t.tap(find.text('Post-Apocalypse'));
      await t.pumpAndSettle();
      expect(find.text('No transactions yet.'), findsOneWidget);
    },
  );

  testWidgets(
    'wallet page shows balance, tx states, sync error, and opens Receive/Settings',
    (t) async {
      final wallet = _FakeWallet();
      final facade = _FakePostApocalypse(wallet)..activated.value = true;
      final apocalypse = _FakeApocalypse();
      final router = _buildRouter(facade, defaultReceive, apocalypse);
      addTearDown(() {
        facade.dispose();
        apocalypse.dispose();
        router.dispose();
      });

      await t.pumpWidget(_wrapApp(router: router));
      await t.tap(find.text('Wallet'));
      await t.pumpAndSettle();

      expect(facade.syncedCalls, 1);
      expect(find.text('Post-Apocalypse'), findsOneWidget);
      expect(find.text('1,500 sats'), findsOneWidget);
      expect(find.text('Receive'), findsOneWidget);
      expect(find.text('Send'), findsOneWidget);
      expect(find.text('No transactions yet.'), findsOneWidget);

      wallet.txs = [
        HashcoverTx(
          txid: 'tx_in',
          receivedSat: BigInt.from(5000),
          sentSat: BigInt.zero,
          confirmationHeight: 120,
        ),
        HashcoverTx(
          txid: 'tx_out',
          receivedSat: BigInt.from(1000),
          sentSat: BigInt.from(3000),
        ),
      ];
      await t.fling(find.byType(CustomScrollView), const Offset(0, 300), 1000);
      await t.pumpAndSettle();

      expect(facade.syncedCalls, 2);
      expect(find.text('No transactions yet.'), findsNothing);
      expect(find.text('5,000 sats'), findsOneWidget);
      expect(find.text('2,000 sats'), findsOneWidget);
      expect(find.byIcon(Icons.arrow_downward), findsAtLeastNWidgets(1));
      expect(find.byIcon(Icons.arrow_upward), findsOneWidget);
      expect(find.text('Confirmed'), findsOneWidget);
      expect(find.text('Pending'), findsNWidgets(2));

      facade.onSynced = () async => const Err(PostApocalypseSyncFailure());
      await t.fling(find.byType(CustomScrollView), const Offset(0, 300), 1000);
      await t.pumpAndSettle();

      expect(
        find.text('Could not reach the server. Pull to try again.'),
        findsOneWidget,
      );

      final settingsBtn = find.byTooltip('Wallet settings');
      expect(settingsBtn, findsOneWidget);
      expect(t.getSize(settingsBtn).height, greaterThanOrEqualTo(48));
      await t.tap(settingsBtn);
      await t.pumpAndSettle();
      expect(find.text('Wallet settings'), findsOneWidget);
      expect(find.byType(ApocalypseModeSwitch), findsOneWidget);

      t.state<NavigatorState>(find.byType(Navigator)).pop();
      await t.pumpAndSettle();

      String? copiedText;
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copiedText =
                (call.arguments as Map<Object?, Object?>)['text'] as String?;
          }
          return null;
        },
      );
      addTearDown(
        () => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );

      await t.tap(find.text('Receive'));
      await t.pumpAndSettle();

      expect(find.byType(ReceiveScaffoldPage), findsOneWidget);
      expect(find.byType(ReceiveQrPage), findsOneWidget);
      expect(find.byType(ReceiveNetworkPage), findsNothing);
      expect(_barTitle('Receive'), findsOneWidget);
      expect(wallet.nextAddressCalls, 1);
      expect(
        find.byWidgetPredicate(
          (w) => w is BullQrCode && w.data == wallet.address,
        ),
        findsOneWidget,
      );
      final viewer = find.byWidgetPredicate(
        (w) => w is AddressViewer && w.data == wallet.address,
      );
      expect(viewer, findsOneWidget);
      await t.longPress(viewer);
      await t.pump();
      expect(copiedText, wallet.address);
      expect(find.text('Copied to clipboard'), findsOneWidget);
      await t.pump(const Duration(seconds: 4));
      await t.pumpAndSettle();
    },
  );

  testWidgets(
    'wallet view disables Send when onSend is null and calls it when set',
    (t) async {
      final wallet = _FakeWallet();
      final facade = _FakePostApocalypse(wallet)..activated.value = true;
      var sentCalls = 0;
      final router = GoRouter(
        initialLocation: '/null',
        routes: [
          GoRoute(
            path: '/null',
            builder: (context, _) => Localizations.override(
              context: context,
              delegates: const [postApocalypseLocalizationsDelegate],
              child: PostApocalypseWalletView(
                facade: facade,
                defaultReceive: defaultReceive,
              ),
            ),
          ),
          GoRoute(
            path: '/set',
            builder: (context, _) => Localizations.override(
              context: context,
              delegates: const [postApocalypseLocalizationsDelegate],
              child: PostApocalypseWalletView(
                facade: facade,
                defaultReceive: defaultReceive,
                onSend: () async {
                  sentCalls++;
                },
              ),
            ),
          ),
        ],
      );
      addTearDown(() {
        facade.dispose();
        router.dispose();
      });

      final semantics = t.ensureSemantics();
      try {
        await t.pumpWidget(_wrapApp(router: router));
        await t.pumpAndSettle();
        expect(find.text('Receive'), findsOneWidget);
        expect(find.text('Send'), findsOneWidget);
        final sendBtn = find.widgetWithText(BullButton, 'Send');
        expect(t.widget<BullButton>(sendBtn).disabled, isTrue);
        expect(
          t.getSemantics(find.bySemanticsLabel('Send')),
          matchesSemantics(
            label: 'Send',
            isButton: true,
            hasEnabledState: true,
            isEnabled: false,
            textDirection: TextDirection.ltr,
          ),
        );
        await t.tap(find.text('Send'), warnIfMissed: false);
        expect(sentCalls, 0);

        router.go('/set');
        await t.pumpAndSettle();
        expect(t.widget<BullButton>(sendBtn).disabled, isFalse);
        await t.tap(find.text('Send'));
        expect(sentCalls, 1);
      } finally {
        semantics.dispose();
      }
    },
  );

  testWidgets('wallet page Send opens the Send screen', (t) async {
    final wallet = _FakeWallet();
    final facade = _FakePostApocalypse(wallet)..activated.value = true;
    final apocalypse = _FakeApocalypse();
    final router = _buildRouter(
      facade,
      defaultReceive,
      apocalypse,
      extraRoutes: [
        postApocalypseSendRoute(
          facade: facade,
          apocalypse: apocalypse,
          secrets: Secrets(
            authority: unlockedSessionAuthority(),
            scratchDirectory: () async => Directory.systemTemp.path,
          ),
          electrum: _UnusedElectrum(),
          activeEnvironment: _FakeEnv(),
          homePath: '/home',
        ),
      ],
    );
    addTearDown(() {
      facade.dispose();
      apocalypse.dispose();
      router.dispose();
    });

    await t.pumpWidget(_wrapApp(router: router));
    await t.tap(find.text('Wallet'));
    await t.pumpAndSettle();

    await t.tap(find.text('Send'));
    await t.pumpAndSettle();

    expect(find.byType(SendView), findsOneWidget);
    expect(find.text('Continue'), findsOneWidget);
  });

  testWidgets(
    'Apocalypse button calls onMoveIn once without changing default receive, and sheet keys are gone',
    (t) async {
      Future<void> tapSettle(Finder f) async {
        await t.tap(f);
        await t.pumpAndSettle();
      }

      final arbPath =
          File('features/post_apocalypse/lib/l10n/post_apocalypse_en.arb')
              .existsSync()
          ? 'features/post_apocalypse/lib/l10n/post_apocalypse_en.arb'
          : 'lib/l10n/post_apocalypse_en.arb';
      final arb = File(arbPath).readAsStringSync();
      for (final key in [
        'moveInTitle',
        'moveInBody',
        'moveInContinue',
        'moveInNotNow',
      ]) {
        expect(arb, isNot(contains('"$key"')));
      }

      final facade = _FakePostApocalypse(_FakeWallet())..activated.value = true;
      final apocalypse = _FakeApocalypse();
      final noMove = _buildRouter(facade, defaultReceive, apocalypse);
      addTearDown(() {
        facade.dispose();
        apocalypse.dispose();
        noMove.dispose();
      });

      await t.pumpWidget(_wrapApp(router: noMove));
      await tapSettle(find.text('Wallet'));
      expect(find.text('Apocalypse'), findsNothing);

      var moveInCalls = 0;
      var otherCalls = 0;
      final withMove = _buildRouter(
        facade,
        defaultReceive,
        apocalypse,
        onMoveIn: () => moveInCalls++,
        onOtherReceive: (_) => otherCalls++,
      );
      addTearDown(withMove.dispose);
      await t.pumpWidget(_wrapApp(router: withMove));
      await tapSettle(find.text('Wallet'));

      await tapSettle(find.text('Receive'));
      expect(find.text('Other ways to receive'), findsNothing);
      t.state<NavigatorState>(find.byType(Navigator)).pop();
      await t.pumpAndSettle();

      await tapSettle(find.text('Apocalypse'));
      expect(find.text('Move in now'), findsNothing);
      expect(defaultReceive.enabled.value, isFalse);
      expect(moveInCalls, 1);

      await defaultReceive.setEnabled(true);
      await tapSettle(find.text('Apocalypse'));
      expect(defaultReceive.enabled.value, isTrue);
      expect(moveInCalls, 2);

      await tapSettle(find.text('Receive'));
      final otherTile = find.widgetWithText(
        BullSettingsEntryTile,
        'Other ways to receive',
      );
      expect(otherTile, findsOneWidget);
      await t.tap(otherTile);
      expect(otherCalls, 1);
      t.state<NavigatorState>(find.byType(Navigator)).pop();
      await t.pumpAndSettle();

      await tapSettle(find.byTooltip('Wallet settings'));
      expect(find.text('Receive here by default'), findsOneWidget);
      Finder switchFor(String title) => find.descendant(
        of: find.ancestor(
          of: find.text(title),
          matching: find.byType(BullSettingsEntryItem),
        ),
        matching: find.byType(Switch),
      );
      await tapSettle(switchFor('Receive here by default'));
      expect(defaultReceive.enabled.value, isFalse);
      await tapSettle(switchFor('Receive here by default'));
      expect(defaultReceive.enabled.value, isTrue);
    },
  );

  Future<void> mountWallet(
    WidgetTester t,
    _FakePostApocalypse f, {
    Future<void> Function()? onSend,
  }) {
    final r = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => PostApocalypseWalletView(
            key: ValueKey(f),
            facade: f,
            defaultReceive: defaultReceive,
            onSend: onSend,
          ),
        ),
      ],
    );
    addTearDown(f.dispose);
    addTearDown(r.dispose);
    return t.pumpWidget(_wrapApp(router: r));
  }

  Completer<Result<HashcoverWallet, PostApocalypseFailure>> gate() =>
      Completer();

  void setBal(_FakeWallet w, int s) => w.currentBalance = HashcoverBalance(
    confirmedSat: BigInt.from(s),
    pendingSat: BigInt.zero,
  );

  const syncErr = 'Could not reach the server. Pull to try again.';

  testWidgets('open syncs after wallet() and updates balance', (t) async {
    final w = _FakeWallet(), f = _FakePostApocalypse(w)..activated.value = true;
    final wGate = gate(), sGate = gate();
    rememberPostApocalypseBalance(f, 900);
    f.onWallet = () => wGate.future;
    f.onSynced = () => sGate.future;
    await mountWallet(t, f);
    expect(find.text('900 sats'), findsOneWidget);
    expect(find.text('Loading transactions…'), findsOneWidget);
    expect(f.syncedCalls, 0);
    wGate.complete(Ok(w));
    await t.pump();
    await t.pump();
    expect(f.syncedCalls, 1);
    expect(find.text('1,500 sats'), findsOneWidget);
    setBal(w, 4000);
    sGate.complete(Ok(w));
    await t.pumpAndSettle();
    expect(f.syncedCalls, 1);
    expect(find.text('4,000 sats'), findsOneWidget);
  });

  testWidgets('failed auto-sync hides error if balance shown', (t) async {
    final f = _FakePostApocalypse(_FakeWallet())
      ..onSynced = () async => const Err(PostApocalypseSyncFailure());
    await mountWallet(t, f);
    await t.pumpAndSettle();
    expect(find.text('1,500 sats'), findsOneWidget);
    expect(find.text(syncErr), findsNothing);
    final empty = _FakePostApocalypse(_FakeWallet());
    empty.onWallet = () async => const Err(PostApocalypseStorageFailure());
    empty.onSynced = () async => const Err(PostApocalypseSyncFailure());
    await mountWallet(t, empty);
    await t.pumpAndSettle();
    expect(
      find.text(
        'Your wallets could not be loaded. Check your connection and try again.',
      ),
      findsOneWidget,
    );
    expect(find.text('0 sats'), findsNothing);
  });

  testWidgets('returning from Send triggers one quiet sync', (t) async {
    final w = _FakeWallet(), f = _FakePostApocalypse(w);
    final sendGate = Completer<void>();
    await mountWallet(t, f, onSend: () => sendGate.future);
    await t.pumpAndSettle();
    setBal(w, 900);
    await t.tap(find.text('Send'));
    await t.pump();
    expect(f.syncedCalls, 1);
    sendGate.complete();
    await t.pumpAndSettle();
    expect(f.syncedCalls, 2);
    expect(find.text('900 sats'), findsOneWidget);
  });

  testWidgets('concurrent syncs call syncedWallet() once', (t) async {
    final w = _FakeWallet(), f = _FakePostApocalypse(w);
    final sGate = gate();
    f.onSynced = () => sGate.future;
    await mountWallet(t, f, onSend: () async {});
    await t.pump();
    await t.pump();
    expect(f.syncedCalls, 1);
    await t.tap(find.text('Send'));
    final ri = t.state<RefreshIndicatorState>(find.byType(RefreshIndicator));
    unawaited(ri.show());
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    await t.pump();
    expect(f.syncedCalls, 1);
    sGate.complete(Ok(w));
    await t.pumpAndSettle();
    expect(f.syncedCalls, 1);
  });

  testWidgets(
    'home card sits BullSpacing.sm inside the Home ark slot horizontally only',
    (t) async {
      final facade = _FakePostApocalypse(_FakeWallet())..activated.value = true;
      addTearDown(facade.dispose);
      await t.pumpWidget(
        _wrapApp(
          home: Scaffold(
            body: WalletHomePage(
              waitForRefresh: () async {},
              onRefresh: () async {},
              headerBackgroundHeight: (_) => 0,
              header: const SizedBox.shrink(),
              wallets: const SizedBox.shrink(),
              ark: PostApocalypseHomeCard(facade: facade, refresh: 0),
              bottomActions: const SizedBox.shrink(),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();

      final slot = t.getRect(find.byType(PostApocalypseHomeCard));
      final homeRect = t.getRect(find.byType(WalletHomePage));
      final card = t.getRect(find.byType(WalletCard));
      expect(slot.left, homeRect.left);
      expect(slot.right, homeRect.right);
      expect(card.left - slot.left, BullSpacing.sm);
      expect(slot.right - card.right, BullSpacing.sm);
      expect(card.top - slot.top, 0);
      expect(slot.bottom - card.bottom, 0);
    },
  );
  testWidgets('balanceSat tracks home card and wallet view', (t) async {
    final f = _FakePostApocalypse(_FakeWallet()), a = _FakeApocalypse();
    final r = _buildRouter(
      f,
      defaultReceive,
      a,
      homeBuilder: (_) => PostApocalypseHomeCard(facade: f, refresh: 0),
    );
    addTearDown(f.dispose);
    addTearDown(a.dispose);
    addTearDown(r.dispose);
    await t.pumpWidget(_wrapApp(router: r));
    await t.pumpAndSettle();
    expect(f.balanceSat.value, isNull);
    f.activated.value = true;
    await t.pumpAndSettle();
    expect(f.balanceSat.value, 1500);
    setBal(f.fakeWallet, 99986);
    await t.tap(find.text('Post-Apocalypse'));
    await t.pumpAndSettle();
    expect(f.balanceSat.value, 99986);
    f.activated.value = false;
    await t.pumpAndSettle();
    expect(f.balanceSat.value, isNull);
  });

  testWidgets('receive load failure shows error and Retry loads address', (
    t,
  ) async {
    final w = _FakeWallet(), f = _FakePostApocalypse(w)..activated.value = true;
    final apoc = _FakeApocalypse();
    final router = _buildRouter(f, defaultReceive, apoc);
    addTearDown(() {
      f.dispose();
      apoc.dispose();
      router.dispose();
    });
    f.onWallet = () async => const Err(PostApocalypseStorageFailure());
    await t.pumpWidget(_wrapApp(router: router));
    await t.tap(find.text('Wallet'));
    await t.pumpAndSettle();
    await t.tap(find.text('Receive'));
    await t.pumpAndSettle();
    expect(
      find.text('Could not create the wallet. Try again.'),
      findsOneWidget,
    );
    f.onWallet = null;
    await t.tap(find.text('Retry'));
    await t.pumpAndSettle();
    expect(
      find.byWidgetPredicate((x) => x is AddressViewer && x.data == w.address),
      findsOneWidget,
    );
    expect(
      find.byWidgetPredicate((x) => x is BullQrCode && x.data == w.address),
      findsOneWidget,
    );
  });

  testWidgets('receive BIP21 amount, message, enlarged QR, and New address', (
    t,
  ) async {
    final w = _FakeWallet(), f = _FakePostApocalypse(w)..activated.value = true;
    final apoc = _FakeApocalypse();
    final router = _buildRouter(f, defaultReceive, apoc);
    addTearDown(() {
      f.dispose();
      apoc.dispose();
      router.dispose();
    });
    await t.pumpWidget(_wrapApp(router: router));
    await t.tap(find.text('Wallet'));
    await t.pumpAndSettle();
    await t.tap(find.text('Receive'));
    await t.pumpAndSettle();

    await t.enterText(
      find.descendant(
        of: find.byType(BullAmountInput),
        matching: find.byType(TextField),
      ),
      '25000',
    );
    await t.pump(const Duration(milliseconds: 300));
    await t.pump();
    final withAmount = 'bitcoin:${w.address}?amount=0.00025';
    expect(t.widget<BullQrCode>(find.byType(BullQrCode)).data, withAmount);

    await t.tap(
      find.widgetWithText(BullSettingsEntryTile, 'Advanced settings'),
    );
    await t.pumpAndSettle();
    await t.enterText(find.byType(BullInputText), 'Coffee');
    await t.pump();
    await t.tap(find.byTooltip('Close'));
    await t.pumpAndSettle();
    final fullUri = 'bitcoin:${w.address}?amount=0.00025&message=Coffee';
    expect(t.widget<BullQrCode>(find.byType(BullQrCode)).data, fullUri);
    expect(
      t.widget<AddressViewer>(find.byType(AddressViewer)).clipboardText,
      fullUri,
    );

    await t.tap(find.bySemanticsLabel('Enlarge the QR code'));
    await t.pumpAndSettle();
    expect(
      t
          .widget<BullQrCode>(
            find.descendant(
              of: find.byType(ReceiveEnlargedQrPage),
              matching: find.byType(BullQrCode),
            ),
          )
          .data,
      fullUri,
    );
    await t.tap(find.byTooltip('Close'));
    await t.pumpAndSettle();

    await t.tap(
      find.widgetWithText(BullSettingsEntryTile, 'Advanced settings'),
    );
    await t.pumpAndSettle();
    w.address = 'bcrt1qnewaddress0000000000000000000000';
    await t.tap(find.text('New address'));
    await t.pump();
    expect(find.text('New address'), findsNWidgets(2));
    await t.pump(const Duration(seconds: 4));
    await t.tap(find.byTooltip('Close'));
    await t.pumpAndSettle();
    expect(w.nextAddressCalls, 2);
    expect(t.widget<AddressViewer>(find.byType(AddressViewer)).data, w.address);
    expect(
      t.widget<BullQrCode>(find.byType(BullQrCode)).data,
      'bitcoin:${w.address}?amount=0.00025&message=Coffee',
    );
  });

  testWidgets(
    'receive copies latest valid typed amount immediately before QR settles and writes nothing when invalid',
    (t) async {
      final w = _FakeWallet(),
          f = _FakePostApocalypse(w)..activated.value = true;
      final apoc = _FakeApocalypse();
      final router = _buildRouter(f, defaultReceive, apoc);
      final copied = <String>[];
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            final text =
                (call.arguments as Map<Object?, Object?>)['text'] as String?;
            if (text != null) copied.add(text);
          }
          return null;
        },
      );
      addTearDown(() {
        t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        );
        f.dispose();
        apoc.dispose();
        router.dispose();
      });

      await t.pumpWidget(_wrapApp(router: router));
      await t.tap(find.text('Wallet'));
      await t.pumpAndSettle();
      await t.tap(find.text('Receive'));
      await t.pumpAndSettle();

      final input = find.descendant(
        of: find.byType(BullAmountInput),
        matching: find.byType(TextField),
      );
      await t.enterText(input, '25000');
      await t.pump(const Duration(milliseconds: 300));
      await t.pump();
      expect(
        t.widget<BullQrCode>(find.byType(BullQrCode)).data,
        'bitcoin:${w.address}?amount=0.00025',
      );

      await t.enterText(input, '35000');
      await t.pump(const Duration(milliseconds: 30));
      expect(find.byType(BullQrCode), findsNothing);
      final expected35k = 'bitcoin:${w.address}?amount=0.00035';
      expect(
        t.widget<AddressViewer>(find.byType(AddressViewer)).clipboardText,
        expected35k,
      );
      final addressTile = find.ancestor(
        of: find.byType(AddressViewer),
        matching: find.byType(BullBorderedTile),
      );
      await t.ensureVisible(addressTile);
      await t.longPress(find.byType(AddressViewer));
      await t.pump();
      expect(copied, [expected35k]);
      expect(find.text('Copied to clipboard'), findsOneWidget);
      await t.pump(const Duration(seconds: 4));

      await t.pump(const Duration(milliseconds: 300));
      await t.pump();
      expect(t.widget<BullQrCode>(find.byType(BullQrCode)).data, expected35k);

      copied.clear();
      await t.ensureVisible(find.byType(BullAmountUnitToggle));
      await t.tap(find.byType(BullAmountUnitToggle));
      await t.pumpAndSettle();
      await t.enterText(input, '.');
      await t.pump();
      await t.ensureVisible(addressTile);
      await t.longPress(addressTile);
      await t.pump();
      t.widget<ReceiveQrPage>(find.byType(ReceiveQrPage)).onCopyAddress();
      await t.pump();
      expect(copied, isEmpty);
      expect(find.text('Copied to clipboard'), findsNothing);
    },
  );

  testWidgets(
    'wallet page uses kit widgets, custom balanceCard/settingsIcon, and full-width Apocalypse notice button',
    (t) async {
      final wallet = _FakeWallet();
      final facade = _FakePostApocalypse(wallet)..activated.value = true;
      final apocalypse = _FakeApocalypse();
      final wGate = gate();
      final sGate = gate();
      rememberPostApocalypseBalance(facade, 900);
      facade.onWallet = () => wGate.future;
      facade.onSynced = () => sGate.future;
      final seen = <(BigInt?, bool)>[];
      var moveInCalls = 0;
      const cardKey = ValueKey('pa-custom-balance-card');
      const iconKey = ValueKey('pa-custom-settings-icon');
      final router = _buildRouter(
        facade,
        defaultReceive,
        apocalypse,
        onMoveIn: () => moveInCalls++,
        balanceCard: (_, bal, syncing) {
          seen.add((bal, syncing));
          return WalletDetailBalanceCard.localBitcoin(
            key: cardKey,
            background: _testCardBg,
            balanceText: Text('bal:${bal ?? 'null'}'),
            fiatBalance: Text('sync:$syncing'),
          );
        },
        settingsIcon: (_) => const Icon(Icons.tune, key: iconKey),
      );
      addTearDown(() {
        facade.dispose();
        apocalypse.dispose();
        router.dispose();
      });

      await t.pumpWidget(_wrapApp(router: router));
      await t.tap(find.text('Wallet'));
      await t.pump();
      await t.pump();

      expect(find.byType(WalletDetailPage), findsOneWidget);
      expect(
        find.byType(BullTransactionsByDayList<HashcoverTx>),
        findsOneWidget,
      );
      expect(find.byType(BullReceiveSendButtons), findsOneWidget);
      expect(find.byKey(cardKey), findsOneWidget);
      expect(find.byKey(iconKey), findsOneWidget);
      expect(find.text('bal:900'), findsOneWidget);
      expect(find.text('sync:true'), findsOneWidget);

      final cardRect = t.getRect(find.byKey(cardKey));
      final apocBtn = find.widgetWithText(BullButton, 'Apocalypse');
      expect(apocBtn, findsOneWidget);
      final apocRect = t.getRect(apocBtn);
      expect(apocRect.top, greaterThanOrEqualTo(cardRect.bottom));
      expect(apocRect.left - cardRect.left, 16);
      expect(cardRect.right - apocRect.right, 16);
      await t.tap(apocBtn);
      expect(moveInCalls, 1);

      wGate.complete(Ok(wallet));
      await t.pump();
      await t.pump();
      expect(find.text('bal:1500'), findsOneWidget);
      expect(find.text('sync:true'), findsOneWidget);

      setBal(wallet, 4200);
      sGate.complete(Ok(wallet));
      await t.pumpAndSettle();
      expect(find.text('bal:4200'), findsOneWidget);
      expect(find.text('sync:false'), findsOneWidget);
      expect(seen.last, (BigInt.from(4200), false));
    },
  );

  testWidgets(
    'tapping a transaction opens kit details without Add note and copies txid',
    (t) async {
      final wallet = _FakeWallet();
      final now = DateTime.now();
      final confirmedAt = DateTime(now.year, now.month, now.day, 10, 30);
      final yesterday = DateTime(now.year, now.month, now.day - 1, 9, 15);
      const outTxid =
          '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef';
      const inTxid =
          'fedcba9876543210fedcba9876543210fedcba9876543210fedcba9876543210';
      wallet.txs = [
        HashcoverTx(
          txid: outTxid,
          receivedSat: BigInt.from(1000),
          sentSat: BigInt.from(5500),
          feeSat: BigInt.from(250),
          confirmationHeight: 200,
          confirmationTime: BigInt.from(
            confirmedAt.millisecondsSinceEpoch ~/ 1000,
          ),
        ),
        HashcoverTx(
          txid: inTxid,
          receivedSat: BigInt.from(8000),
          sentSat: BigInt.zero,
          confirmationHeight: 199,
          confirmationTime: BigInt.from(
            yesterday.millisecondsSinceEpoch ~/ 1000,
          ),
        ),
        HashcoverTx(
          txid: 'pending_txid',
          receivedSat: BigInt.from(3000),
          sentSat: BigInt.zero,
        ),
      ];
      final facade = _FakePostApocalypse(wallet)..activated.value = true;
      final apocalypse = _FakeApocalypse();
      final router = _buildRouter(facade, defaultReceive, apocalypse);
      addTearDown(() {
        facade.dispose();
        apocalypse.dispose();
        router.dispose();
      });

      String? copiedText;
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copiedText =
                (call.arguments as Map<Object?, Object?>)['text'] as String?;
          }
          return null;
        },
      );
      addTearDown(
        () => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );

      await t.pumpWidget(_wrapApp(router: router));
      await t.tap(find.text('Wallet'));
      await t.pumpAndSettle();

      expect(find.byType(BullTransactionListItem), findsNWidgets(2));
      expect(find.text('Today'), findsOneWidget);
      expect(find.text('Bitcoin'), findsNWidgets(2));
      expect(find.text('4,250 sats'), findsOneWidget);
      expect(find.text('3,000 sats'), findsOneWidget);

      await t.tap(
        find.descendant(
          of: find.byKey(const ValueKey(outTxid)),
          matching: find.text('Bitcoin'),
        ),
      );
      await t.pumpAndSettle();

      expect(find.byType(TransactionDetailsPage), findsOneWidget);
      expect(find.byType(BullTransactionDetailsPage), findsOneWidget);
      expect(_barTitle('Transaction details'), findsOneWidget);
      expect(find.text('Add note'), findsNothing);
      expect(find.text('Send'), findsOneWidget);
      expect(find.text('Amount sent'), findsOneWidget);
      expect(find.text('Transaction Fee'), findsOneWidget);
      expect(find.text('250 sats'), findsOneWidget);
      expect(find.text('Status'), findsOneWidget);
      expect(find.text('Confirmed'), findsOneWidget);
      expect(find.text('Confirmation time'), findsOneWidget);
      expect(
        find.text(DateFormat.yMMMd('en').add_jm().format(confirmedAt)),
        findsOneWidget,
      );

      await t.tap(find.byType(BullTransactionViewer));
      await t.pumpAndSettle();
      expect(find.text('Tap to copy'), findsOneWidget);
      await t.tap(find.text('Tap to copy'));
      await t.pump();
      expect(copiedText, outTxid);
      expect(find.text('Copied to clipboard'), findsOneWidget);
      await t.pump(const Duration(seconds: 4));

      await t.tap(find.byTooltip('Close'));
      await t.pumpAndSettle();

      await t.tap(
        find.descendant(
          of: find.byKey(const ValueKey('pending_txid')),
          matching: find.text('Bitcoin'),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('Receive'), findsOneWidget);
      expect(find.text('Amount received'), findsOneWidget);
      expect(find.text('Transaction Fee'), findsNothing);
      expect(find.text('Confirmation time'), findsNothing);
      expect(find.text('Pending'), findsOneWidget);

      await t.tap(find.byTooltip('Close'));
      await t.pumpAndSettle();
      await t.scrollUntilVisible(
        find.text('8,000 sats'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Yesterday'), findsOneWidget);
      expect(find.text('8,000 sats'), findsOneWidget);
    },
  );

  testWidgets(
    'PostApocalypseFeature.mount forwards balanceCard and settingsIcon',
    (t) async {
      final feature = PostApocalypseFeature.mount(
        inventory: _FakeWalletInventory(),
        secrets: Secrets(
          authority: unlockedSessionAuthority(),
          scratchDirectory: () async => Directory.systemTemp.path,
        ),
        activeEnvironment: _FakeEnv(),
        homePath: '/home',
        electrum: _UnusedElectrum(),
        apocalypse: _FakeApocalypse(),
        balanceCard: (_, _, _) => WalletDetailBalanceCard.localBitcoin(
          background: _testCardBg,
          balanceText: const Text('mounted-card'),
          fiatBalance: const SizedBox.shrink(),
        ),
        settingsIcon: (_) => const Icon(Icons.tune),
      );
      addTearDown(feature.dispose);
      expect(feature.routes, isNotEmpty);
    },
  );

  testWidgets(
    'wallet page shows EccSpendsDisabledNote below card and above Apocalypse button only when active',
    (t) async {
      final wallet = _FakeWallet();
      final facade = _FakePostApocalypse(wallet)..activated.value = true;
      final apocalypse = _FakeApocalypse();
      const cardKey = ValueKey('pa-note-card');
      final withMove = _buildRouter(
        facade,
        defaultReceive,
        apocalypse,
        onMoveIn: () {},
        balanceCard: (_, bal, _) => WalletDetailBalanceCard.localBitcoin(
          key: cardKey,
          background: _testCardBg,
          balanceText: Text('bal:${bal ?? 'null'}'),
          fiatBalance: const SizedBox.shrink(),
        ),
      );
      addTearDown(() {
        facade.dispose();
        apocalypse.dispose();
        withMove.dispose();
      });

      await t.pumpWidget(_wrapApp(router: withMove));
      await t.tap(find.text('Wallet'));
      await t.pumpAndSettle();
      expect(find.byType(EccSpendsDisabledNote), findsNothing);

      await apocalypse.turnOn();
      await t.pumpAndSettle();
      expect(find.byType(EccSpendsDisabledNote), findsOneWidget);
      expect(find.text('ECC spends disabled.'), findsOneWidget);
      expect(
        find.text('Only post-quantum transactions allowed.'),
        findsOneWidget,
      );

      final cardRect = t.getRect(find.byKey(cardKey));
      final noteRect = t.getRect(find.byType(EccSpendsDisabledNote));
      final apocRect = t.getRect(find.widgetWithText(BullButton, 'Apocalypse'));
      expect(noteRect.top - cardRect.bottom, closeTo(8, 1));
      expect(apocRect.top - noteRect.bottom, closeTo(8, 1));
      expect(noteRect.left - cardRect.left, 16);
      expect(cardRect.right - noteRect.right, 16);

      await apocalypse.turnOff();
      await t.pumpAndSettle();
      expect(find.byType(EccSpendsDisabledNote), findsNothing);

      final withoutMove = _buildRouter(facade, defaultReceive, apocalypse);
      addTearDown(withoutMove.dispose);
      await apocalypse.turnOn();
      await t.pumpWidget(_wrapApp(router: withoutMove));
      await t.tap(find.text('Wallet'));
      await t.pumpAndSettle();
      expect(find.byType(EccSpendsDisabledNote), findsOneWidget);
      expect(find.text('Apocalypse'), findsNothing);
    },
  );

  testWidgets(
    'wallet page shows another-phone note below ECC note and keeps it shown when apocalypse is off',
    (t) async {
      final facade = _FakePostApocalypse(_FakeWallet())
        ..activated.value = true
        ..otherPhoneSigned = true;
      final apocalypse = _FakeApocalypse();
      final router = _buildRouter(
        facade,
        defaultReceive,
        apocalypse,
        onMoveIn: () {},
      );
      addTearDown(() {
        facade.dispose();
        apocalypse.dispose();
        router.dispose();
      });

      const title = 'This wallet paid from another phone.';
      const body = 'Lower fees are off on this phone.';
      await t.pumpWidget(_wrapApp(router: router));
      await t.tap(find.text('Wallet'));
      await t.pumpAndSettle();
      expect(find.byType(EccSpendsDisabledNote), findsNothing);
      expect(find.byType(ApocalypseNote), findsOneWidget);
      expect(find.text(title), findsOneWidget);
      expect(find.text(body), findsOneWidget);
      expect(find.byType(ApocalypseAtomIcon), findsOneWidget);

      final phoneNoteFinder = find.ancestor(
        of: find.text(title),
        matching: find.byType(ApocalypseNote),
      );
      final phoneBox = t.widget<Container>(
        find.descendant(of: phoneNoteFinder, matching: find.byType(Container)),
      );
      final phoneDec = phoneBox.decoration as BoxDecoration;
      expect(
        (phoneDec.color, phoneDec.borderRadius, phoneDec.border),
        (
          testBullTheme.surface,
          BorderRadius.circular(BullShapes.standard.card),
          Border.all(color: testBullTheme.outline),
        ),
      );
      final phoneAtom = t.widget<ApocalypseAtomIcon>(
        find.descendant(
          of: phoneNoteFinder,
          matching: find.byType(ApocalypseAtomIcon),
        ),
      );
      expect((phoneAtom.size, phoneAtom.color), (18.0, testBullTheme.primary));
      final phoneTitleStyle = t.widget<Text>(find.text(title)).style;
      final phoneBodyStyle = t.widget<Text>(find.text(body)).style;
      expect(
        (
          phoneTitleStyle?.fontSize,
          phoneTitleStyle?.fontWeight,
          phoneTitleStyle?.color,
        ),
        (
          testBullTypography.label.fontSize,
          FontWeight.w700,
          testBullTheme.onSurface,
        ),
      );
      expect(
        (
          phoneBodyStyle?.fontSize,
          phoneBodyStyle?.fontWeight,
          phoneBodyStyle?.color,
        ),
        (
          testBullTypography.label.fontSize,
          FontWeight.w400,
          testBullTheme.onSurfaceVariant,
        ),
      );

      await apocalypse.turnOn();
      await t.pumpAndSettle();
      expect(find.byType(EccSpendsDisabledNote), findsOneWidget);
      expect(find.byType(ApocalypseNote), findsNWidgets(2));
      expect(find.text(title), findsOneWidget);

      final eccRect = t.getRect(find.byType(EccSpendsDisabledNote));
      final noteRect = t.getRect(
        find
            .ancestor(of: find.text(title), matching: find.byType(Container))
            .first,
      );
      final apocRect = t.getRect(find.widgetWithText(BullButton, 'Apocalypse'));
      expect(noteRect.top - eccRect.bottom, closeTo(8, 1));
      expect(apocRect.top - noteRect.bottom, closeTo(8, 1));
      expect((noteRect.left, noteRect.right), (eccRect.left, eccRect.right));

      await apocalypse.turnOff();
      await t.pumpAndSettle();
      expect(find.byType(EccSpendsDisabledNote), findsNothing);
      expect(find.text(title), findsOneWidget);
      expect(find.text(body), findsOneWidget);
    },
  );

  testWidgets(
    'returning from Send refreshes another-phone note when flag is set',
    (t) async {
      final f = _FakePostApocalypse(_FakeWallet());
      await mountWallet(t, f, onSend: () async => f.otherPhoneSigned = true);
      await t.pumpAndSettle();
      expect(find.text('This wallet paid from another phone.'), findsNothing);
      await t.tap(find.text('Send'));
      await t.pumpAndSettle();
      expect(find.text('This wallet paid from another phone.'), findsOneWidget);
      expect(find.text('Lower fees are off on this phone.'), findsOneWidget);
    },
  );

  testWidgets(
    'typing past the supply cap leaves the Receive amount at its previous value',
    (t) async {
      final w = _FakeWallet(),
          f = _FakePostApocalypse(w)..activated.value = true;
      final apoc = _FakeApocalypse();
      final router = _buildRouter(f, defaultReceive, apoc);
      addTearDown(() {
        f.dispose();
        apoc.dispose();
        router.dispose();
      });

      await t.pumpWidget(_wrapApp(router: router));
      await t.tap(find.text('Wallet'));
      await t.pumpAndSettle();
      await t.tap(find.text('Receive'));
      await t.pumpAndSettle();

      final input = find.descendant(
        of: find.byType(BullAmountInput),
        matching: find.byType(TextField),
      );
      await t.enterText(input, '2100000000000000');
      await t.pump(const Duration(milliseconds: 300));
      await t.pump();
      final expectedUri = 'bitcoin:${w.address}?amount=21000000';
      expect(t.widget<TextField>(input).controller?.text, '2100000000000000');
      expect(t.widget<BullQrCode>(find.byType(BullQrCode)).data, expectedUri);

      await t.enterText(input, '2100000000000001');
      await t.pump(const Duration(milliseconds: 300));
      await t.pump();
      expect(t.widget<TextField>(input).controller?.text, '2100000000000000');
      expect(t.widget<BullQrCode>(find.byType(BullQrCode)).data, expectedUri);
      expect(
        t.widget<AddressViewer>(find.byType(AddressViewer)).clipboardText,
        expectedUri,
      );
    },
  );
}

class _FakeWalletInventory extends Fake implements WalletInventory {}
