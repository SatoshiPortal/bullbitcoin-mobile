import 'dart:async';

import 'package:ark/ark.dart';
import 'package:ark_pages/ark_pages.dart' show ArkReceivePage, ArkVtxosPage;
import 'package:bloc/bloc.dart';
import 'package:bull_ark/ark_ui.dart'
    show ArkAccountEntry, ArkLightningReceiveEntry, ArkPaymentEntry;
import 'package:bull_ark/ark_ui_setup.dart';
import 'package:bull_ark/src/ark_exit_start_sheet.dart';
import 'package:bull_ark/src/ark_renew_sheet.dart';
import 'package:bull_ark/src/domain/ark_failure.dart';
import 'package:bull_ark/src/domain/ark_lightning_address.dart';
import 'package:bull_ark/src/domain/ark_lightning_wallet.dart';
import 'package:bull_ark/src/domain/repositories/ark_account_registry_repository.dart';
import 'package:bull_ark/src/presentation/ark_cubit.dart';
import 'package:bull_ark/src/presentation/ark_next_round_cubit.dart';
import 'package:bull_ark/src/presentation/ark_payment_cubit.dart';
import 'package:bull_ark/src/presentation/ark_receive_cubit.dart';
import 'package:bull_ark/src/views/ark_account_view.dart';
import 'package:bull_ark/src/views/ark_exit_request_view.dart';
import 'package:bull_ark/src/views/ark_lightning_address_view.dart';
import 'package:bull_ark/src/views/ark_operation_review_view.dart';
import 'package:bull_ark/src/views/ark_payment_view.dart';
import 'package:bull_ark/src/views/ark_receive_view.dart';
import 'package:bull_ark/src/views/ark_settings_view.dart';
import 'package:bull_ark/src/views/ark_snapshot_view.dart';
import 'package:bull_ark/src/views/ark_unavailable_view.dart';
import 'package:bull_ui/bull_ui.dart'
    show
        BullButton,
        BullAmountScope,
        BullAmountSnapshot,
        BullListRow,
        BullSwitch,
        BullUiLocalizations;
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart';
import 'package:receive_pages/receive_pages.dart' show ReceiveLocalizations;
import 'package:send_pages/send_pages.dart' show SendLocalizations;
import 'package:transactions_pages/transactions_pages.dart'
    show TransactionsLocalizations;

import 'ark_account_view_test.dart' as account_test;
import 'ark_exit_request_view_test.dart' as exit_input;
import 'ark_lightning_address_view_test.dart' show LightningPort;
import 'ark_operation_review_view_test.dart' show reviewed;
import 'ark_operations_test.dart' show account, Provisioner;
import 'ark_settings_flow_test.dart' show config, Selection, Preferences;
import 'fake_ark_board_funding.dart';

// BullTopBar renders titles in uppercase.
Finder _barTitle(String title) => find.text(title.toUpperCase());

// Test-only scripted boundary. No runtime/default adapter is supplied by this suite.
class Registry implements ArkAccountRegistryRepository {
  @override
  Future<Result<void, ArkFailure>> publish(ArkAccountConfig config) async =>
      const Err(ArkFeatureStorageFailure());
  @override
  Future<Result<List<ArkAccountConfig>, ArkFailure>> list() async =>
      const Ok([]);
}

class LightningWallets implements ArkLightningWalletRepository {
  ArkLightningWallet? wallet;
  bool fails = false;
  @override
  Future<Result<ArkLightningWallet?, ArkFailure>> read(
    ArkAccountId account,
  ) async => fails ? const Err(ArkFeatureStorageFailure()) : Ok(wallet);
  @override
  Future<Result<void, ArkFailure>> save(
    ArkAccountId account,
    ArkLightningWallet wallet,
  ) async {
    if (fails) return const Err(ArkFeatureStorageFailure());
    this.wallet = wallet;
    return const Ok(null);
  }
}

class Client extends account_test.Client {
  Completer<Result<ArkQuote, ArkWalletFailure>>? quoteReply;
  void Function()? beforeQuote;
  Client() {
    snapshot = Ok(observation());
    quoted = Ok(reviewed(account()));
    submitted = const Err(ArkStorageFailure());
    destination = const Err(ArkUnavailableFailure());
  }
  @override
  Future<Result<ArkQuote, ArkWalletFailure>> quote(
    ArkAccountId account,
    ArkQuoteRequest request,
  ) {
    beforeQuote?.call();
    final reply = quoteReply;
    if (reply == null) return super.quote(account, request);
    calls.add('quote');
    arguments.add((account, request));
    return reply.future;
  }

  /// Next-round reads are kept apart from wallet lifecycle [calls]: the
  /// settings card asks for them on its own schedule while Ark is on.
  final rounds = <ArkAccountId>[];
  @override
  Future<Result<DateTime, ArkWalletFailure>> nextRound(
    ArkAccountId account,
  ) async {
    rounds.add(account);
    return nextRoundStart;
  }
}

