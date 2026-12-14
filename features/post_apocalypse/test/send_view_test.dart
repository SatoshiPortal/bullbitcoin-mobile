import 'dart:async';
import 'dart:io';

import 'package:address_view/payment_destination.dart'
    show FullScreenScannerView;
import 'package:apocalypse/apocalypse.dart';
import 'package:backup_metadata/backup_metadata.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/pages.dart';
import 'package:bull_ui/testing.dart';
import 'package:fees/fees.dart';
import 'package:fees_feature/fee_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hashcover/hashcover.dart';
import 'package:material_ui/material_ui.dart';
import 'package:post_apocalypse/post_apocalypse.dart';
import 'package:post_apocalypse/src/data/post_apocalypse_storage.dart';
import 'package:post_apocalypse/src/post_apocalypse_feature.dart';
import 'package:post_apocalypse/src/post_apocalypse_l10n.dart';
import 'package:preferences/preferences.dart' hide Language;
import 'package:primitives/primitives.dart';
import 'package:secrets/secrets.dart';
import 'package:secrets/testing.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

const _tb1zAddr =
    'tb1zqqqsyqcyq5rqwzqfpg9scrgwpugpzysnzs23v9ccrydpk8qarc0shpym8x';
const _k1 =
    '0123456789abcdef0123456789abcdef0123456789abcdef'
    '0123456789abcdef0123456789abcdef0123456789abcdef';

class _Res extends Fake implements CounterReservation {
  final int _first, _count;
  bool _consumed = false;
  _Res(this._first, this._count);

  T _alive<T>(T v) => _consumed ? throw StateError('disposed') : v;
  @override
  Future<BigInt> first() async => _alive(BigInt.from(_first));
  @override
  Future<BigInt> nextAfter() async => _alive(BigInt.from(_first + _count));
}

class _Prepared extends Fake implements PreparedSend {
  BigInt _amountSat, _feeSat;
  SpendPath _path;
  int _shrincsInputs = 0;
  bool _consumed = false;
  _Prepared({
    required this._amountSat,
    required this._feeSat,
    required this._path,
  });
  T _alive<T>(T v) => _consumed ? throw StateError('disposed') : v;
  @override
  BigInt get amountSat => _alive(_amountSat);
  @override
  set amountSat(BigInt v) => _amountSat = _alive(v);
  @override
  BigInt get feeSat => _alive(_feeSat);
  @override
  set feeSat(BigInt v) => _feeSat = _alive(v);
  @override
  SpendPath get path => _alive(_path);
  @override
  set path(SpendPath v) => _path = _alive(v);
  @override
  int get shrincsInputs => _alive(_shrincsInputs);
  @override
  set shrincsInputs(int v) => _shrincsInputs = _alive(v);
}

class _Wallet extends Fake implements HashcoverWallet {
  final List<String> events = [];
  BigInt? lastAmount;
  BigInt? lastFeeRate;
  SpendPath? lastPath;
  String? lastAddress;
  String? lastBroadcastUrl;
  PreparedSend? lastPrepared;
  SpendPath? lastBroadcastPath;
  CounterReservation? lastReservation;
  Completer<void>? broadcastGate;
  Object? prepareError;
  Object? broadcastError;
  String txid = 'abc123def456';
  BigInt feeSat = BigInt.from(282);
  Map<SpendPath, BigInt> pathFees = const {};
  CounterState counter = CounterState.next(BigInt.from(5));
  CounterReservation? issuedReservation;
  HashcoverBalance walletBalance = HashcoverBalance(
    confirmedSat: BigInt.from(10000),
    pendingSat: BigInt.zero,
  );

  @override
  Future<HashcoverBalance> balance() async => walletBalance;
  @override
  Future<String> shrincsPublicKeyHex() async => _k1;
  @override
  Future<BigInt> statefulCapacity() async => BigInt.from(256);
  @override
  Future<CounterState> counterState() async => counter;
  @override
  Future<CounterState> resumeCounter({required BigInt next}) async => counter;
  @override
  void dispose() {}

  @override
  Future<PreparedSend> prepareSend({
    required String address,
    BigInt? amountSat,
    required BigInt feeRateSatPerVb,
    required SpendPath path,
  }) async {
    events.add('prepare:${path.name}');
    lastAddress = address;
    lastAmount = amountSat;
    lastFeeRate = feeRateSatPerVb;
    lastPath = path;
    final err = prepareError;
    if (err != null) throw err;
    return _Prepared(
      amountSat: amountSat ?? BigInt.from(9718),
      feeSat: pathFees[path] ?? feeSat,
      path: path,
    )..shrincsInputs = path == SpendPath.ecc ? 0 : 1;
  }

  @override
  Future<CounterReservation> reserveCounters({
    required PreparedSend prepared,
  }) async {
    final first = switch (counter) {
      CounterState_Next(:final field0) => field0.toInt(),
      _ => 0,
    };
    counter = CounterState.next(BigInt.from(first + prepared.shrincsInputs));
    return issuedReservation = _Res(first, prepared.shrincsInputs);
  }

