import 'dart:async';
import 'dart:io';

import 'package:address_view/payment_destination.dart'
    show FullScreenScannerView;
import 'package:apocalypse/apocalypse.dart';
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

const _regtestAddr = 'bcrt1qw508d6qejxtdg4y5r3zarvary0c5xw7kygt080';
const _regtestAddr2 = 'bcrt1qzyg3zyg3zyg3zyg3zyg3zyg3zyg3zyg3lgth6c';
const _bcrt1zAddr =
    'bcrt1zqqqsyqcyq5rqwzqfpg9scrgwpugpzysnzs23v9ccrydpk8qarc0s6cwaju';
const _tb1zAddr =
    'tb1zqqqsyqcyq5rqwzqfpg9scrgwpugpzysnzs23v9ccrydpk8qarc0shpym8x';
const _mainnetAddr = 'bc1qw508d6qejxtdg4y5r3zarvary0c5xw7kv8f3t4';
const _k1 =
    '0123456789abcdef0123456789abcdef0123456789abcdef'
    '0123456789abcdef0123456789abcdef0123456789abcdef';

Finder _barTitle(String text) => find.text(text.toUpperCase());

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

class _Electrum implements PostApocalypseElectrum {
  List<ElectrumConnection> servers = const [
    ElectrumConnection(
      url: 'tcp://127.0.0.1:50001',
      retry: 1,
      validateDomain: false,
    ),
  ];

  @override
  Future<Result<T, PostApocalypseFailure>> run<T>({
    required BitcoinNetwork network,
    required Future<T> Function(ElectrumConnection connection) operation,
  }) async {
    for (final conn in servers) {
      try {
        return Ok(await operation(conn));
      } on Exception {
        // Fall through to the next server.
      }
    }
    return const Err(PostApocalypseSyncFailure());
  }
}

class _Wallet extends Fake implements HashcoverWallet {
  final List<String> events = [];
  final List<String> ops = [];
  BigInt? lastAmount;
  BigInt? lastFeeRate;
  SpendPath? lastPath;
  String? lastAddress;
  ElectrumConnection? lastBroadcastConnection;
  final List<ElectrumConnection> broadcastConnections = [];
  final List<String> broadcastRawHexes = [];
  PreparedSend? lastPrepared;
  SpendPath? lastBroadcastPath;
  CounterReservation? lastReservation;
  Completer<void>? broadcastGate;
  Completer<HashcoverBalance>? balanceGate;
  Object? prepareError;
  Object? signError;
  Object? broadcastError;
  String txid = 'abc123def456';
  BigInt feeSat = BigInt.from(282);
  Map<SpendPath, BigInt> pathFees = const {};
  CounterState counter = CounterState.next(BigInt.from(5));
  int? highestUsed;
  int counterStateCalls = 0;
  int reserveCalls = 0;
  int signCalls = 0;
  int broadcastCalls = 0;
  int _signSeq = 0;
  bool failOnStatefulPrepare = false;
  bool failOnReserve = false;
  CounterReservation? issuedReservation;
  HashcoverBalance walletBalance = HashcoverBalance(
    confirmedSat: BigInt.from(10000),
    pendingSat: BigInt.zero,
  );

  @override
  Future<HashcoverBalance> balance() async {
    final gate = balanceGate;
    if (gate != null) return gate.future;
    return walletBalance;
  }

  @override
  Future<String> shrincsPublicKeyHex() async => _k1;
  @override
  Future<BigInt> statefulCapacity() async => BigInt.from(256);
  @override
  Future<CounterState> counterState() async {
    counterStateCalls++;
    return counter;
  }