ArkSnapshot observation() => ArkSnapshot(
  account: account(),
  revision: 2,
  observedAt: DateTime.utc(2026),
  stale: false,
  tipHeight: 100,
  recovery: ArkRecoveryStatus.complete,
  vtxoCompleteness: ArkSectionCompleteness.complete,
  renewal: ArkRenewalStatus.current,
  vtxos: [
    ArkVtxo(
      id: 'v',
      amount: Sats.fromInt(1000),
      expiryHeight: 200,
      state: ArkVtxoState.spendable,
    ),
  ],
);

class Owners extends BlocObserver {
  final created = <BlocBase<Object?>>[], closed = <BlocBase<Object?>>[];

  /// The settings page's next-round helper, tracked apart from page owners.
  final rounds = <ArkNextRoundCubit>[], closedRounds = <ArkNextRoundCubit>[];
  BlocBase<Object?>? failClose;
  @override
  void onCreate(BlocBase<Object?> bloc) {
    super.onCreate(bloc);
    if (bloc is ArkNextRoundCubit) {
      rounds.add(bloc);
      return;
    }
    created.add(bloc);
  }

  @override
  void onClose(BlocBase<Object?> bloc) {
    super.onClose(bloc);
    if (bloc is ArkNextRoundCubit) {
      closedRounds.add(bloc);
      return;
    }
    closed.add(bloc);
    if (identical(bloc, failClose)) throw Exception('scripted cleanup failure');
  }
}

typedef _BuildMark = ({GoRouterWidgetBuilder source, GoRouterState state});

class Rig {
  final boardFunding = FakeArkBoardFunding();
  final builds = <String, List<_BuildMark>>{};
  final selection = Selection();
  final preferences = Preferences()..enabled = true;
  final client = Client();

  /// Set before [feature] is first used.
  ArkLightningAddressPort? lightningAddress;
  final lightningWallet = LightningWallets();
  late final feature = make(config(), client);
  late final routing = ValueNotifier(RoutingConfig(routes: routes(feature)));
  late final router = GoRouter.routingConfig(
    routingConfig: routing,
    initialLocation: '/ark',
  );
  Rig() {
    addTearDown(() {
      router.dispose();
      routing.dispose();
    });
  }
  int boards = 0;
  ArkFeature make(ArkAccountConfig captured, Client native) => ArkFeature(
    selection,
    boardFunding: boardFunding,
    config: captured,
    client: native,
    preferences: preferences,
    provisioning: Provisioner(),
    registry: Registry(),
    onBoard: (_) => boards++,
    lightningAddress: lightningAddress,
    lightningWallet: lightningWallet,
  );
  List<RouteBase> routes(ArkFeature feature) => [
    for (final route in [
      GoRoute(path: '/', builder: (_, _) => const SizedBox.shrink()),
      ...feature.routes,
    ])
      _record(route),
  ];
  GoRoute _copy(GoRoute route, {GoRouterWidgetBuilder? builder}) => GoRoute(
    path: route.path,
    name: route.name,
    builder: builder ?? route.builder,
    pageBuilder: route.pageBuilder,
    parentNavigatorKey: route.parentNavigatorKey,
    redirect: route.redirect,
    metadata: route.metadata,
    onExit: route.onExit,
    caseSensitive: route.caseSensitive,
    routes: route.routes,
  );
  GoRoute _record(GoRoute route) {
    final source = route.builder;
    if (source == null ||
        route.pageBuilder != null ||
        route.routes.isNotEmpty) {
      throw StateError('Fixture expects flat widget-builder routes');
    }
    return _copy(
      route,
      builder: (context, state) {
        (builds[route.path] ??= []).add((source: source, state: state));
        return source(context, state);
      },
    );
  }

  void rebuildInstalledRoutes() {
    // Includes any replacement feature, never initial Rig.feature.
    final current = routing.value;
    routing.value = RoutingConfig(
      onEnter: current.onEnter,
      redirect: current.redirect,
      redirectLimit: current.redirectLimit,
      routes: [
        for (final route in current.routes)
          if (route is GoRoute && route.routes.isEmpty)
            _copy(route)
          else
            throw StateError('Fixture expects current flat GoRoutes'),
      ],
    );
  }

  _BuildMark _mark(String path) {
    final target = builds[path] ?? const <_BuildMark>[];
    expect(target, isNotEmpty, reason: 'Target builder $path must execute');
    return target.last;
  }