  @override
  Future<String> signAndBroadcast({
    required PreparedSend prepared,
    CounterReservation? reservation,
    required String mnemonic,
    String? passphrase,
    required String electrumUrl,
  }) async {
    events.add('broadcast');
    lastPrepared = prepared;
    lastReservation = reservation;
    lastBroadcastPath = prepared.path;
    lastBroadcastUrl = electrumUrl;
    if (prepared is _Prepared) prepared._consumed = true;
    if (reservation is _Res) reservation._consumed = true;
    final gate = broadcastGate;
    if (gate != null) await gate.future;
    final err = broadcastError;
    if (err != null) throw err;
    return txid;
  }
}

class _Facade extends Fake implements PostApocalypse {
  @override
  final ValueNotifier<bool> activated = ValueNotifier<bool>(true);
  Result<HashcoverWallet, PostApocalypseFailure> syncResult;
  Fingerprint? fp;

  _Facade(this.syncResult, this.fp);

  @override
  Future<Result<HashcoverWallet, PostApocalypseFailure>> syncedWallet() async =>
      syncResult;

  @override
  Future<Fingerprint?> activatedFingerprint() async => fp;

  void dispose() => activated.dispose();
}

class _Apoc extends Fake implements Apocalypse {
  final List<String> events;
  @override
  final ValueNotifier<ApocalypseState> state;
  ApocalypseState nextState;

  _Apoc(this.events, this.nextState, {ApocalypseState? initialState})
    : state = ValueNotifier<ApocalypseState>(
        initialState ??
            const ApocalypseState(applies: true, on: false, lastSeen: 0),
      );

  @override
  ValueListenable<bool> get sendingOff => ValueNotifier<bool>(false);
  @override
  ValueListenable<bool> get warningDismissed => ValueNotifier<bool>(false);
  @override
  Future<ApocalypseState> refresh() async {
    events.add('refresh');
    state.value = nextState;
    return nextState;
  }

  void dispose() => state.dispose();
}

class _Env extends Fake implements ActiveEnvironmentReader {
  @override
  Future<Result<Environment, PreferencesFailure>>
  readActiveEnvironment() async => const Ok(Environment.regtest);
}

class _Fees extends Fake implements Fees {
  Result<FeeOptions, FeesFailure> res;
  _Fees(this.res);
  @override
  Future<Result<FeeOptions, FeesFailure>> estimate(
    Network network, {
    FeeSource? source,
  }) async => res;
}