  @override
  Future<BigInt?> highestUsedCounter() async => switch (highestUsed) {
    final h? => BigInt.from(h),
    null => null,
  };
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
    ops.add('prepare:${path.name}');
    if (failOnStatefulPrepare && path == SpendPath.stateful) {
      fail('stateful prepare must not be called');
    }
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
    reserveCalls++;
    ops.add('reserve');
    if (failOnReserve) fail('reserve must not be called');
    final first = switch (counter) {
      CounterState_Next(:final field0) => field0.toInt(),
      _ => 0,
    };
    counter = CounterState.next(BigInt.from(first + prepared.shrincsInputs));
    return issuedReservation = _Res(first, prepared.shrincsInputs);
  }

  @override
  Future<SignedTransaction> sign({
    required PreparedSend prepared,
    CounterReservation? reservation,
    required String mnemonic,
    String? passphrase,
  }) async {
    signCalls++;
    events.add('sign');
    ops.add('sign');
    lastPrepared = prepared;
    lastReservation = reservation;
    lastBroadcastPath = prepared.path;
    if (prepared is _Prepared) prepared._consumed = true;
    if (reservation is _Res) reservation._consumed = true;
    final err = signError;
    if (err != null) throw err;
    _signSeq++;
    return SignedTransaction(rawTxHex: 'deadbeef$_signSeq', txid: txid);
  }

  @override
  Future<String> broadcast({
    required String rawTxHex,
    required ElectrumConnection connection,
  }) async {
    broadcastCalls++;
    events.add('broadcast');
    ops.add('broadcast');
    broadcastRawHexes.add(rawTxHex);
    broadcastConnections.add(connection);
    lastBroadcastConnection = connection;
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
  Environment env;
  _Env([this.env = Environment.regtest]);
  @override
  Future<Result<Environment, PreferencesFailure>>
  readActiveEnvironment() async => Ok(env);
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
      await importedSecret.hashcover.sign(
        wallet: _Wallet(),
        prepared: _Prepared(
          amountSat: BigInt.from(1000),
          feeSat: BigInt.from(100),
          path: SpendPath.ecc,
        ),
      ),
      isA<Ok<SignedTransaction, SecretFailure>>(),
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
    ValueNotifier<String?>? clipboard,
    Environment environment = Environment.regtest,
    bool failSync = false,
    String initialLocation = '/wallet',
    bool openSend = true,
    PostApocalypseStatefulSigning Function()? statefulSigning,
    _Electrum? electrum,
    int? balanceSat,
    Completer<HashcoverBalance>? balanceGate,
  }) async {
    final wallet = _Wallet();
    if (balanceSat != null) {
      wallet.walletBalance = HashcoverBalance(
        confirmedSat: BigInt.from(balanceSat),
        pendingSat: BigInt.zero,
      );
    }
    wallet.balanceGate = balanceGate;
    final facade = _Facade(
      failSync ? const Err(PostApocalypseSyncFailure()) : Ok(wallet),
      importedSecret.id,
    );
    final apoc = _Apoc(wallet.events, nextApoc, initialState: initialApoc);
    var clip = clipboardText;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'Clipboard.setData') {
            final text = (call.arguments as Map)['text'] as String?;
            if (clipboard != null) {
              clipboard.value = text;
            } else {
              clip = text;
            }
            return null;
          }
          if (call.method == 'Clipboard.getData') {
            final value = clipboard != null ? clipboard.value : clip;
            return value == null ? null : {'text': value};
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
          electrum: electrum ?? _Electrum(),
          activeEnvironment: _Env(environment),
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
    if (initialLocation == '/wallet' && openSend) {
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
      clipboardText: _regtestAddr,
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
    expect(wallet.lastAddress, _regtestAddr);
    expect(wallet.lastAmount, BigInt.from(10000));
    expect(wallet.lastFeeRate, BigInt.from(7));

    expect(_barTitle('Review payment'), findsOneWidget);
    for (final s in [
      'To',
      _regtestAddr,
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
    expect(wallet.lastBroadcastConnection?.url, 'tcp://127.0.0.1:50001');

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
      await enterRecipient(t, _regtestAddr);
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
    await enterRecipient(t, _regtestAddr);
    await t.enterText(amountField, '5000');
    await t.pump();

    wallet.prepareError = const HashcoverError.insufficientFunds('no funds');
    await t.tap(find.widgetWithText(BullButton, 'Continue'));
    await t.pumpAndSettle();
    expect(find.text('Not enough funds.'), findsOneWidget);

    wallet.prepareError = null;
    wallet.signError = const HashcoverError.insufficientFunds('no funds');
    await t.tap(find.widgetWithText(BullButton, 'Continue'));
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(BullButton, 'Send'));
    await pumpUntilFound(t, find.text('Not enough funds.'));
    expect(find.text('Not enough funds.'), findsOneWidget);

    wallet.signError = const HashcoverError.buildTx('boom');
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
    await enterRecipient(t, _regtestAddr);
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
    bool otherPhoneFlag = false,
  }) async {
    final prev = SharedPreferencesAsyncPlatform.instance;
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    final prefs = PostApocalypsePreferencesRepository();
    if (statelessFallback) wallet.counter = const CounterState.unknown();
    if (otherPhoneFlag) {
      await prefs.saveOtherPhoneSigned(BitcoinNetwork.regtest, _k1);
    }
    addTearDown(() => SharedPreferencesAsyncPlatform.instance = prev);
    return PostApocalypseStatefulSigning(prefs: prefs);
  }

  Future<void> fillAndReview(WidgetTester t, {Finder? waitFor}) async {
    await enterRecipient(t, _regtestAddr);
    await t.enterText(amountField, '10000');
    await t.pump();
    await t.tap(find.widgetWithText(BullButton, 'Continue'));
    await pumpUntilFound(t, waitFor ?? _barTitle('Review payment'));
  }

  Future<_Wallet> mountWithService(
    WidgetTester t, {
    required bool on,
    bool? initialOn,
    bool statelessFallback = false,
    bool otherPhoneFlag = false,
    _Electrum? electrum,
    int? balanceSat,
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
      electrum: electrum,
      balanceSat: balanceSat,
    );
    wallet.pathFees = {
      SpendPath.ecc: BigInt.from(200),
      SpendPath.stateful: BigInt.from(313),
      SpendPath.stateless: BigInt.from(1592),
    };
    service = await setupSigning(
      wallet,
      statelessFallback: statelessFallback,
      otherPhoneFlag: otherPhoneFlag,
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
      _bcrt1zAddr,
    );
    expect(continueDisabled(t), isFalse);
    await t.tap(find.widgetWithText(BullButton, 'Continue'));
    await t.pumpAndSettle();
    expect(t.widget<TextField>(amountField).controller?.text, '25,000');
    expect(continueDisabled(t), isFalse);
    await t.tap(find.widgetWithText(BullButton, 'Continue'));
    await t.pumpAndSettle();
    expect(wallet.lastAddress, _bcrt1zAddr);
    expect(wallet.lastAmount, BigInt.from(25000));
  }

  testWidgets(
    'tapping Scan pushes FullScreenScannerView and BIP21 fills address and sats',
    (t) async {
      final (_, wallet, _, _) = await mountRouter(
        t,
        nextApoc: const ApocalypseState(applies: true, on: false, lastSeen: 0),
        balanceSat: 50000,
      );
      await scanText(t, 'bitcoin:$_bcrt1zAddr?amount=0.00025');
      await expectBip21Filled(t, wallet);
    },
  );

  testWidgets('scanning a bare address fills only the address', (t) async {
    await mountRouter(
      t,
      nextApoc: const ApocalypseState(applies: true, on: false, lastSeen: 0),
    );
    await scanText(t, _bcrt1zAddr);
    expect(
      t
          .widget<BullPaymentDestinationInput>(
            find.byType(BullPaymentDestinationInput),
          )
          .value,
      _bcrt1zAddr,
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
      clipboardText: 'bitcoin:$_bcrt1zAddr?amount=0.00025',
      balanceSat: 50000,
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
      clipboardText: 'BITCOIN:$_bcrt1zAddr?amount=0.00025',
      balanceSat: 50000,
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
        otherPhoneFlag: true,
      );
      await enterRecipient(t, _regtestAddr);
      await t.ensureVisible(find.text('MAX'));
      await t.tap(find.text('MAX'));
      await pumpUntilFound(t, find.byType(SendWholeBalanceDialog));
      expect(wallet.lastPath, SpendPath.stateless);
      expect(find.text('− 1,592 sats'), findsOneWidget);
      await t.tap(find.text('Send all'));
      await t.pumpAndSettle();

      await t.tap(find.widgetWithText(BullButton, 'Continue'));
      await pumpUntilFound(t, _barTitle('Review payment'));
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

      await enterRecipient(t, _regtestAddr);
      await t.tap(find.textContaining('Advanced settings'));
      await t.pumpAndSettle();
      expect(find.text('Use stateless SHRINCS'), findsNothing);
      await t.tap(find.byTooltip('Close'));
      await t.pumpAndSettle();

      await t.enterText(amountField, '10000');
      await t.pump();
      await t.tap(find.widgetWithText(BullButton, 'Continue'));
      await pumpUntilFound(t, _barTitle('Review payment'));
      expect(find.text('Signature'), findsNothing);
    },
  );

  testWidgets(
    'switch on skips statefulSigning, previews Max and prepares stateless, and does not persist',
    (t) async {
      final wallet = await mountWithService(t, on: true, initialOn: true);
      wallet.failOnStatefulPrepare = true;
      wallet.failOnReserve = true;

      await enterRecipient(t, _regtestAddr);
      final counterChecksAtOpen = wallet.counterStateCalls;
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
      await pumpUntilFound(t, _barTitle('Review payment'));
      expect(wallet.lastPath, SpendPath.stateless);
      expect(find.text('Signature'), findsOneWidget);
      expect(find.text('Stateless SHRINCS'), findsOneWidget);

      await t.tap(find.widgetWithText(BullButton, 'Send'));
      await pumpUntilFound(t, find.text('PAYMENT SENT'), settle: false);
      expect(wallet.lastBroadcastPath, SpendPath.stateless);
      expect(wallet.lastReservation, isNull);
      expect(wallet.counterStateCalls, counterChecksAtOpen);
      await t.tap(find.byTooltip('Close'));
      await t.pumpAndSettle();

      await t.tap(find.text('Wallet Home'));
      await t.pumpAndSettle();
      await enterRecipient(t, _regtestAddr2);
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
    await enterRecipient(t, _regtestAddr);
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
      wallet.signError = const HashcoverError.buildTx('boom');
      await t.tap(find.widgetWithText(BullButton, 'Send'));
      await pumpUntilFound(t, find.text('Could not send. Try again.'));
      expect(t.takeException(), isNull);
      final firstPrepared = wallet.lastPrepared;
      expect(firstPrepared, isNotNull);

      wallet.signError = null;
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
      wallet.signError = const HashcoverError.buildTx('boom');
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
      final wallet = await mountWithService(t, on: true, initialOn: true);
      await enterRecipient(t, _regtestAddr);
      final counterChecksAtOpen = wallet.counterStateCalls;
      await t.tap(find.textContaining('Advanced settings'));
      await t.pumpAndSettle();
      await t.tap(find.text('Use stateless SHRINCS'));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Close'));
      await t.pumpAndSettle();
      await t.enterText(amountField, '10000');
      await t.pump();
      await t.tap(find.widgetWithText(BullButton, 'Continue'));
      await pumpUntilFound(t, _barTitle('Review payment'));
      expect(wallet.counterStateCalls, counterChecksAtOpen);
      expect(wallet.lastPath, SpendPath.stateless);
      expect(wallet.events, ['refresh', 'prepare:stateless']);
      expect(find.text('Stateless SHRINCS'), findsOneWidget);
      expect(find.text('1,592 sats'), findsOneWidget);

      await t.tap(find.widgetWithText(BullButton, 'Send'));
      await pumpUntilFound(t, find.text('PAYMENT SENT'), settle: false);
      expect(wallet.counterStateCalls, counterChecksAtOpen);
      expect(wallet.reserveCalls, 0);
    },
  );

  testWidgets(
    'MAX clears and amount empties after Back and typing a different recipient',
    (t) async {
      await mountRouter(
        t,
        nextApoc: const ApocalypseState(applies: true, on: false, lastSeen: 0),
      );
      await enterRecipient(t, _regtestAddr);
      await t.ensureVisible(find.text('MAX'));
      await t.tap(find.text('MAX'));
      await t.pumpAndSettle();
      await t.tap(find.text('Send all'));
      await t.pumpAndSettle();
      expect(
        t.widget<BullAmountInput>(find.byType(BullAmountInput)).isMax,
        isTrue,
      );

      await t.tap(find.byTooltip('Back'));
      await t.pumpAndSettle();
      await enterRecipient(t, _regtestAddr2);

      expect(
        t.widget<BullAmountInput>(find.byType(BullAmountInput)).isMax,
        isFalse,
      );
      expect(t.widget<TextField>(amountField).controller?.text ?? '', isEmpty);
      expect(continueDisabled(t), isTrue);
    },
  );

  testWidgets(
    'MAX clears and amount empties after changing recipient via Paste or Scan',
    (t) async {
      final clipboard = ValueNotifier<String?>(null);
      addTearDown(clipboard.dispose);
      await mountRouter(
        t,
        nextApoc: const ApocalypseState(applies: true, on: false, lastSeen: 0),
        clipboard: clipboard,
      );

      await enterRecipient(t, _regtestAddr);
      await t.ensureVisible(find.text('MAX'));
      await t.tap(find.text('MAX'));
      await t.pumpAndSettle();
      await t.tap(find.text('Send all'));
      await t.pumpAndSettle();

      await t.tap(find.byTooltip('Back'));
      await t.pumpAndSettle();
      clipboard.value = _regtestAddr2;
      await t.tap(find.text('Paste'));
      await t.pumpAndSettle();
      await t.tap(find.widgetWithText(BullButton, 'Continue'));
      await t.pumpAndSettle();
      expect(
        t.widget<BullAmountInput>(find.byType(BullAmountInput)).isMax,
        isFalse,
      );
      expect(t.widget<TextField>(amountField).controller?.text ?? '', isEmpty);
      expect(continueDisabled(t), isTrue);

      await t.ensureVisible(find.text('MAX'));
      await t.tap(find.text('MAX'));
      await t.pumpAndSettle();
      await t.tap(find.text('Send all'));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Back'));
      await t.pumpAndSettle();
      await scanText(t, _bcrt1zAddr);
      await t.tap(find.widgetWithText(BullButton, 'Continue'));
      await t.pumpAndSettle();
      expect(
        t.widget<BullAmountInput>(find.byType(BullAmountInput)).isMax,
        isFalse,
      );
      expect(t.widget<TextField>(amountField).controller?.text ?? '', isEmpty);
      expect(continueDisabled(t), isTrue);
    },
  );

  testWidgets('typed amount stays when only recipient whitespace changes', (
    t,
  ) async {
    await mountRouter(
      t,
      nextApoc: const ApocalypseState(applies: true, on: false, lastSeen: 0),
      balanceSat: 50000,
    );
    await enterRecipient(t, _regtestAddr);
    await t.enterText(amountField, '12345');
    await t.pump();

    await t.tap(find.byTooltip('Back'));
    await t.pumpAndSettle();
    await enterRecipient(t, '  $_regtestAddr  ');

    expect(t.widget<TextField>(amountField).controller?.text, '12,345');
    expect(continueDisabled(t), isFalse);
  });

  testWidgets('typed amount stays when recipient changes', (t) async {
    await mountRouter(
      t,
      nextApoc: const ApocalypseState(applies: true, on: false, lastSeen: 0),
      balanceSat: 50000,
    );
    await enterRecipient(t, _regtestAddr);
    await t.enterText(amountField, '12345');
    await t.pump();

    await t.tap(find.byTooltip('Back'));
    await t.pumpAndSettle();
    await enterRecipient(t, _regtestAddr2);

    expect(t.widget<TextField>(amountField).controller?.text, '12,345');
    expect(continueDisabled(t), isFalse);
  });

  testWidgets('BIP21 request with amount after MAX applies request amount', (
    t,
  ) async {
    final clipboard = ValueNotifier<String?>(null);
    addTearDown(clipboard.dispose);
    final (_, wallet, _, _) = await mountRouter(
      t,
      nextApoc: const ApocalypseState(applies: true, on: false, lastSeen: 0),
      clipboard: clipboard,
      balanceSat: 50000,
    );
    await enterRecipient(t, _regtestAddr);
    await t.ensureVisible(find.text('MAX'));
    await t.tap(find.text('MAX'));
    await t.pumpAndSettle();
    await t.tap(find.text('Send all'));
    await t.pumpAndSettle();

    await t.tap(find.byTooltip('Back'));
    await t.pumpAndSettle();
    clipboard.value = 'bitcoin:$_bcrt1zAddr?amount=0.00025';
    await t.tap(find.text('Paste'));
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(BullButton, 'Continue'));
    await t.pumpAndSettle();

    expect(
      t.widget<BullAmountInput>(find.byType(BullAmountInput)).isMax,
      isFalse,
    );
    expect(t.widget<TextField>(amountField).controller?.text, '25,000');
    await t.tap(find.widgetWithText(BullButton, 'Continue'));
    await t.pumpAndSettle();
    expect(wallet.lastAddress, _bcrt1zAddr);
    expect(wallet.lastAmount, BigInt.from(25000));
  });

  testWidgets('typing a BIP21 URI applies address and amount on Continue', (
    t,
  ) async {
    final (_, wallet, _, _) = await mountRouter(
      t,
      nextApoc: const ApocalypseState(applies: true, on: false, lastSeen: 0),
    );
    await enterRecipient(t, 'bitcoin:$_bcrt1zAddr?amount=0.0001');

    expect(
      t
          .widget<BullPaymentDestinationInput>(
            find.byType(BullPaymentDestinationInput),
          )
          .value,
      _bcrt1zAddr,
    );
    expect(t.widget<TextField>(amountField).controller?.text, '10,000');
    await t.tap(find.widgetWithText(BullButton, 'Continue'));
    await t.pumpAndSettle();
    expect(wallet.lastAddress, _bcrt1zAddr);
    expect(wallet.lastAmount, BigInt.from(10000));
  });

  testWidgets(
    'mainnet address on test network stays on recipient step with error and never calls prepareSend',
    (t) async {
      final (_, wallet, _, _) = await mountRouter(
        t,
        environment: Environment.testnet,
        nextApoc: const ApocalypseState(applies: true, on: false, lastSeen: 0),
      );
      await enterRecipient(t, _mainnetAddr);

      expect(find.byType(BullAmountInput), findsNothing);
      expect(
        find.text("This isn't a valid address for this network."),
        findsOneWidget,
      );
      expect(wallet.events, isEmpty);

      await enterRecipient(t, _tb1zAddr);
      expect(find.byType(BullAmountInput), findsOneWidget);
      expect(
        find.text("This isn't a valid address for this network."),
        findsNothing,
      );
    },
  );

  testWidgets(
    'BIP21 request amount clears when changing to a recipient without an amount',
    (t) async {
      await mountRouter(
        t,
        nextApoc: const ApocalypseState(applies: true, on: false, lastSeen: 0),
        clipboardText: 'bitcoin:$_bcrt1zAddr?amount=0.00025',
      );
      await t.tap(find.text('Paste'));
      await t.pumpAndSettle();
      await t.tap(find.widgetWithText(BullButton, 'Continue'));
      await t.pumpAndSettle();
      expect(t.widget<TextField>(amountField).controller?.text, '25,000');

      await t.tap(find.byTooltip('Back'));
      await t.pumpAndSettle();
      await enterRecipient(t, _regtestAddr);

      expect(t.widget<TextField>(amountField).controller?.text ?? '', isEmpty);
      expect(continueDisabled(t), isTrue);
    },
  );

  testWidgets('Review then Back five times never reserves counters', (t) async {
    final wallet = await mountWithService(t, on: true);
    await enterRecipient(t, _regtestAddr);
    await t.enterText(amountField, '10000');
    await t.pump();

    for (var i = 0; i < 5; i++) {
      await t.tap(find.widgetWithText(BullButton, 'Continue'));
      await pumpUntilFound(t, _barTitle('Review payment'));
      expect(wallet.reserveCalls, 0);
      await t.tap(find.byTooltip('Back'));
      await t.pumpAndSettle();
    }
    expect(wallet.reserveCalls, 0);
    expect(wallet.counter, CounterState.next(BigInt.from(5)));
  });

  testWidgets('Send reserves once right before broadcast', (t) async {
    final wallet = await mountWithService(t, on: true);
    await fillAndReview(t);
    expect(wallet.reserveCalls, 0);

    await t.tap(find.widgetWithText(BullButton, 'Send'));
    await pumpUntilFound(t, find.text('PAYMENT SENT'), settle: false);
    expect(wallet.reserveCalls, 1);
    expect(wallet.ops, ['prepare:stateful', 'reserve', 'sign', 'broadcast']);
    expect(wallet.lastReservation, same(wallet.issuedReservation));
  });

  testWidgets(
    'reserve returning null at Send skips broadcast and re-prepares stateless with notice',
    (t) async {
      final wallet = await mountWithService(t, on: true);
      await fillAndReview(t);
      expect(find.text('313 sats'), findsOneWidget);
      expect(wallet.reserveCalls, 0);

      wallet.highestUsed = 5;
      await t.tap(find.widgetWithText(BullButton, 'Send'));
      await pumpUntilFound(
        t,
        find.text('The network fee changed. Check it and send again.'),
      );
      expect(wallet.lastPrepared, isNull);
      expect(wallet.reserveCalls, 0);
      expect(find.byType(PaymentReviewPage), findsOneWidget);
      expect(find.text('Stateless SHRINCS'), findsOneWidget);
      expect(find.text('1,592 sats'), findsOneWidget);

      await t.tap(find.widgetWithText(BullButton, 'Send'));
      await pumpUntilFound(t, find.text('PAYMENT SENT'), settle: false);
      expect(wallet.lastBroadcastPath, SpendPath.stateless);
      expect(wallet.lastReservation, isNull);
    },
  );

  testWidgets(
    'Use stateless SHRINCS switch is hidden when canSignStateful is false and shown when true',
    (t) async {
      await mountWithService(
        t,
        on: true,
        initialOn: true,
        statelessFallback: true,
      );
      await enterRecipient(t, _regtestAddr);
      await t.tap(find.textContaining('Advanced settings'));
      await t.pumpAndSettle();
      expect(find.text('Use stateless SHRINCS'), findsNothing);
      expect(find.text('Costs about 5 times more.'), findsNothing);
      await t.tap(find.byTooltip('Close'));
      await t.pumpAndSettle();

      await mountWithService(t, on: true, initialOn: true);
      await enterRecipient(t, _regtestAddr);
      await t.tap(find.textContaining('Advanced settings'));
      await t.pumpAndSettle();
      expect(find.text('Use stateless SHRINCS'), findsOneWidget);
      expect(find.text('Costs about 5 times more.'), findsOneWidget);
    },
  );

  testWidgets(
    'broadcast failure on every server keeps signed tx and Try again resends without re-signing or reserving',
    (t) async {
      final electrum = _Electrum()
        ..servers = const [
          ElectrumConnection(
            url: 'ssl://first.example:50002',
            retry: 1,
            validateDomain: true,
          ),
          ElectrumConnection(
            url: 'ssl://second.example:50002',
            retry: 1,
            validateDomain: true,
          ),
        ];
      final wallet = await mountWithService(t, on: true, electrum: electrum);
      await fillAndReview(t);

      wallet.broadcastError = const HashcoverError.electrum('down');
      await t.tap(find.widgetWithText(BullButton, 'Send'));
      await pumpUntilFound(t, find.text('Could not send. Try again.'));
      expect(wallet.signCalls, 1);
      expect(wallet.reserveCalls, 1);
      expect(wallet.broadcastCalls, 2);
      expect(wallet.broadcastRawHexes, ['deadbeef1', 'deadbeef1']);
      expect(wallet.broadcastConnections.map((c) => c.url).toList(), [
        'ssl://first.example:50002',
        'ssl://second.example:50002',
      ]);

      wallet.broadcastError = null;
      await t.tap(find.widgetWithText(BullButton, 'Send'));
      await pumpUntilFound(t, find.text('PAYMENT SENT'), settle: false);
      expect(wallet.signCalls, 1);
      expect(wallet.reserveCalls, 1);
      expect(wallet.broadcastCalls, 3);
      expect(wallet.broadcastRawHexes, ['deadbeef1', 'deadbeef1', 'deadbeef1']);
    },
  );

  testWidgets(
    'editing amount after broadcast failure drops kept tx and signs again with a new reservation',
    (t) async {
      final wallet = await mountWithService(t, on: true, balanceSat: 50000);
      await fillAndReview(t);

      wallet.broadcastError = const HashcoverError.electrum('down');
      await t.tap(find.widgetWithText(BullButton, 'Send'));
      await pumpUntilFound(t, find.text('Could not send. Try again.'));
      expect(wallet.signCalls, 1);
      expect(wallet.reserveCalls, 1);
      final firstReservation = wallet.lastReservation;
      expect(wallet.broadcastRawHexes, ['deadbeef1']);

      await t.tap(find.byTooltip('Back'));
      await t.pumpAndSettle();
      await t.enterText(amountField, '12000');
      await t.pump();
      await t.tap(find.widgetWithText(BullButton, 'Continue'));
      await pumpUntilFound(t, _barTitle('Review payment'));

      wallet.broadcastError = null;
      await t.tap(find.widgetWithText(BullButton, 'Send'));
      await pumpUntilFound(t, find.text('PAYMENT SENT'), settle: false);
      expect(wallet.signCalls, 2);
      expect(wallet.reserveCalls, 2);
      expect(wallet.lastReservation, isNot(same(firstReservation)));
      expect(wallet.broadcastRawHexes, ['deadbeef1', 'deadbeef2']);
    },
  );

  testWidgets(
    'leaving Send after broadcast failure drops kept tx and next Send signs again',
    (t) async {
      final (_, wallet, _, _) = await mountRouter(
        t,
        nextApoc: const ApocalypseState(applies: true, on: true, lastSeen: 1),
      );
      await fillAndReview(t);

      wallet.broadcastError = const HashcoverError.electrum('down');
      await t.tap(find.widgetWithText(BullButton, 'Send'));
      await pumpUntilFound(t, find.text('Could not send. Try again.'));
      expect(wallet.signCalls, 1);
      expect(wallet.broadcastRawHexes, ['deadbeef1']);

      await t.tap(find.byTooltip('Back'));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Back'));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Back'));
      await t.pumpAndSettle();
      expect(find.text('Wallet Home'), findsOneWidget);

      await t.tap(find.text('Wallet Home'));
      await t.pumpAndSettle();
      await fillAndReview(t);
      wallet.broadcastError = null;
      await t.tap(find.widgetWithText(BullButton, 'Send'));
      await pumpUntilFound(t, find.text('PAYMENT SENT'), settle: false);
      expect(wallet.signCalls, 2);
      expect(wallet.broadcastRawHexes, ['deadbeef1', 'deadbeef2']);
    },
  );

  Future<void> expectKeptTxModeFlip(
    WidgetTester t, {
    required bool initialOn,
    required SpendPath initialPath,
    required String initialFeeText,
    required int initialReserveCalls,
    required SpendPath nextPath,
    required String nextFeeText,
    required String nextTotalText,
  }) async {
    late _Apoc apoc;
    final electrum = _Electrum()
      ..servers = const [
        ElectrumConnection(
          url: 'ssl://first.example:50002',
          retry: 1,
          validateDomain: true,
        ),
        ElectrumConnection(
          url: 'ssl://second.example:50002',
          retry: 1,
          validateDomain: true,
        ),
      ];
    final wallet = await mountWithService(
      t,
      on: initialOn,
      electrum: electrum,
      onMount: (a) => apoc = a,
    );
    await fillAndReview(t);
    expect(find.text(initialFeeText), findsOneWidget);
    expect(find.text('Signature'), initialOn ? findsOneWidget : findsNothing);
    if (initialOn) expect(find.text('Stateful SHRINCS'), findsOneWidget);

    wallet.broadcastError = const HashcoverError.electrum('down');
    await t.tap(find.widgetWithText(BullButton, 'Send'));
    await pumpUntilFound(t, find.text('Could not send. Try again.'));
    expect(wallet.signCalls, 1);
    expect(wallet.reserveCalls, initialReserveCalls);
    expect(wallet.broadcastCalls, 2);
    expect(wallet.broadcastRawHexes, ['deadbeef1', 'deadbeef1']);
    expect(wallet.lastBroadcastPath, initialPath);

    final nextOn = !initialOn;
    wallet.broadcastError = null;
    apoc.nextState = ApocalypseState(
      applies: true,
      on: nextOn,
      lastSeen: nextOn ? 1 : 0,
    );
    await t.tap(find.widgetWithText(BullButton, 'Send'));
    await pumpUntilFound(
      t,
      find.text('The network fee changed. Check it and send again.'),
    );
    expect(wallet.broadcastCalls, 2);
    expect(wallet.broadcastRawHexes, ['deadbeef1', 'deadbeef1']);
    expect(find.byType(PaymentReviewPage), findsOneWidget);
    expect(find.text('Signature'), nextOn ? findsOneWidget : findsNothing);
    if (nextOn) expect(find.text('Stateful SHRINCS'), findsOneWidget);
    expect(find.text(nextFeeText), findsOneWidget);
    expect(find.text(nextTotalText), findsOneWidget);

    await t.tap(find.widgetWithText(BullButton, 'Send'));
    await pumpUntilFound(t, find.text('PAYMENT SENT'), settle: false);
    expect(wallet.signCalls, 2);
    expect(wallet.reserveCalls, 1);
    expect(wallet.lastBroadcastPath, nextPath);
    expect(
      wallet.lastReservation,
      nextPath == SpendPath.stateful ? same(wallet.issuedReservation) : isNull,
    );
    expect(wallet.broadcastRawHexes, ['deadbeef1', 'deadbeef1', 'deadbeef2']);
  }

  testWidgets(
    'ECC kept tx when apocalypse turns on drops kept tx and re-prepares post-quantum with notice',
    (t) => expectKeptTxModeFlip(
      t,
      initialOn: false,
      initialPath: SpendPath.ecc,
      initialFeeText: '200 sats',
      initialReserveCalls: 0,
      nextPath: SpendPath.stateful,
      nextFeeText: '313 sats',
      nextTotalText: '10,313 sats',
    ),
  );

  testWidgets(
    'post-quantum kept tx when apocalypse turns off drops kept tx and re-prepares ECC with notice',
    (t) => expectKeptTxModeFlip(
      t,
      initialOn: true,
      initialPath: SpendPath.stateful,
      initialFeeText: '313 sats',
      initialReserveCalls: 1,
      nextPath: SpendPath.ecc,
      nextFeeText: '200 sats',
      nextTotalText: '10,200 sats',
    ),
  );

  testWidgets(
    'typing past the supply cap leaves the Send amount at its previous value',
    (t) async {
      final (_, wallet, _, _) = await mountRouter(
        t,
        nextApoc: const ApocalypseState(applies: true, on: false, lastSeen: 0),
        balanceSat: 2100000000000000,
      );
      await enterRecipient(t, _regtestAddr);

      await t.enterText(amountField, '2100000000000000');
      await t.pump();
      expect(
        t.widget<TextField>(amountField).controller?.text,
        '2100000000000000',
      );
      expect(continueDisabled(t), isFalse);

      await t.enterText(amountField, '2100000000000001');
      await t.pump();
      expect(
        t.widget<TextField>(amountField).controller?.text,
        '2100000000000000',
      );
      expect(continueDisabled(t), isFalse);

      await t.tap(find.widgetWithText(BullButton, 'Continue'));
      await t.pumpAndSettle();
      expect(wallet.lastAmount, Sats.maxBitcoinSupply);
    },
  );

  testWidgets(
    'BIP21 URI over the supply cap stays on Recipient and never calls prepareSend',
    (t) async {
      final (_, wallet, _, _) = await mountRouter(
        t,
        nextApoc: const ApocalypseState(applies: true, on: false, lastSeen: 0),
      );
      await enterRecipient(t, 'bitcoin:$_regtestAddr?amount=21000001');

      expect(find.byType(BullAmountInput), findsNothing);
      expect(
        find.text("This isn't a valid address for this network."),
        findsOneWidget,
      );
      expect(wallet.events, isEmpty);
    },
  );

  testWidgets(
    'custom fee rate rejects values above 1,000,000 sat/vB and submits 1,000,000 sat/vB',
    (t) async {
      final (_, wallet, _, _) = await mountRouter(
        t,
        nextApoc: const ApocalypseState(applies: true, on: false, lastSeen: 0),
      );
      await enterRecipient(t, _regtestAddr);

      await t.tap(find.textContaining('Advanced settings'));
      await t.pumpAndSettle();
      await t.tap(find.text('Custom'));
      await t.pumpAndSettle();
      expect(find.byType(SendCustomFeeEditor), findsOneWidget);

      final feeField = find.descendant(
        of: find.byType(SendCustomFeeEditor),
        matching: find.byType(TextField),
      );

      await t.enterText(feeField, '1.5');
      await t.pump();
      expect(find.text('Enter a whole number of sat/vB.'), findsOneWidget);
      expect(
        t
            .widget<SendCustomFeeEditor>(find.byType(SendCustomFeeEditor))
            .onSubmit,
        isNull,
      );

      await t.enterText(feeField, '1000001');
      await t.pump();
      expect(find.text('Enter at most 1,000,000 sat/vB.'), findsOneWidget);
      expect(
        t
            .widget<SendCustomFeeEditor>(find.byType(SendCustomFeeEditor))
            .onSubmit,
        isNull,
      );
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pumpAndSettle();
      expect(find.byType(SendCustomFeeEditor), findsOneWidget);

      await t.enterText(feeField, '1000000');
      await t.pump();
      expect(find.text('Enter at most 1,000,000 sat/vB.'), findsNothing);
      expect(
        t
            .widget<SendCustomFeeEditor>(find.byType(SendCustomFeeEditor))
            .onSubmit,
        isNotNull,
      );
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pumpAndSettle();
      expect(find.byType(SendCustomFeeEditor), findsNothing);
      expect(find.byType(SendPaymentSettings), findsOneWidget);

      await t.tap(find.byTooltip('Close'));
      await t.pumpAndSettle();
      expect(
        find.textContaining('Advanced settings · Custom · 1000000 sat/vB'),
        findsOneWidget,
      );

      await t.enterText(amountField, '10000');
      await t.pump();
      await t.tap(find.widgetWithText(BullButton, 'Continue'));
      await t.pumpAndSettle();
      expect(wallet.lastFeeRate, BigInt.from(1000000));
    },
  );

  testWidgets(
    'editing recipient text on the Amount step returns to Recipient step and checks Continue again',
    (t) async {
      final (_, wallet, _, _) = await mountRouter(
        t,
        nextApoc: const ApocalypseState(applies: true, on: false, lastSeen: 0),
      );
      await enterRecipient(t, _regtestAddr);
      expect(t.widget<BullStepBar>(find.byType(BullStepBar)).currentStep, 1);
      expect(find.byType(BullAmountInput), findsOneWidget);

      await t.enterText(addressField, _mainnetAddr);
      await t.pump();

      expect(t.widget<BullStepBar>(find.byType(BullStepBar)).currentStep, 0);
      expect(find.byType(BullAmountInput), findsNothing);
      expect(continueDisabled(t), isFalse);

      await t.tap(find.widgetWithText(BullButton, 'Continue'));
      await t.pumpAndSettle();

      expect(t.widget<BullStepBar>(find.byType(BullStepBar)).currentStep, 0);
      expect(find.byType(BullAmountInput), findsNothing);
      expect(
        find.text("This isn't a valid address for this network."),
        findsOneWidget,
      );
      expect(wallet.events, isEmpty);
    },
  );

  testWidgets(
    'scanning a different valid address on the Amount step returns to Recipient step before Continue',
    (t) async {
      await mountRouter(
        t,
        nextApoc: const ApocalypseState(applies: true, on: false, lastSeen: 0),
      );
      await enterRecipient(t, _regtestAddr);
      expect(t.widget<BullStepBar>(find.byType(BullStepBar)).currentStep, 1);
      expect(find.byType(BullAmountInput), findsOneWidget);

      await scanText(t, _regtestAddr2);

      expect(t.widget<BullStepBar>(find.byType(BullStepBar)).currentStep, 0);
      expect(find.byType(BullAmountInput), findsNothing);
      expect(
        t
            .widget<BullPaymentDestinationInput>(
              find.byType(BullPaymentDestinationInput),
            )
            .value,
        _regtestAddr2,
      );
      expect(t.widget<TextField>(addressField).controller?.text, _regtestAddr2);
      expect(continueDisabled(t), isFalse);

      await t.tap(find.widgetWithText(BullButton, 'Continue'));
      await t.pumpAndSettle();

      expect(t.widget<BullStepBar>(find.byType(BullStepBar)).currentStep, 1);
      expect(find.byType(BullAmountInput), findsOneWidget);
    },
  );

  testWidgets(
    'pasting a different BIP21 request or tapping Clear on the Amount step returns to Recipient step',
    (t) async {
      final clipboard = ValueNotifier<String?>(null);
      addTearDown(clipboard.dispose);
      await mountRouter(
        t,
        nextApoc: const ApocalypseState(applies: true, on: false, lastSeen: 0),
        clipboard: clipboard,
      );
      await enterRecipient(t, _regtestAddr);
      expect(t.widget<BullStepBar>(find.byType(BullStepBar)).currentStep, 1);
      expect(find.byType(BullAmountInput), findsOneWidget);

      clipboard.value = 'bitcoin:$_bcrt1zAddr?amount=0.00025';
      await t.tap(find.text('Paste'));
      await t.pumpAndSettle();

      expect(t.widget<BullStepBar>(find.byType(BullStepBar)).currentStep, 0);
      expect(find.byType(BullAmountInput), findsNothing);
      expect(t.widget<TextField>(addressField).controller?.text, _bcrt1zAddr);

      await t.tap(find.widgetWithText(BullButton, 'Continue'));
      await t.pumpAndSettle();

      expect(t.widget<BullStepBar>(find.byType(BullStepBar)).currentStep, 1);
      expect(find.byType(BullAmountInput), findsOneWidget);
      expect(t.widget<TextField>(amountField).controller?.text, '25,000');

      await t.tap(find.byTooltip('Clear'));
      await t.pumpAndSettle();

      expect(t.widget<BullStepBar>(find.byType(BullStepBar)).currentStep, 0);
      expect(find.byType(BullAmountInput), findsNothing);
      expect(t.widget<TextField>(addressField).controller?.text ?? '', isEmpty);
      expect(continueDisabled(t), isTrue);
    },
  );

  testWidgets(
    'whitespace-only recipient edit on the Amount step keeps the Amount step and typed amount',
    (t) async {
      final (_, wallet, _, _) = await mountRouter(
        t,
        nextApoc: const ApocalypseState(applies: true, on: false, lastSeen: 0),
        balanceSat: 50000,
      );
      await enterRecipient(t, _regtestAddr);
      await t.enterText(amountField, '12345');
      await t.pump();

      await t.tap(find.byTooltip('Back'));
      await t.pumpAndSettle();
      await enterRecipient(t, _regtestAddr);
      expect(t.widget<BullStepBar>(find.byType(BullStepBar)).currentStep, 1);
      expect(t.widget<TextField>(amountField).controller?.text, '12,345');

      await t.enterText(addressField, '  $_regtestAddr  ');
      await t.pump();

      expect(t.widget<BullStepBar>(find.byType(BullStepBar)).currentStep, 1);
      expect(find.byType(BullAmountInput), findsOneWidget);
      expect(t.widget<TextField>(amountField).controller?.text, '12,345');
      expect(continueDisabled(t), isFalse);

      await t.tap(find.widgetWithText(BullButton, 'Continue'));
      await t.pumpAndSettle();
      expect(find.byType(PaymentReviewPage), findsOneWidget);
      expect(wallet.lastAddress, _regtestAddr);
      expect(wallet.lastAmount, BigInt.from(12345));
    },
  );

  testWidgets(
    'pending sent screen step rail shows Step 2 of 3 Broadcasted and 1 step left',
    (t) async {
      final semantics = t.ensureSemantics();
      try {
        await mountRouter(
          t,
          nextApoc: const ApocalypseState(
            applies: true,
            on: false,
            lastSeen: 0,
          ),
        );
        await enterRecipient(t, _regtestAddr);
        await t.enterText(amountField, '5000');
        await t.pump();
        await t.tap(find.widgetWithText(BullButton, 'Continue'));
        await t.pumpAndSettle();
        await t.tap(find.widgetWithText(BullButton, 'Send'));
        await pumpUntilFound(t, find.text('PAYMENT SENT'), settle: false);

        final railLabel = t
            .getSemantics(find.byType(BullPaymentStepRail))
            .label;
        expect(railLabel, contains('Step 2 of 3 · Broadcasted'));
        expect(railLabel, contains('1 step left'));
        expect(railLabel, isNot(contains('Step 2 of 2')));
        expect(railLabel, isNot(contains('Confirmed')));
      } finally {
        semantics.dispose();
      }
    },
  );

  testWidgets(
    'typing an amount over the known balance shows Not enough funds and disables Continue without preparing',
    (t) async {
      final (_, wallet, _, _) = await mountRouter(
        t,
        nextApoc: const ApocalypseState(applies: true, on: false, lastSeen: 0),
        balanceSat: 260426,
      );
      await enterRecipient(t, _regtestAddr);
      await t.enterText(amountField, '300000');
      await t.pump();

      expect(
        find.descendant(
          of: find.byType(BullAmountInput),
          matching: find.text('Not enough funds.'),
        ),
        findsOneWidget,
      );
      expect(continueDisabled(t), isTrue);

      await t.tap(find.widgetWithText(BullButton, 'Continue'));
      await t.pumpAndSettle();
      expect(wallet.events.where((e) => e.startsWith('prepare:')), isEmpty);
      expect(find.byType(PaymentReviewPage), findsNothing);
    },
  );

  testWidgets('typing the exact balance leaves Continue enabled', (t) async {
    final (_, wallet, _, _) = await mountRouter(
      t,
      nextApoc: const ApocalypseState(applies: true, on: false, lastSeen: 0),
      balanceSat: 260426,
    );
    await enterRecipient(t, _regtestAddr);
    await t.enterText(amountField, '260426');
    await t.pump();

    expect(find.text('Not enough funds.'), findsNothing);
    expect(continueDisabled(t), isFalse);

    await t.tap(find.widgetWithText(BullButton, 'Continue'));
    await t.pumpAndSettle();
    expect(find.byType(PaymentReviewPage), findsOneWidget);
    expect(wallet.lastAmount, BigInt.from(260426));
  });

  testWidgets(
    'with the balance not yet loaded, a large amount leaves Continue enabled',
    (t) async {
      final gate = Completer<HashcoverBalance>();
      addTearDown(() {
        if (!gate.isCompleted) {
          gate.complete(
            HashcoverBalance(
              confirmedSat: BigInt.from(10000),
              pendingSat: BigInt.zero,
            ),
          );
        }
      });
      final (_, wallet, _, _) = await mountRouter(
        t,
        nextApoc: const ApocalypseState(applies: true, on: false, lastSeen: 0),
        balanceGate: gate,
      );
      await enterRecipient(t, _regtestAddr);
      expect(find.text('—'), findsOneWidget);

      await t.enterText(amountField, '300000');
      await t.pump();

      expect(find.text('Not enough funds.'), findsNothing);
      expect(continueDisabled(t), isFalse);

      await t.tap(find.widgetWithText(BullButton, 'Continue'));
      await t.pumpAndSettle();
      expect(find.byType(PaymentReviewPage), findsOneWidget);
      expect(wallet.lastAmount, BigInt.from(300000));
    },
  );

  testWidgets('Send all stays enabled and unaffected by balance check', (
    t,
  ) async {
    final (_, wallet, _, _) = await mountRouter(
      t,
      nextApoc: const ApocalypseState(applies: true, on: false, lastSeen: 0),
      balanceSat: 10000,
    );
    await enterRecipient(t, _regtestAddr);
    await t.enterText(amountField, '300000');
    await t.pump();

    await t.ensureVisible(find.text('MAX'));
    await t.tap(find.text('MAX'));
    await t.pumpAndSettle();
    await t.tap(find.text('Send all'));
    await t.pumpAndSettle();

    expect(find.text('Not enough funds.'), findsNothing);
    expect(continueDisabled(t), isFalse);

    await t.tap(find.widgetWithText(BullButton, 'Continue'));
    await t.pumpAndSettle();
    expect(find.byType(PaymentReviewPage), findsOneWidget);
    expect(wallet.lastAmount, isNull);
  });

  testWidgets('preparation (preparing true, on false) still offers ECC', (
    t,
  ) async {
    final (_, wallet, _, _) = await mountRouter(
      t,
      initialApoc: const ApocalypseState(
        applies: true,
        on: false,
        preparing: true,
        lastSeen: 0,
      ),
      nextApoc: const ApocalypseState(
        applies: true,
        on: false,
        preparing: true,
        lastSeen: 0,
      ),
    );
    expect(find.byType(EccSpendsDisabledNote), findsNothing);

    await enterRecipient(t, _regtestAddr);
    await t.tap(find.textContaining('Advanced settings'));
    await t.pumpAndSettle();
    expect(find.text('Use stateless SHRINCS'), findsNothing);
    await t.tap(find.byTooltip('Close'));
    await t.pumpAndSettle();

    await t.enterText(amountField, '10000');
    await t.pump();
    await t.tap(find.widgetWithText(BullButton, 'Continue'));
    await pumpUntilFound(t, _barTitle('Review payment'));

    expect(wallet.events, ['refresh', 'prepare:ecc']);
    expect(wallet.lastPath, SpendPath.ecc);
    expect(find.text('Signature'), findsNothing);

    await t.tap(find.widgetWithText(BullButton, 'Send'));
    await pumpUntilFound(t, find.text('PAYMENT SENT'), settle: false);
    expect(wallet.lastBroadcastPath, SpendPath.ecc);
  });

  group('PostApocalypseNavigation.pay locked review mode', () {
    testWidgets(
      'opens directly at Review with fixed recipient and amount, no Edit or Send all, and Back returns null',
      (t) async {
        final (_, wallet, _, _) = await mountRouter(
          t,
          nextApoc: const ApocalypseState(
            applies: true,
            on: false,
            lastSeen: 0,
          ),
          balanceSat: 100000,
          openSend: false,
        );
        final ctx = t.element(find.text('Wallet Home'));
        String? outcome = 'unset';
        unawaited(
          PostApocalypseNavigation.pay(
            ctx,
            address: _regtestAddr,
            amountSat: BigInt.from(40000),
          ).then((value) => outcome = value),
        );
        await pumpUntilFound(t, find.byType(PaymentReviewPage));

        expect(_barTitle('Review payment'), findsOneWidget);
        expect(find.text(_regtestAddr), findsOneWidget);
        expect(find.textContaining('40,000'), findsOneWidget);
        expect(find.text('Edit'), findsNothing);
        expect(find.text('Send all'), findsNothing);
        expect(find.text('Who are you paying?'), findsNothing);
        expect(wallet.lastAddress, _regtestAddr);
        expect(wallet.lastAmount, BigInt.from(40000));
        expect(wallet.events, ['refresh', 'prepare:ecc']);

        await t.tap(find.byTooltip('Back'));
        await pumpUntilFound(t, find.text('Wallet Home'));
        expect(outcome, isNull);
        expect(wallet.broadcastRawHexes, isEmpty);
      },
    );

    testWidgets(
      'fee/advanced settings in extra re-prepares, uses SHRINCS when canary is on, and pops with txid without sent screen',
      (t) async {
        final (_, wallet, _, _) = await mountRouter(
          t,
          nextApoc: const ApocalypseState(applies: true, on: true, lastSeen: 1),
          fees: _Fees(
            Ok(
              FeeOptions(
                fastest: const RelativeFee(10 * 250),
                economic: const RelativeFee(4 * 250),
                slow: const RelativeFee(2 * 250),
                minRelay: const RelativeFee(1 * 250),
              ),
            ),
          ),
          balanceSat: 100000,
          openSend: false,
        );
        final ctx = t.element(find.text('Wallet Home'));
        String? outcome;
        unawaited(
          PostApocalypseNavigation.pay(
            ctx,
            address: _regtestAddr,
            amountSat: BigInt.from(50000),
          ).then((value) => outcome = value),
        );
        await pumpUntilFound(t, find.byType(PaymentReviewPage));

        expect(wallet.events, ['refresh', 'prepare:stateless']);
        expect(find.textContaining('Advanced settings'), findsOneWidget);

        await t.tap(find.textContaining('Advanced settings'));
        await t.pumpAndSettle();
        await t.tap(find.text('Economy'));
        await t.tap(find.byTooltip('Close'));
        await t.pumpAndSettle();

        expect(wallet.events, [
          'refresh',
          'prepare:stateless',
          'refresh',
          'prepare:stateless',
        ]);
        expect(wallet.lastFeeRate, BigInt.from(4));

        await t.tap(find.widgetWithText(BullButton, 'Send'));
        await pumpUntilFound(t, find.text('Wallet Home'), settle: false);
        expect(outcome, wallet.txid);
        expect(wallet.lastBroadcastPath, SpendPath.stateless);
        expect(find.text('PAYMENT SENT'), findsNothing);
      },
    );
  });
}