  int count(String path) => builds[path]?.length ?? 0;
  void _expectRebuilt(String path, _BuildMark before, int previousCount) {
    final after = _mark(path);
    expect(previousCount, greaterThan(0));
    expect(count(path), greaterThan(previousCount));
    expect(identical(after.source, before.source), true);
    expect(after.state.fullPath, before.state.fullPath);
    expect(after.state.uri, before.state.uri);
    expect(after.state.pathParameters, before.state.pathParameters);
    expect(identical(after.state.extra, before.state.extra), true);
    expect(after.state.pageKey.value, before.state.pageKey.value);
  }

  Widget app() => MaterialApp.router(
    theme: ThemeData(extensions: testBullExtensions),
    localizationsDelegates: [
      ReceiveLocalizations.delegate,
      SendLocalizations.delegate,
      TransactionsLocalizations.delegate,
      ...BullUiLocalizations.localizationsDelegates,
    ],
    supportedLocales: BullUiLocalizations.supportedLocales,
    routerConfig: router,
    // The loading bar animates until the owner is admitted; disabled
    // animations let pumpAndSettle return while the page is still loading.
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(disableAnimations: true),
      child: BullAmountScope(
        snapshot: const BullAmountSnapshot(
          unit: BitcoinUnit.sats,
          hideAmounts: false,
          isReady: true,
        ),
        writeUnit: (_) async => false,
        child: child ?? const SizedBox.shrink(),
      ),
    ),
  );
}

Future<void> frame(WidgetTester tester) async {
  await tester.pumpAndSettle();
}

BullButton button(WidgetTester tester, String label) =>
    tester.widget<BullButton>(
      find.byWidgetPredicate(
        (widget) => widget is BullButton && widget.label == label,
      ),
    );

void openAccount(WidgetTester tester) => tester
    .widget<BullListRow>(find.widgetWithText(BullListRow, 'Ark wallet'))
    .onTap
    ?.call();
T page<T extends Widget>(WidgetTester tester) =>
    tester.widget<T>(find.byType(T));
Future<void> accountPage(WidgetTester tester, Rig r) async {
  await tester.pumpWidget(r.app());
  await frame(tester);
  openAccount(tester);
  await frame(tester);
}