void main() {
  final words = '${'abandon ' * 11}about'.split(' ');
  late Directory scratch;
  late Secrets secrets;
  late Secret importedSecret;

  setUpAll(() async {
    scratch = Directory.systemTemp.createTempSync('pa_send_test_');
    FakeSecureStoragePlatform().install();
    secrets = Secrets(
      authority: unlockedSessionAuthority(),
      scratchDirectory: () async => scratch.path,
    );
    importedSecret = (await secrets.import(
      words: words,
      language: Language.english,
    ) as Ok<Secret, SecretFailure>).value;
    expect(
      await importedSecret.hashcover.signAndBroadcast(
        wallet: _Wallet(),
        prepared: _Prepared(
          amountSat: BigInt.from(1000),
          feeSat: BigInt.from(100),
          path: SpendPath.ecc,
        ),
        electrumUrl: 'tcp://127.0.0.1:50001',
      ),
      isA<Ok<String, SecretFailure>>(),
    );
  });

  tearDownAll(() {
    scratch.deleteSync(recursive: true);
  });

  final addressField = find.descendant(
    of: find.byType(BullPaymentDestinationInput),
    matching: find.byType(TextField),
  );
  final amountField = find.descendant(
    of: find.byType(BullAmountInput),
    matching: find.byType(TextField),
  );
  bool continueDisabled(WidgetTester t) => t
      .widget<BullButton>(find.widgetWithText(BullButton, 'Continue'))
      .disabled;

  Future<void> enterRecipient(WidgetTester t, String address) async {
    await t.enterText(addressField, address);
    await t.pump();
    await t.tap(find.widgetWithText(BullButton, 'Continue'));
    await t.pumpAndSettle();
  }

  Future<void> pumpUntilFound(
    WidgetTester t,
    Finder finder, {
    bool settle = true,
  }) async {
    final clock = Stopwatch()..start();
    while (t.widgetList(finder).isEmpty &&
        clock.elapsed < const Duration(seconds: 20)) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await t.pump();
    }
    expect(finder, findsOneWidget);
    if (settle) await t.pumpAndSettle();
  }

  Future<(GoRouter, _Wallet, _Facade, _Apoc)> mountRouter(
    WidgetTester t, {
    required ApocalypseState nextApoc,
    ApocalypseState? initialApoc,
    Fees? fees,
    String? clipboardText,
    bool failSync = false,
    String initialLocation = '/wallet',
    PostApocalypseStatefulSigning Function()? statefulSigning,
  }) async {
    final wallet = _Wallet();
    final facade = _Facade(
      failSync ? const Err(PostApocalypseSyncFailure()) : Ok(wallet),
      importedSecret.id,
    );
    final apoc = _Apoc(wallet.events, nextApoc, initialState: initialApoc);
    String? clip = clipboardText;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'Clipboard.setData') {
            clip = (call.arguments as Map)['text'] as String?;
            return null;
          }
          if (call.method == 'Clipboard.getData') {
            return clip == null ? null : {'text': clip};
          }
          return null;
        });
    final router = GoRouter(
      initialLocation: initialLocation,
      routes: [
        GoRoute(
          path: '/wallet',
          builder: (ctx, _) => Scaffold(
            body: TextButton(
              onPressed: () => PostApocalypseNavigation.openSend(ctx),
              child: const Text('Wallet Home'),
            ),
          ),
        ),
        postApocalypseSendRoute(
          facade: facade,
          apocalypse: apoc,
          secrets: secrets,
          electrumUrl: () async => 'tcp://127.0.0.1:50001',
          activeEnvironment: _Env(),
          homePath: '/wallet',
          fees: fees,
          statefulSigning: statefulSigning,
        ),
      ],
    );
    addTearDown(() {
      facade.dispose();
      apoc.dispose();
      router.dispose();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null);
    });
    await t.pumpWidget(
      MaterialApp.router(
        theme: ThemeData(
          extensions: testBullExtensions,
          textTheme: testBullTypography.toTextTheme(),
        ),
        localizationsDelegates: const [
          postApocalypseLocalizationsDelegate,
          ...bullUiLocalizationsDelegates,
        ],
        supportedLocales: BullUiLocalizations.supportedLocales,
        routerConfig: router,
      ),
    );
    if (initialLocation == '/wallet') {
      await t.tap(find.text('Wallet Home'));
      await t.pumpAndSettle();
    } else {
      await t.pumpAndSettle();
    }
    return (router, wallet, facade, apoc);
  }

  testWidgets('canary 0 prepares ECC after refresh and shows review details', (
    t,
  ) async {
    final (_, wallet, _, _) = await mountRouter(
      t,
      nextApoc: const ApocalypseState(applies: true, on: false, lastSeen: 0),
      fees: _Fees(
        Ok(
          FeeOptions(
            fastest: const RelativeFee(7 * 250),
            economic: const RelativeFee(3 * 250),
            slow: const RelativeFee(250),
            minRelay: const RelativeFee(250),
          ),
        ),
      ),
      clipboardText: 'bcrt1qtestaddr',
    );
    expect(find.byType(SendPaymentView), findsOneWidget);
    expect(find.byType(BullPaymentDestinationInput), findsOneWidget);
    expect(find.byIcon(Icons.qr_code_scanner), findsOneWidget);
    expect(continueDisabled(t), isTrue);

    await t.tap(find.text('Paste'));
    await t.pumpAndSettle();
    expect(continueDisabled(t), isFalse);
    await t.tap(find.widgetWithText(BullButton, 'Continue'));
    await t.pumpAndSettle();

    expect(find.byType(BullAmountInput), findsOneWidget);
    expect(
      find.textContaining('Advanced settings · Fast · 7 sat/vB'),
      findsOneWidget,
    );
    await t.tap(find.textContaining('Advanced settings'));
    await t.pumpAndSettle();
    expect(find.byType(SendPaymentSettings), findsOneWidget);
    await t.tap(find.text('Custom'));
    await t.pumpAndSettle();
    expect(find.byType(SendCustomFeeEditor), findsOneWidget);
    await t.tap(
      find.descendant(
        of: find.byType(SendCustomFeeEditor),
        matching: find.byTooltip('Back'),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Close'));
    await t.pumpAndSettle();

    await t.enterText(amountField, '10000');
    await t.pump();
    expect(continueDisabled(t), isFalse);

    wallet.feeSat = BigInt.from(700);
    await t.tap(find.widgetWithText(BullButton, 'Continue'));
    await t.pumpAndSettle();

    expect(find.byType(PaymentReviewPage), findsOneWidget);
    expect(find.text('Note'), findsNothing);
    expect(wallet.events, ['refresh', 'prepare:ecc']);
    expect(wallet.lastPath, SpendPath.ecc);
    expect(wallet.lastAddress, 'bcrt1qtestaddr');
    expect(wallet.lastAmount, BigInt.from(10000));
    expect(wallet.lastFeeRate, BigInt.from(7));

    for (final s in [
      'Review payment',
      'To',
      'bcrt1qtestaddr',
      'You send',
      '10,000 sats',
      'Network fee',
      '700 sats',
      'Total',
      '10,700 sats',
    ]) {
      expect(find.text(s), findsOneWidget);
    }
    expect(find.textContaining('100 vB'), findsOneWidget);
    for (final forbidden in [
      'ECC',
      'SHRINCS',
      'stateless',
      'stateful',
      'post-quantum',
    ]) {
      expect(find.textContaining(forbidden), findsNothing);
    }

    await t.tap(find.widgetWithText(BullButton, 'Send'));
    await pumpUntilFound(t, find.text('PAYMENT SENT'), settle: false);
    expect(find.byType(TransactionDetailsPage), findsOneWidget);
    expect(find.byType(BullPaymentTransition), findsOneWidget);
    expect(wallet.lastBroadcastUrl, 'tcp://127.0.0.1:50001');

    await t.tap(find.text('Details'));
    await t.pumpAndSettle();
    expect(find.byType(PendingTransactionPage), findsOneWidget);
    expect(find.byType(TransactionDetailsRows), findsOneWidget);
    expect(find.text('Payment sent'), findsOneWidget);
    expect(find.text('abc123def456'), findsOneWidget);

    await t.ensureVisible(find.byTooltip('Copy Transaction ID'));
    await t.tap(find.byTooltip('Copy Transaction ID'));
    await t.pump();
    expect(
      (await Clipboard.getData(Clipboard.kTextPlain))?.text,
      'abc123def456',
    );
    await t.pump(const Duration(seconds: 4));

    await t.tap(find.byTooltip('Close'));
    await t.pumpAndSettle();
    expect(find.text('Wallet Home'), findsOneWidget);
  });

  testWidgets(
    'canary 1 uses stateless and MAX dialog fills balance minus fee',
    (t) async {
      final (_, wallet, _, _) = await mountRouter(
        t,
        nextApoc: const ApocalypseState(applies: true, on: true, lastSeen: 1),
      );
      await enterRecipient(t, 'bcrt1qall');
      expect(
        find.textContaining('Advanced settings · Fast · 2 sat/vB'),
        findsOneWidget,
      );
      await t.enterText(amountField, '5000');
      await t.pump();

      await t.ensureVisible(find.text('MAX'));
      await t.tap(find.text('MAX'));
      await t.pumpAndSettle();
      expect(find.byType(SendWholeBalanceDialog), findsOneWidget);
      expect(find.text('9,718 sats'), findsOneWidget);
      await t.tap(find.text('Send all'));
      await t.pumpAndSettle();

      await t.tap(find.widgetWithText(BullButton, 'Continue'));
      await t.pumpAndSettle();
      expect(wallet.lastPath, SpendPath.stateless);
      expect(wallet.lastAmount, isNull);
      expect(find.text('Signature'), findsOneWidget);
      expect(find.text('Stateless SHRINCS'), findsOneWidget);
      expect(find.textContaining('Stateless post-quantum fee'), findsNothing);
      expect(
        find.textContaining('Pays with post-quantum signatures'),
        findsNothing,
      );
    },
  );

  testWidgets('shows insufficient funds or generic error on failure', (
    t,
  ) async {
    final (_, wallet, _, _) = await mountRouter(
      t,
      nextApoc: const ApocalypseState(applies: true, on: false, lastSeen: 0),
    );
    await enterRecipient(t, 'bcrt1qfail');
    await t.enterText(amountField, '5000');
    await t.pump();

    wallet.prepareError = const HashcoverError.insufficientFunds('no funds');
    await t.tap(find.widgetWithText(BullButton, 'Continue'));
    await t.pumpAndSettle();
    expect(find.text('Not enough funds.'), findsOneWidget);

    wallet.prepareError = null;
    wallet.broadcastError = const HashcoverError.insufficientFunds('no funds');
    await t.tap(find.widgetWithText(BullButton, 'Continue'));
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(BullButton, 'Send'));
    await pumpUntilFound(t, find.text('Not enough funds.'));
    expect(find.text('Not enough funds.'), findsOneWidget);

    wallet.broadcastError = const HashcoverError.buildTx('boom');
    await t.tap(find.widgetWithText(BullButton, 'Send'));
    await pumpUntilFound(t, find.text('Could not send. Try again.'));
    expect(find.text('Could not send. Try again.'), findsOneWidget);
  });

  testWidgets('sync failure shows error and Done falls back to homePath', (
    t,
  ) async {
    final (_, _, facade, _) = await mountRouter(
      t,
      nextApoc: const ApocalypseState(applies: true, on: false, lastSeen: 0),
      fees: _Fees(const Err(FeeEstimateUnavailableFailure())),
      failSync: true,
      initialLocation: PostApocalypseNavigation.sendPath,
    );
    await enterRecipient(t, 'bcrt1qhome');
    expect(
      find.textContaining('Advanced settings · Fast · 2 sat/vB'),
      findsOneWidget,
    );
    await t.enterText(amountField, '5000');
    await t.pump();
    await t.tap(find.widgetWithText(BullButton, 'Continue'));
    await t.pumpAndSettle();
    expect(find.text('Could not send. Try again.'), findsOneWidget);

    final wallet = _Wallet();
    facade.syncResult = Ok(wallet);
    await t.tap(find.widgetWithText(BullButton, 'Continue'));
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(BullButton, 'Send'));
    await pumpUntilFound(t, find.text('PAYMENT SENT'), settle: false);
    await t.ensureVisible(find.text('Done'));
    await t.tap(find.text('Done'));
    await t.pumpAndSettle();
    expect(find.text('Wallet Home'), findsOneWidget);
  });

  Future<PostApocalypseStatefulSigning> setupSigning(
    _Wallet wallet, {
    bool statelessFallback = false,
    String? holderOverride,
    VoidCallback? onRead,
  }) async {
    final prev = SharedPreferencesAsyncPlatform.instance;
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    final prefs = PostApocalypsePreferencesRepository();
    await prefs.saveFingerprint(BitcoinNetwork.regtest, importedSecret.id);
    final wallets = HashcoverWalletRepository(
      secrets: secrets,
      supportDir: () async => scratch,
      opener: (_, _, _, _) async => Ok(wallet),
    );
    final source = PostApocalypseBackupSource(prefs: prefs, wallets: wallets);
    final myId = await source.phoneId();
    addTearDown(() {
      wallets.dispose();
      source.dispose();
      SharedPreferencesAsyncPlatform.instance = prev;
    });
    return PostApocalypseStatefulSigning(
      read: (_) async {
        onRead?.call();
        return statelessFallback
            ? const Err(BackupMetadataNotReadyFailure())
            : Ok(
                BackupHashcoverState(
                  key: _k1,
                  nextCounter: switch (wallet.counter) {
                    CounterState_Next(:final field0) => field0.toInt(),
                    _ => 5,
                  },
                  holder: holderOverride ?? myId,
                ),
              );
      },
      confirm: (_, _) async => const Ok(null),
      source: source,
    );
  }

  Future<void> fillAndReview(WidgetTester t, {Finder? waitFor}) async {
    await enterRecipient(t, 'bcrt1qtest');
    await t.enterText(amountField, '10000');
    await t.pump();
    await t.tap(find.widgetWithText(BullButton, 'Continue'));
    await pumpUntilFound(t, waitFor ?? find.text('Review payment'));
  }

  Future<_Wallet> mountWithService(
    WidgetTester t, {
    required bool on,
    bool? initialOn,
    bool statelessFallback = false,
    String? holderOverride,
    VoidCallback? onRead,
    void Function(_Apoc apoc)? onMount,
  }) async {
    late PostApocalypseStatefulSigning service;
    final (_, wallet, _, apoc) = await mountRouter(
      t,
      initialApoc: initialOn == null
          ? null
          : ApocalypseState(applies: true, on: initialOn, lastSeen: 1),
      nextApoc: ApocalypseState(applies: true, on: on, lastSeen: on ? 1 : 0),
      statefulSigning: () => service,
    );
    wallet.pathFees = {
      SpendPath.ecc: BigInt.from(200),
      SpendPath.stateful: BigInt.from(313),
      SpendPath.stateless: BigInt.from(1592),
    };
    service = await setupSigning(
      wallet,
      statelessFallback: statelessFallback,
      holderOverride: holderOverride,
      onRead: onRead,
    );
    onMount?.call(apoc);
    return wallet;
  }

  testWidgets('canary 1 stateful service shows fee and sends reservation', (
    t,
  ) async {
    final wallet = await mountWithService(t, on: true);
    await fillAndReview(t);
    expect(find.text('313 sats'), findsOneWidget);
    expect(find.text('10,313 sats'), findsOneWidget);
    expect(find.text('Signature'), findsOneWidget);
    expect(find.text('Stateful SHRINCS'), findsOneWidget);
    expect(
      t.getTopLeft(find.text('Signature')).dy,
      greaterThan(t.getBottomLeft(find.text('From')).dy),
    );
    expect(
      t.getBottomLeft(find.text('Signature')).dy,
      lessThan(t.getTopLeft(find.text('Network fee')).dy),
    );
    expect(find.textContaining('Stateful post-quantum fee'), findsNothing);
    expect(
      find.textContaining('Pays with post-quantum signatures'),
      findsNothing,
    );

    await t.tap(find.widgetWithText(BullButton, 'Send'));
    await pumpUntilFound(t, find.text('PAYMENT SENT'), settle: false);
    expect(wallet.lastBroadcastPath, SpendPath.stateful);
    expect(wallet.lastReservation, same(wallet.issuedReservation));
  });

  testWidgets('canary 1 stateless fallback sends no reservation', (t) async {
    final wallet = await mountWithService(t, on: true, statelessFallback: true);
    await fillAndReview(t);
    expect(find.text('1,592 sats'), findsOneWidget);

    await t.tap(find.widgetWithText(BullButton, 'Send'));
    await pumpUntilFound(t, find.text('PAYMENT SENT'), settle: false);
    expect(wallet.lastBroadcastPath, SpendPath.stateless);
    expect(wallet.lastReservation, isNull);
  });

  testWidgets('service Err shows insufficient funds or generic error', (
    t,
  ) async {
    final wallet = await mountWithService(t, on: true, statelessFallback: true);
    wallet.prepareError = const HashcoverError.insufficientFunds('no funds');
    await fillAndReview(t, waitFor: find.text('Not enough funds.'));
    expect(find.text('Not enough funds.'), findsOneWidget);

    wallet.prepareError = const HashcoverError.buildTx('boom');
    await t.tap(find.widgetWithText(BullButton, 'Continue'));
    await pumpUntilFound(t, find.text('Could not send. Try again.'));
    expect(find.text('Could not send. Try again.'), findsOneWidget);
  });

  testWidgets(
    'canary changing between Review and Send re-prepares and shows notice',
    (t) async {
      late _Apoc apoc;
      final wallet = await mountWithService(
        t,
        on: false,
        onMount: (a) => apoc = a,
      );
      await fillAndReview(t);
      expect(find.text('200 sats'), findsOneWidget);

      apoc.nextState = const ApocalypseState(
        applies: true,
        on: true,
        lastSeen: 1,
      );
      await t.tap(find.widgetWithText(BullButton, 'Send'));
      await pumpUntilFound(
        t,
        find.text('The network fee changed. Check it and send again.'),
      );
      expect(wallet.events, [
        'refresh',
        'prepare:ecc',
        'refresh',
        'prepare:stateful',
      ]);
      expect(wallet.lastPrepared, isNull);
      expect(find.text('313 sats'), findsOneWidget);

      await t.tap(find.widgetWithText(BullButton, 'Send'));
      await pumpUntilFound(t, find.text('PAYMENT SENT'), settle: false);
      expect(wallet.lastBroadcastPath, SpendPath.stateful);
      expect(wallet.lastReservation, same(wallet.issuedReservation));
    },
  );

  testWidgets('null getter stays stateless on Send with no reservation', (
    t,
  ) async {
    final (_, wallet, _, _) = await mountRouter(
      t,
      nextApoc: const ApocalypseState(applies: true, on: true, lastSeen: 1),
    );
    await fillAndReview(t);
    expect(wallet.events, ['refresh', 'prepare:stateless']);

    await t.tap(find.widgetWithText(BullButton, 'Send'));
    await pumpUntilFound(t, find.text('PAYMENT SENT'), settle: false);
    expect(wallet.lastBroadcastPath, SpendPath.stateless);
    expect(wallet.lastReservation, isNull);
  });

  Future<void> scanText(WidgetTester t, String raw) async {
    await t.tap(find.text('Scan'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 350));
    expect(find.byType(FullScreenScannerView), findsOneWidget);
    final scanner = t.widget<FullScreenScannerView>(
      find.byType(FullScreenScannerView),
    );
    scanner.onScannedPaymentRequest(raw);
    Navigator.of(t.element(find.byType(FullScreenScannerView))).pop();
    await t.pumpAndSettle();
  }

  Future<void> expectBip21Filled(WidgetTester t, _Wallet wallet) async {
    expect(
      t
          .widget<BullPaymentDestinationInput>(
            find.byType(BullPaymentDestinationInput),
          )
          .value,
      _tb1zAddr,
    );
    expect(continueDisabled(t), isFalse);
    await t.tap(find.widgetWithText(BullButton, 'Continue'));
    await t.pumpAndSettle();
    expect(t.widget<TextField>(amountField).controller?.text, '25,000');
    expect(continueDisabled(t), isFalse);
    await t.tap(find.widgetWithText(BullButton, 'Continue'));
    await t.pumpAndSettle();
    expect(wallet.lastAddress, _tb1zAddr);
    expect(wallet.lastAmount, BigInt.from(25000));
  }

  testWidgets(
    'tapping Scan pushes FullScreenScannerView and BIP21 fills address and sats',
    (t) async {
      final (_, wallet, _, _) = await mountRouter(
        t,
        nextApoc: const ApocalypseState(applies: true, on: false, lastSeen: 0),
      );
      await scanText(t, 'bitcoin:$_tb1zAddr?amount=0.00025');
      await expectBip21Filled(t, wallet);
    },
  );

  testWidgets('scanning a bare address fills only the address', (t) async {
    await mountRouter(
      t,
      nextApoc: const ApocalypseState(applies: true, on: false, lastSeen: 0),
    );
    await scanText(t, _tb1zAddr);
    expect(
      t
          .widget<BullPaymentDestinationInput>(
            find.byType(BullPaymentDestinationInput),
          )
          .value,
      _tb1zAddr,
    );
    await t.tap(find.widgetWithText(BullButton, 'Continue'));
    await t.pumpAndSettle();
    expect(t.widget<TextField>(amountField).controller?.text ?? '', isEmpty);
    expect(continueDisabled(t), isTrue);
  });

  testWidgets('pasting a bitcoin: link fills address and amount', (t) async {
    final (_, wallet, _, _) = await mountRouter(
      t,
      nextApoc: const ApocalypseState(applies: true, on: false, lastSeen: 0),
      clipboardText: 'bitcoin:$_tb1zAddr?amount=0.00025',
    );
    await t.tap(find.text('Paste'));
    await t.pumpAndSettle();
    await expectBip21Filled(t, wallet);
  });

  testWidgets('upper-case BITCOIN: scheme parses address and amount', (
    t,
  ) async {
    final (_, wallet, _, _) = await mountRouter(
      t,
      nextApoc: const ApocalypseState(applies: true, on: false, lastSeen: 0),
      clipboardText: 'BITCOIN:$_tb1zAddr?amount=0.00025',
    );
    await t.tap(find.text('Paste'));
    await t.pumpAndSettle();
    await expectBip21Filled(t, wallet);
  });

  testWidgets(
    'stateless fallback when other phone holds counter shows Stateless SHRINCS and previews Max stateless',
    (t) async {
      final wallet = await mountWithService(
        t,
        on: true,
        initialOn: true,
        holderOverride: 'other-phone-holder-id',
      );
      await enterRecipient(t, 'bcrt1qother');
      await t.ensureVisible(find.text('MAX'));
      await t.tap(find.text('MAX'));
      await pumpUntilFound(t, find.byType(SendWholeBalanceDialog));
      expect(wallet.lastPath, SpendPath.stateless);
      expect(find.text('− 1,592 sats'), findsOneWidget);
      await t.tap(find.text('Send all'));
      await t.pumpAndSettle();

      await t.tap(find.widgetWithText(BullButton, 'Continue'));
      await pumpUntilFound(t, find.text('Review payment'));
      expect(find.text('Signature'), findsOneWidget);
      expect(find.text('Stateless SHRINCS'), findsOneWidget);
      expect(find.text('1,592 sats'), findsOneWidget);

      await t.tap(find.widgetWithText(BullButton, 'Send'));
      await pumpUntilFound(t, find.text('PAYMENT SENT'), settle: false);
      expect(wallet.lastBroadcastPath, SpendPath.stateless);
      expect(wallet.lastReservation, isNull);
    },
  );

  testWidgets(
    'apocalypse off hides Signature row, stateless switch, and ECC note',
    (t) async {
      await mountWithService(t, on: false, initialOn: false);
      expect(find.byType(EccSpendsDisabledNote), findsNothing);
      expect(find.text('ECC spends disabled.'), findsNothing);

      await enterRecipient(t, 'bcrt1qoff');
      await t.tap(find.textContaining('Advanced settings'));
      await t.pumpAndSettle();
      expect(find.text('Use stateless SHRINCS'), findsNothing);
      await t.tap(find.byTooltip('Close'));
      await t.pumpAndSettle();

      await t.enterText(amountField, '10000');
      await t.pump();
      await t.tap(find.widgetWithText(BullButton, 'Continue'));
      await pumpUntilFound(t, find.text('Review payment'));
      expect(find.text('Signature'), findsNothing);
    },
  );

  testWidgets(
    'switch on skips statefulSigning, previews Max and prepares stateless, and does not persist',
    (t) async {
      final prev = SharedPreferencesAsyncPlatform.instance;
      SharedPreferencesAsyncPlatform.instance =
          InMemorySharedPreferencesAsync.empty();
      final prefs = PostApocalypsePreferencesRepository();
      final wallets = HashcoverWalletRepository(
        secrets: secrets,
        supportDir: () async => scratch,
      );
      final source = PostApocalypseBackupSource(prefs: prefs, wallets: wallets);
      final failSigning = PostApocalypseStatefulSigning(
        read: (_) => fail('statefulSigning must not be called'),
        confirm: (_, _) => fail('statefulSigning must not be called'),
        source: source,
      );
      addTearDown(() {
        wallets.dispose();
        source.dispose();
        SharedPreferencesAsyncPlatform.instance = prev;
      });

      final (_, wallet, _, _) = await mountRouter(
        t,
        initialApoc: const ApocalypseState(
          applies: true,
          on: true,
          lastSeen: 1,
        ),
        nextApoc: const ApocalypseState(applies: true, on: true, lastSeen: 1),
        statefulSigning: () => failSigning,
      );
      wallet.pathFees = {
        SpendPath.stateful: BigInt.from(313),
        SpendPath.stateless: BigInt.from(1592),
      };

      await enterRecipient(t, 'bcrt1qswitch');
      await t.tap(find.textContaining('Advanced settings'));
      await t.pumpAndSettle();
      expect(find.text('Use stateless SHRINCS'), findsOneWidget);
      expect(find.text('Costs about 5 times more.'), findsOneWidget);
      expect(t.widget<BullSwitch>(find.byType(BullSwitch)).value, isFalse);

      await t.tap(find.text('Use stateless SHRINCS'));
      await t.pumpAndSettle();
      expect(t.widget<BullSwitch>(find.byType(BullSwitch)).value, isTrue);
      await t.tap(find.byTooltip('Close'));
      await t.pumpAndSettle();

      await t.ensureVisible(find.text('MAX'));
      await t.tap(find.text('MAX'));
      await pumpUntilFound(t, find.byType(SendWholeBalanceDialog));
      expect(wallet.lastPath, SpendPath.stateless);
      expect(find.text('− 1,592 sats'), findsOneWidget);
      await t.tap(find.text('Send all'));
      await t.pumpAndSettle();

      await t.tap(find.widgetWithText(BullButton, 'Continue'));
      await pumpUntilFound(t, find.text('Review payment'));
      expect(wallet.lastPath, SpendPath.stateless);
      expect(find.text('Signature'), findsOneWidget);
      expect(find.text('Stateless SHRINCS'), findsOneWidget);

      await t.tap(find.widgetWithText(BullButton, 'Send'));
      await pumpUntilFound(t, find.text('PAYMENT SENT'), settle: false);
      expect(wallet.lastBroadcastPath, SpendPath.stateless);
      expect(wallet.lastReservation, isNull);
      await t.tap(find.byTooltip('Close'));
      await t.pumpAndSettle();

      await t.tap(find.text('Wallet Home'));
      await t.pumpAndSettle();
      await enterRecipient(t, 'bcrt1qfresh');
      await t.tap(find.textContaining('Advanced settings'));
      await t.pumpAndSettle();
      expect(t.widget<BullSwitch>(find.byType(BullSwitch)).value, isFalse);
    },
  );

  testWidgets('no statefulSigning hides Use stateless SHRINCS switch', (
    t,
  ) async {
    await mountRouter(
      t,
      initialApoc: const ApocalypseState(applies: true, on: true, lastSeen: 1),
      nextApoc: const ApocalypseState(applies: true, on: true, lastSeen: 1),
    );
    await enterRecipient(t, 'bcrt1qnosig');
    await t.tap(find.textContaining('Advanced settings'));
    await t.pumpAndSettle();
    expect(find.text('Use stateless SHRINCS'), findsNothing);
  });

  testWidgets(
    'ECC spends disabled note shows first on Send only while apocalypse is active',
    (t) async {
      final (_, _, _, apoc) = await mountRouter(
        t,
        initialApoc: const ApocalypseState(
          applies: true,
          on: false,
          lastSeen: 0,
        ),
        nextApoc: const ApocalypseState(applies: true, on: false, lastSeen: 0),
      );
      expect(find.byType(EccSpendsDisabledNote), findsNothing);

      apoc.state.value = const ApocalypseState(
        applies: true,
        on: true,
        lastSeen: 1,
      );
      await t.pumpAndSettle();
      expect(find.byType(EccSpendsDisabledNote), findsOneWidget);
      expect(find.text('ECC spends disabled.'), findsOneWidget);
      expect(
        find.text('Only post-quantum transactions allowed.'),
        findsOneWidget,
      );
      expect(
        t.getBottomLeft(find.byType(EccSpendsDisabledNote)).dy,
        lessThan(t.getTopLeft(find.text('Recipient').last).dy),
      );
      expect(
        t.getTopLeft(find.byType(EccSpendsDisabledNote)).dy,
        greaterThanOrEqualTo(t.getBottomLeft(find.byType(BullStepBar)).dy),
      );

      apoc.state.value = const ApocalypseState(
        applies: true,
        on: false,
        lastSeen: 0,
      );
      await t.pumpAndSettle();
      expect(find.byType(EccSpendsDisabledNote), findsNothing);
    },
  );

  testWidgets(
    'sent page renders review amount and fee after prepared handles are consumed',
    (t) async {
      final wallet = await mountWithService(t, on: true);
      await fillAndReview(t);
      await t.tap(find.widgetWithText(BullButton, 'Send'));
      await pumpUntilFound(t, find.text('PAYMENT SENT'), settle: false);
      expect(t.takeException(), isNull);
      await t.tap(find.text('Details'));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      expect(find.text('10,000 sats'), findsWidgets);
      expect(find.text('313 sats'), findsOneWidget);
      expect(find.text('10,313 sats'), findsOneWidget);
      expect(() => wallet.lastPrepared?.amountSat, throwsStateError);
    },
  );

  testWidgets(
    'review page does not throw when rebuilt while broadcast is in flight',
    (t) async {
      late _Apoc apoc;
      final wallet = await mountWithService(
        t,
        on: true,
        onMount: (a) => apoc = a,
      );
      await fillAndReview(t);
      final gate = Completer<void>();
      wallet.broadcastGate = gate;
      await t.tap(find.widgetWithText(BullButton, 'Send'));
      final s = Stopwatch()..start();
      while (!wallet.events.contains('broadcast') &&
          s.elapsedMilliseconds < 20000) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await t.pump();
      }
      apoc.state.value = const ApocalypseState(applies: true, on: true);
      await t.pump();
      await t.pump(const Duration(milliseconds: 50));
      expect(t.takeException(), isNull);
      expect(find.byType(PaymentReviewPage), findsOneWidget);
      expect(find.text('10,000 sats'), findsOneWidget);
      expect(find.text('313 sats'), findsOneWidget);

      gate.complete();
      await pumpUntilFound(t, find.text('PAYMENT SENT'), settle: false);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'broadcast failure re-prepares fresh draft and retry uses new PreparedSend',
    (t) async {
      final wallet = await mountWithService(t, on: true);
      await fillAndReview(t);
      wallet.broadcastError = const HashcoverError.buildTx('boom');
      await t.tap(find.widgetWithText(BullButton, 'Send'));
      await pumpUntilFound(t, find.text('Could not send. Try again.'));
      expect(t.takeException(), isNull);
      final firstPrepared = wallet.lastPrepared;
      expect(firstPrepared, isNotNull);

      wallet.broadcastError = null;
      await t.tap(find.widgetWithText(BullButton, 'Send'));
      await pumpUntilFound(t, find.text('PAYMENT SENT'), settle: false);
      expect(t.takeException(), isNull);
      expect(wallet.lastPrepared, isNot(same(firstPrepared)));
    },
  );

  testWidgets(
    'broadcast failure with failing re-prepare returns to form without reusing draft',
    (t) async {
      final wallet = await mountWithService(t, on: true);
      await fillAndReview(t);
      wallet.broadcastError = const HashcoverError.buildTx('boom');
      wallet.prepareError = const HashcoverError.insufficientFunds('no funds');
      await t.tap(find.widgetWithText(BullButton, 'Send'));
      await pumpUntilFound(t, find.text('Not enough funds.'));
      expect(t.takeException(), isNull);
      expect(find.byType(SendPaymentView), findsOneWidget);
      expect(find.byType(PaymentReviewPage), findsNothing);
    },
  );

  testWidgets(
    'Use stateless SHRINCS switch skips statefulSigning.prepare and passes SpendPath.stateless on review',
    (t) async {
      var read = 0;
      final wallet = await mountWithService(
        t,
        on: true,
        initialOn: true,
        onRead: () => read++,
      );
      await enterRecipient(t, 'bcrt1qstateless');
      await t.tap(find.textContaining('Advanced settings'));
      await t.pumpAndSettle();
      await t.tap(find.text('Use stateless SHRINCS'));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Close'));
      await t.pumpAndSettle();
      await t.enterText(amountField, '10000');
      await t.pump();
      await t.tap(find.widgetWithText(BullButton, 'Continue'));
      await pumpUntilFound(t, find.text('Review payment'));
      expect(read, 0);
      expect(wallet.lastPath, SpendPath.stateless);
      expect(wallet.events, ['refresh', 'prepare:stateless']);
      expect(find.text('Stateless SHRINCS'), findsOneWidget);
      expect(find.text('1,592 sats'), findsOneWidget);
    },
  );
}