void main() {
  late Owners owners;
  setUp(() {
    final previous = Bloc.observer;
    owners = Owners();
    Bloc.observer = owners;
    addTearDown(() {
      Bloc.observer = previous;
    });
  });
  testWidgets('the Lightning address page opens from outside Ark, and only '
      'when a server gives addresses', (tester) async {
    final rig = Rig()..lightningAddress = LightningPort();
    await tester.pumpWidget(rig.app());
    await frame(tester);
    unawaited(rig.router.push('/ark/lightning-address'));
    await frame(tester);
    expect(page<ArkLightningAddressView>(tester).cubit.account, account());
    expect(find.text('SET UP'), findsOneWidget);

    final without = Rig();
    await tester.pumpWidget(without.app());
    await frame(tester);
    unawaited(without.router.push('/ark/lightning-address'));
    await frame(tester);
    expect(find.byType(ArkLightningAddressView), findsNothing);
    expect(find.byType(ArkUnavailableView), findsOneWidget);
  });

  test('the wallet settings get a Lightning address row only while Ark is '
      'on and a server gives addresses', () async {
    final rig = Rig()..lightningAddress = LightningPort();
    expect(await rig.feature.offersLightningAddress(account()), isTrue);
    rig.preferences.enabled = false;
    expect(await rig.feature.offersLightningAddress(account()), isFalse);
    expect(await Rig().feature.offersLightningAddress(account()), isFalse);
  });

  test('there is a Lightning wallet to pick only while Ark is on', () async {
    final rig = Rig();
    final first = await rig.feature.lightningChoice(account());
    expect(first?.wallet, isNull);
    await first?.save(ArkLightningWallet.ark);
    final next = await rig.feature.lightningChoice(account());
    expect(next?.wallet, ArkLightningWallet.ark);

    rig.lightningWallet.fails = true;
    expect(await rig.feature.lightningChoice(account()), isNull);
    rig.lightningWallet.fails = false;
    rig.preferences.enabled = false;
    expect(await rig.feature.lightningChoice(account()), isNull);
  });

  testWidgets('Receive opened for Lightning starts on the invoice side', (
    tester,
  ) async {
    final rig = Rig();
    await tester.pumpWidget(rig.app());
    await frame(tester);
    unawaited(
      rig.router.push(
        '/ark/receive',
        extra: ArkLightningReceiveEntry(account()),
      ),
    );
    await frame(tester);
    expect(page<ArkReceivePage>(tester).lightning, isTrue);
  });

  testWidgets('dashboard account selector opens only the captured account', (
    tester,
  ) async {
    final rig = Rig();
    await tester.pumpWidget(rig.app());
    await frame(tester);
    rig.router.go('/ark/account', extra: ArkAccountEntry(account()));
    await frame(tester);
    expect(page<ArkAccountView>(tester).cubit.account, account());
    expect(rig.client.calls, ['read']);
    final selected = account();
    rig.router.go(
      '/ark/account',
      extra: ArkAccountEntry(
        ArkAccountId(
          parent: selected.parent,
          network: selected.network,
          serverIdentity: 'foreign',
        ),
      ),
    );
    await frame(tester);
    expect(find.byType(ArkAccountView), findsNothing);
    expect(find.byType(ArkUnavailableView), findsOneWidget);
    expect(rig.client.calls, ['read']);
  });

  testWidgets(
    'exits navigation reaches an explicit native quote request before submission',
    (tester) async {
      final r = Rig();
      r.client.snapshot = Ok(exit_input.inventory());
      r.client.quoted = Ok(
        ArkQuote(
          id: 'exit-review',
          account: account(),
          generation: 1,
          chainSource: Uri.parse('https://esplora.example'),
          configGeneration: 1,
          kind: ArkOperationKind.emergencyExit,
          amount: Sats.fromInt(1000),
          fee: Sats.fromInt(20),
          net: Sats.fromInt(980),
          selectedIds: ['selected'],
          observedTip: 100,
          validUntil: DateTime.utc(2030),
          destination: 'bcrt1-return',
          feeRate: FeeRate(2),
          maxClaimFee: Sats.fromInt(500),
          confirmedReserveExposure: Sats.fromInt(10000),
        ),
      );
      // Emergency exit lives in Ark settings, not on the wallet screen.
      await tester.pumpWidget(r.app());
      await frame(tester);
      page<ArkSettingsView>(tester).onExits?.call();
      await frame(tester);
      button(tester, 'Start emergency exit').onPressed();
      await frame(tester);
      expect(find.byType(ArkExitRequestView), findsOneWidget);
      // The choose screen prices the exit itself; nothing is submitted.
      await tester.pumpAndSettle();
      final estimate = r.client.arguments
          .whereType<(ArkAccountId, ArkQuoteRequest)>()
          .map((call) => call.$2)
          .whereType<ArkEmergencyExitQuoteRequest>()
          .single;
      expect(estimate.ids, ['selected']);
      expect(estimate.destination, isNull);
      expect(estimate.feeRate, isNull);
      expect(r.client.calls.where((call) => call == 'submit'), isEmpty);
      await exit_input.openSheet(tester);
      expect(find.byType(ArkExitStartSheet), findsOneWidget);
      // This host offers no Secure Bitcoin address: the user types one.
      await exit_input.edit(tester, 'Bitcoin address', 'bcrt1-return');
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pumpAndSettle();
      final request = r.client.arguments
          .whereType<(ArkAccountId, ArkQuoteRequest)>()
          .map((call) => call.$2)
          .whereType<ArkEmergencyExitQuoteRequest>()
          .last;
      expect(request.ids, ['selected']);
      expect(request.destination, 'bcrt1-return');
      expect(r.client.calls.where((call) => call == 'submit'), isEmpty);
      await exit_input.hold(tester);
      await frame(tester);
      expect(r.client.calls.where((call) => call == 'submit'), hasLength(1));
      // An unknown outcome closes the form, and the exits list refreshes.
      expect(find.byType(ArkExitStartSheet), findsNothing);
      expect(find.byType(ArkExitRequestView), findsNothing);
      await tester.pumpAndSettle();
      expect(r.client.calls.skipWhile((call) => call != 'submit'), [
        'submit',
        'sync',
      ]);
      await tester.pump(const Duration(seconds: 10));
    },
  );
  testWidgets(
    'builders keep page owner and read count; fresh entry closes exact owner before admission',
    (tester) async {
      final r = Rig();
      await accountPage(tester, r);
      final original = page<ArkAccountView>(tester).cubit;
      final before = r._mark('/ark/account');
      final count = r.count('/ark/account');
      r.rebuildInstalledRoutes();
      await frame(tester);
      r._expectRebuilt('/ark/account', before, count);
      expect(identical(page<ArkAccountView>(tester).cubit, original), true);
      expect(r.client.calls, ['read']);
      r.router.go(
        '/ark/pay',
        extra: ArkPaymentEntry(account(), destination: 'first'),
      );
      await frame(tester);
      final old = page<ArkPaymentView>(tester).cubit;
      final reply = Completer<Result<ArkAccountConfig, ArkFailure>>();
      r.selection.pending.add(reply.future);
      r.router.go(
        '/ark/pay',
        extra: ArkPaymentEntry(account(), destination: 'second'),
      );
      await frame(tester);
      expect(old.isClosed, true);
      expect(find.byType(ArkPaymentView), findsNothing);
      reply.complete(Ok(config()));
      await frame(tester);
      expect(identical(page<ArkPaymentView>(tester).cubit, old), false);
      expect(page<ArkPaymentView>(tester).initialDestination, 'second');
      expect(owners.closed.where((c) => identical(c, old)), hasLength(1));
      expect(r.client.calls, ['read']);
    },
  );
  for (final denial in ['off', 'selection-error', 'account', 'malformed']) {
    testWidgets('public payment $denial refuses BEFORE any Payment owner', (
      tester,
    ) async {
      final r = Rig();
      await tester.pumpWidget(r.app());
      await frame(tester);
      if (denial == 'off') r.preferences.enabled = false;
      if (denial == 'selection-error') {
        r.selection.pending.add(
          Future.value(const Err(ArkFeatureStorageFailure())),
        );
      }
      final id = account();
      r.router.go(
        '/ark/pay',
        extra: denial == 'malformed'
            ? Object()
            : ArkPaymentEntry(
                denial == 'account'
                    ? ArkAccountId(
                        parent: Fingerprint('11223344'),
                        network: id.network,
                        serverIdentity: id.serverIdentity,
                      )
                    : id,
              ),
      );
      await frame(tester);
      expect(find.byType(ArkPaymentView), findsNothing);
      expect(owners.created.whereType<ArkPaymentCubit>(), isEmpty);
      expect(r.client.calls, isEmpty);
      expect(r.preferences.writes, isEmpty);
    });
  }
  final id = account();
  final variants = [
    config(
      id: ArkAccountId(
        parent: Fingerprint('11223344'),
        network: id.network,
        serverIdentity: id.serverIdentity,
      ),
    ),
    config(
      id: ArkAccountId(
        parent: id.parent,
        network: BitcoinNetwork.mainnet,
        serverIdentity: id.serverIdentity,
      ),
    ),
    config(
      id: ArkAccountId(
        parent: id.parent,
        network: id.network,
        serverIdentity: 'other-server',
      ),
    ),
    config(ark: 'https://other-ark.example'),
    config(chain: 'https://other-chain.example'),
    config(fallback: null),
    config(threshold: 42),
  ];
  for (var i = 0; i < variants.length; i++) {
    testWidgets(
      'full-config field variant $i cannot reuse current scope from advisory extra',
      (tester) async {
        final r = Rig();
        await tester.pumpWidget(r.app());
        await frame(tester);
        r.selection.current = variants[i];
        r.router.go('/ark/pay', extra: ArkPaymentEntry(account()));
        await frame(tester);
        expect(find.byType(ArkPaymentView), findsNothing);
        expect(r.client.calls, isEmpty);
        expect(
          owners.created,
          hasLength(1),
        ); // Only original Settings, no Payment owner.
      },
    );
  }
  testWidgets(
    'same-config new feature/client replaces owner before delayed admission, late results discarded',
    (tester) async {
      final r = Rig();
      await accountPage(tester, r);
      r.router.go('/ark/pay', extra: ArkPaymentEntry(account()));
      await frame(tester);
      final old = page<ArkPaymentView>(tester).cubit;
      final reply = Completer<Result<ArkAccountConfig, ArkFailure>>();
      r.selection.pending.add(reply.future);
      final native = Client();
      final next = r.make(config(), native);
      r.routing.value = RoutingConfig(routes: r.routes(next));
      await frame(tester);
      expect(old.isClosed, true);
      next.invalidate();
      reply.complete(Ok(config()));
      await frame(tester);
      expect(find.byType(ArkPaymentView), findsNothing);
      expect(native.calls, isEmpty);
      expect(r.client.calls, ['read']);
      expect(owners.closed.where((c) => identical(c, old)), hasLength(1));
    },
  );
  testWidgets(
    'Settings publication checks every old parent navigation synchronously, off protection survives',
    (tester) async {
      final r = Rig();
      await tester.pumpWidget(r.app());
      await frame(tester);
      final settings = page<ArkSettingsView>(tester);
      final opening = settings.onOpenAccount;
      final reply = Completer<Result<ArkAccountConfig, ArkFailure>>();
      r.selection.pending.add(reply.future);
      final loading = settings.cubit.load();
      opening(config());
      expect(r.router.routeInformationProvider.value.uri.path, '/ark');
      expect(owners.created, hasLength(1));
      reply.complete(Ok(config()));
      await loading;
      await frame(tester);
      opening(
        config(),
      ); // The old Ready must not retarget the new same-config Ready.
      expect(r.router.routeInformationProvider.value.uri.path, '/ark');
      expect(owners.created, hasLength(1));
      openAccount(tester);
      await frame(tester);
      final account = page<ArkAccountView>(tester);
      final oldVtxos = account.onVtxos;
      final disabling = settings.cubit.disable();
      final beforeOldVtxosNavigation = r.router.routeInformationProvider.value;
      oldVtxos();
      expect(
        identical(
          r.router.routeInformationProvider.value,
          beforeOldVtxosNavigation,
        ),
        true,
      );
      expect(r.router.state.uri.path, '/ark/account');
      // This is NAVIGATION refusal, not instantaneous child-action revocation.
      expect(account.cubit.isClosed, false);
      await disabling;
      await frame(tester);
      expect(settings.cubit.isClosed, false);
      expect(account.cubit.isClosed, true);
      final beforeOldSettingsNavigation =
          r.router.routeInformationProvider.value;
      settings.onOpenAccount(config());
      expect(
        identical(
          r.router.routeInformationProvider.value,
          beforeOldSettingsNavigation,
        ),
        true,
      );
      expect(r.router.state.uri.path, '/ark/account');
      r.router.pop();
      await frame(tester);
      final currentSettings = page<ArkSettingsView>(tester);
      expect(identical(currentSettings.cubit, settings.cubit), true);
      currentSettings.onOpenAccount(config());
      await frame(tester);
      final protective = page<ArkAccountView>(tester);
      expect(protective.enabled, false);
      protective.onVtxos();
      await frame(tester);
      expect(find.byType(ArkVtxosPage), findsOneWidget);
      expect(r.client.calls.where((c) => c != 'read'), isEmpty);
    },
  );
  ArkQuote renewalOf(String id) => ArkQuote(
    id: 'renewal-quote',
    account: account(),
    generation: 2,
    chainSource: Uri.parse('http://localhost:3000'),
    configGeneration: 1,
    kind: ArkOperationKind.renewal,
    amount: Sats.fromInt(1000),
    fee: Sats.fromInt(100),
    net: Sats.fromInt(900),
    selectedIds: [id],
    observedTip: 100,
    validUntil: DateTime.utc(2030),
  );
  BullButton sheetButton(WidgetTester tester, String label) =>
      tester.widget<BullButton>(
        find.descendant(
          of: find.byType(ArkRenewSheet),
          matching: find.widgetWithText(BullButton, label.toUpperCase()),
        ),
      );
  Future<void> openDetails(WidgetTester tester, Rig r) async {
    await accountPage(tester, r);
    page<ArkAccountView>(tester).onVtxos();
    await frame(tester);
    tester
        .widget<GestureDetector>(find.byKey(const ValueKey('vtxo-details-v')))
        .onTap
        ?.call();
    await frame(tester);
  }

  testWidgets(
    'Renew prices again before confirming; an unknown outcome closes it and refreshes',
    (tester) async {
      final r = Rig();
      await openDetails(tester, r);
      expect(r.client.calls.where((c) => c == 'quote'), isEmpty);
      final quote = Completer<Result<ArkQuote, ArkWalletFailure>>();
      r.client.quoteReply = quote;
      button(tester, 'Renew').onPressed();
      await tester.pump();
      expect(find.byType(ArkRenewSheet), findsOneWidget);
      expect(find.byType(ArkOperationReviewView), findsNothing);
      expect(sheetButton(tester, 'Renew').disabled, true);
      quote.complete(Ok(renewalOf('v')));
      await frame(tester);
      expect(r.client.calls.where((c) => c == 'quote'), hasLength(1));
      expect(find.text('Renew fee'), findsOneWidget);
      final syncs = r.client.calls.where((c) => c == 'sync').length;
      sheetButton(tester, 'Renew').onPressed();
      await frame(tester);
      expect(find.byType(ArkRenewSheet), findsNothing);
      expect(find.textContaining('Outcome unknown'), findsOneWidget);
      expect(r.client.calls.where((c) => c == 'submit'), hasLength(1));
      // Once to show the fee, once more right before confirming.
      expect(r.client.calls.where((c) => c == 'quote'), hasLength(2));
      expect(
        r.client.calls.where((c) => c == 'sync').length,
        greaterThan(syncs),
      );
      // Let the snackbar's own timer finish.
      await tester.pump(const Duration(seconds: 10));
      await frame(tester);
    },
  );
  testWidgets('Cancel on the renew sheet returns to the VTXO details', (
    tester,
  ) async {
    final r = Rig();
    await openDetails(tester, r);
    final quote = Completer<Result<ArkQuote, ArkWalletFailure>>();
    r.client.quoteReply = quote;
    button(tester, 'Renew').onPressed();
    await tester.pump();
    quote.complete(Ok(renewalOf('v')));
    await frame(tester);
    await tester.tap(
      find.descendant(
        of: find.byType(ArkRenewSheet),
        matching: find.text('CANCEL'),
      ),
    );
    await frame(tester);
    expect(find.byType(ArkRenewSheet), findsNothing);
    expect(_barTitle('VTXO details'), findsOneWidget);
    expect(r.client.calls.where((c) => c == 'submit'), isEmpty);
  });
  testWidgets('a quote for other VTXOs can never be renewed from the sheet', (
    tester,
  ) async {
    final r = Rig();
    await openDetails(tester, r);
    final quote = Completer<Result<ArkQuote, ArkWalletFailure>>();
    r.client.quoteReply = quote;
    button(tester, 'Renew').onPressed();
    await tester.pump();
    quote.complete(Ok(renewalOf('other')));
    await frame(tester);
    expect(find.text('Renew fee'), findsNothing);
    expect(sheetButton(tester, 'Renew').disabled, true);
    sheetButton(tester, 'Renew').onPressed();
    await frame(tester);
    expect(r.client.calls.where((c) => c == 'submit'), isEmpty);
  });
  testWidgets(
    'host invalidation closes the renew sheet and its quote is never confirmed',
    (tester) async {
      final r = Rig();
      await openDetails(tester, r);
      final reply = Completer<Result<ArkQuote, ArkWalletFailure>>();
      r.client.quoteReply = reply;
      button(tester, 'Renew').onPressed();
      await tester.pump();
      final owner = page<ArkRenewSheet>(tester).cubit;
      r.feature.invalidate();
      expect(owner.isClosed, true);
      final captured = config(chain: 'https://new-chain.example');
      r.selection.current = captured;
      final native = Client();
      final next = r.make(captured, native);
      r.routing.value = RoutingConfig(routes: r.routes(next));
      await frame(tester);
      expect(find.byType(ArkRenewSheet), findsNothing);
      reply.complete(Ok(renewalOf('v')));
      await frame(tester);
      expect(find.byType(ArkRenewSheet), findsNothing);
      expect(r.client.calls.where((c) => c == 'quote'), hasLength(1));
      expect(r.client.calls.where((c) => c == 'submit'), isEmpty);
      expect(native.calls, isEmpty);
    },
  );
  testWidgets(
    'actual router refresh loses private extra and fails closed without new effects',
    (tester) async {
      final r = Rig();
      await accountPage(tester, r);
      final owner = page<ArkAccountView>(tester).cubit;
      final before = r._mark('/ark/account');
      expect(before.state.extra, isNotNull);
      final calls = List<String>.of(r.client.calls);
      final created = owners.created.length;
      r.router.refresh();
      await frame(tester);
      expect(r._mark('/ark/account').state.extra, isNull);
      expect(find.byType(ArkUnavailableView), findsOneWidget);
      expect(find.byType(ArkAccountView), findsNothing);
      expect(owners.created, hasLength(created));
      expect(r.client.calls, calls);
      expect(
        owner.isClosed,
        true,
      ); // UI-only close, no native cancel/settlement proof.
    },
  );
  testWidgets(
    'host invalidate closes OWN cubes synchronously before callbacks but NEVER closes client',
    (tester) async {
      final r = Rig();
      await accountPage(tester, r);
      final account = page<ArkAccountView>(tester);
      account.onSend();
      await frame(tester);
      final payment = page<ArkPaymentView>(tester).cubit;
      r.feature.invalidate();
      r.feature.invalidate();
      expect(account.cubit.isClosed, true);
      expect(payment.isClosed, true);
      final beforeInvalidatedNavigation =
          r.router.routeInformationProvider.value;
      account.onVtxos();
      expect(
        identical(
          r.router.routeInformationProvider.value,
          beforeInvalidatedNavigation,
        ),
        true,
      );
      expect(r.router.state.uri.path, '/ark/pay');
      await frame(tester);
      expect(find.byType(ArkPaymentView), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
      expect(
        owners.closed.where((c) => identical(c, account.cubit)),
        hasLength(1),
      );
      expect(owners.closed.where((c) => identical(c, payment)), hasLength(1));
      expect(r.client.calls, ['read']);
    },
  );
  testWidgets(
    'cleanup failure is observed without preventing notification of other OWN pages',
    (tester) async {
      final r = Rig();
      await tester.pumpWidget(r.app());
      await frame(tester);
      final settings = page<ArkSettingsView>(tester).cubit;
      openAccount(tester);
      await frame(tester);
      final account = page<ArkAccountView>(tester).cubit;
      owners.failClose = settings;
      final errors = <Object>[];
      runZonedGuarded(r.feature.invalidate, (error, _) => errors.add(error));
      expect(account.isClosed, true);
      await frame(tester);
      expect(errors, hasLength(1));
      expect(r.client.calls, ['read']);
      owners.failClose = null;
      await settings.close(); // Fixture cleanup after reported failure.
    },
  );
  testWidgets(
    'Board uses its required host while claim stays unavailable and Receive has no Share',
    (tester) async {
      final r = Rig();
      // Board lives in Ark settings, not on the wallet screen.
      await tester.pumpWidget(r.app());
      await frame(tester);
      page<ArkSettingsView>(tester).onBoard?.call();
      await frame(tester);
      expect(r.boards, 1);
      expect(r.boardFunding.calls, isEmpty);
      openAccount(tester);
      await frame(tester);
      button(tester, 'Receive').onPressed();
      await frame(tester);
      final cubit = page<ArkReceiveView>(tester).cubit;
      cubit.emit(
        ArkReceiveReady(
          ArkReceiveDestination(
            kind: ArkDestinationKind.ark,
            value: 'public-request',
          ),
        ),
      );
      await frame(tester);
      // No Share action on Receive: the address is copied from its tile.
      expect(find.widgetWithText(BullButton, 'SHARE'), findsNothing);
      r.router.go('/ark/vtxos', extra: account());
      await frame(tester);
      expect(find.byType(ArkUnavailableView), findsOneWidget);
      r.router.go('/ark/claim-recovery', extra: Object());
      await frame(tester);
      expect(find.byType(ArkUnavailableView), findsOneWidget);
      // The account reads the stored snapshot. Receive reads what has arrived
      // already, asks for its Ark address once, then looks for its payment.
      expect(r.client.calls, ['read', 'read', 'receive', 'sync']);
    },
  );
  testWidgets(
    'SnapshotPage owns one read and guards foreign rows, old Retry and replaced owner',
    (tester) async {
      final client = account_test.Client()
        ..snapshot = const Err(ArkUnavailableFailure());
      final a = account_test.controller(client);
      Widget display(ArkCubit owner) => MaterialApp(
        theme: ThemeData(extensions: testBullExtensions),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: true),
          child: child ?? const SizedBox.shrink(),
        ),
        localizationsDelegates: BullUiLocalizations.localizationsDelegates,
        supportedLocales: BullUiLocalizations.supportedLocales,
        home: ArkSnapshotView(
          cubit: owner,
          builder: (_) => const Text('bound-observation'),
        ),
      );
      await tester.pumpWidget(display(a));
      await frame(tester);
      final retry = button(tester, 'Try again').onPressed;
      a.emit(
        ArkObserved(
          ArkSnapshot(
            account: ArkAccountId(
              parent: account().parent,
              network: account().network,
              serverIdentity: 'foreign',
            ),
            revision: 1,
            observedAt: DateTime.utc(2026),
          ),
        ),
      );
      await frame(tester);
      expect(find.text('bound-observation'), findsNothing);
      retry();
      expect(client.calls, ['read']);
      final delayed = Completer<Result<ArkSnapshot, ArkWalletFailure>>();
      final nextClient = account_test.Client()..readReply = delayed;
      final b = account_test.controller(nextClient);
      await tester.pumpWidget(display(b));
      await frame(tester);
      retry();
      expect(nextClient.calls, ['read']);
      expect(a.isClosed, false);
      delayed.complete(Ok(observation()));
      await frame(tester);
      await tester.pumpWidget(display(b));
      await frame(tester);
      expect(find.text('bound-observation'), findsOneWidget);
      expect(nextClient.calls, ['read']);
      await tester.pumpWidget(const SizedBox.shrink());
      expect(b.isClosed, false);
    },
  );
  testWidgets(
    'Settings explicitly enables the injected client and reads its balance',
    (tester) async {
      final r = Rig();
      r.preferences.enabled = false;
      r.client.snapshot = Ok(
        ArkSnapshot(
          account: account(),
          revision: 3,
          observedAt: DateTime.utc(2026),
          spendable: Sats.fromInt(1234),
          stale: false,
          tipHeight: 100,
          recovery: ArkRecoveryStatus.complete,
          vtxoCompleteness: ArkSectionCompleteness.complete,
        ),
      );
      await tester.pumpWidget(r.app());
      await frame(tester);
      expect(r.client.calls, isEmpty);
      await tester.tap(find.byType(BullSwitch));
      await frame(tester);
      expect(r.client.calls, isEmpty);
      await tester.tap(find.text('I UNDERSTAND'));
      await frame(tester);
      expect(r.client.calls, ['create']);
      expect(r.preferences.enabled, true);
      openAccount(tester);
      await frame(tester);
      expect(find.byType(ArkAccountView), findsOneWidget);
      expect(find.text('1,234'), findsOneWidget);
      expect(find.text('SATS'), findsOneWidget);
      expect(r.client.calls, ['create', 'read']);
      expect(r.client.rounds, [account()]);
    },
  );
  testWidgets('leaving settings closes its next-round helper', (tester) async {
    final r = Rig();
    await tester.pumpWidget(r.app());
    await frame(tester);
    expect(owners.rounds, hasLength(1));
    expect(owners.closedRounds, isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
    await frame(tester);
    expect(owners.closedRounds, owners.rounds);
  });
}
