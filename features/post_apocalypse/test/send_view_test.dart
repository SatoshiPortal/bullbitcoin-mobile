import 'dart:io';

import 'package:apocalypse/apocalypse.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:fees/fees.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hashcover/hashcover.dart';
import 'package:material_ui/material_ui.dart';
import 'package:post_apocalypse/post_apocalypse.dart';
import 'package:post_apocalypse/src/post_apocalypse_feature.dart';
import 'package:post_apocalypse/src/post_apocalypse_l10n.dart';
import 'package:preferences/preferences.dart' hide Language;
import 'package:primitives/primitives.dart';
import 'package:secrets/secrets.dart';
import 'package:secrets/testing.dart';

class _Prepared extends Fake implements PreparedSend {
  @override
  BigInt amountSat;
  @override
  BigInt feeSat;
  @override
  SpendPath path;
  @override
  int shrincsInputs = 0;

  _Prepared({
    required this.amountSat,
    required this.feeSat,
    required this.path,
  });
}

class _Wallet extends Fake implements HashcoverWallet {
  final List<String> events = [];
  BigInt? lastAmount;
  BigInt? lastFeeRate;
  SpendPath? lastPath;
  String? lastAddress;
  String? lastBroadcastUrl;
  Object? prepareError;
  Object? broadcastError;
  String txid = 'abc123def456';
  BigInt feeSat = BigInt.from(282);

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
      feeSat: feeSat,
      path: path,
    );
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
    lastBroadcastUrl = electrumUrl;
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

  _Apoc(this.events, this.nextState)
    : state = ValueNotifier<ApocalypseState>(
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

  Finder bullInput(String label) => find.byWidgetPredicate(
    (w) => w is BullInputText && w.semanticLabel == label,
  );
  Finder inputByLabel(String label) =>
      find.descendant(of: bullInput(label), matching: find.byType(TextField));
  String fieldValue(WidgetTester t, String label) =>
      t.widget<BullInputText>(bullInput(label)).value;
  bool reviewDisabled(WidgetTester t) =>
      t.widget<BullButton>(find.widgetWithText(BullButton, 'Review')).disabled;

  Future<void> pumpUntilFound(WidgetTester t, Finder finder) async {
    final clock = Stopwatch()..start();
    while (t.widgetList(finder).isEmpty &&
        clock.elapsed < const Duration(seconds: 20)) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await t.pump();
    }
    expect(finder, findsOneWidget);
    await t.pumpAndSettle();
  }

  Future<(GoRouter, _Wallet, _Facade, _Apoc)> mountRouter(
    WidgetTester t, {
    required ApocalypseState nextApoc,
    Fees? fees,
    String? clipboardText,
    bool failSync = false,
    String initialLocation = '/wallet',
  }) async {
    final wallet = _Wallet();
    final facade = _Facade(
      failSync ? const Err(PostApocalypseSyncFailure()) : Ok(wallet),
      importedSecret.id,
    );
    final apoc = _Apoc(wallet.events, nextApoc);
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
    expect(find.text('Send'), findsOneWidget);
    expect(fieldValue(t, 'Fee rate (sat/vB)'), '7');
    expect(reviewDisabled(t), isTrue);

    await t.tap(find.byTooltip('Paste'));
    await t.pumpAndSettle();
    await t.enterText(inputByLabel('Amount (sats)'), '10000');
    await t.pump();
    expect(reviewDisabled(t), isFalse);

    wallet.feeSat = BigInt.from(700);
    await t.tap(find.text('Review'));
    await t.pumpAndSettle();

    expect(wallet.events, ['refresh', 'prepare:ecc']);
    expect(wallet.lastPath, SpendPath.ecc);
    expect(wallet.lastAddress, 'bcrt1qtestaddr');
    expect(wallet.lastAmount, BigInt.from(10000));
    expect(wallet.lastFeeRate, BigInt.from(7));

    for (final s in [
      'Review payment',
      'To',
      'bcrt1qtestaddr',
      'Amount',
      '10,000 sats',
      'Network fee',
      '700 sats',
      '100 vB',
      'Total',
      '10,700 sats',
    ]) {
      expect(find.text(s), findsOneWidget);
    }
    for (final forbidden in ['ECC', 'SHRINCS', 'stateless', 'stateful']) {
      expect(find.textContaining(forbidden), findsNothing);
    }

    await t.tap(find.widgetWithText(BullButton, 'Send'));
    await pumpUntilFound(t, find.text('Payment sent'));
    expect(find.text('abc123def456'), findsOneWidget);
    expect(wallet.lastBroadcastUrl, 'tcp://127.0.0.1:50001');

    await t.tap(find.byTooltip('Copy'));
    await t.pump();
    expect(
      (await Clipboard.getData(Clipboard.kTextPlain))?.text,
      'abc123def456',
    );
    await t.pump(const Duration(seconds: 4));

    await t.tap(find.text('Done'));
    await t.pumpAndSettle();
    expect(find.text('Wallet Home'), findsOneWidget);
  });

  testWidgets(
    'canary 1 uses stateless and Send all empties amount and sends null',
    (t) async {
      final (_, wallet, _, _) = await mountRouter(
        t,
        nextApoc: const ApocalypseState(applies: true, on: true, lastSeen: 1),
      );
      expect(fieldValue(t, 'Fee rate (sat/vB)'), '2');
      await t.enterText(inputByLabel('Address'), 'bcrt1qall');
      await t.enterText(inputByLabel('Amount (sats)'), '5000');
      await t.pump();

      await t.tap(find.byType(Switch));
      await t.pump();
      expect(fieldValue(t, 'Amount (sats)'), '');

      await t.tap(find.text('Review'));
      await t.pumpAndSettle();
      expect(wallet.events, ['refresh', 'prepare:stateless']);
      expect(wallet.lastPath, SpendPath.stateless);
      expect(wallet.lastAmount, isNull);
    },
  );

  testWidgets('shows insufficient funds or generic error on failure', (
    t,
  ) async {
    final (_, wallet, _, _) = await mountRouter(
      t,
      nextApoc: const ApocalypseState(applies: true, on: false, lastSeen: 0),
    );
    await t.enterText(inputByLabel('Address'), 'bcrt1qfail');
    await t.enterText(inputByLabel('Amount (sats)'), '5000');
    await t.pump();

    wallet.prepareError = const HashcoverError.insufficientFunds('no funds');
    await t.tap(find.text('Review'));
    await t.pumpAndSettle();
    expect(find.text('Not enough funds.'), findsOneWidget);

    wallet.prepareError = null;
    wallet.broadcastError = const HashcoverError.insufficientFunds('no funds');
    await t.tap(find.text('Review'));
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
    expect(fieldValue(t, 'Fee rate (sat/vB)'), '2');
    await t.enterText(inputByLabel('Address'), 'bcrt1qhome');
    await t.enterText(inputByLabel('Amount (sats)'), '5000');
    await t.pump();
    await t.tap(find.text('Review'));
    await t.pumpAndSettle();
    expect(find.text('Could not send. Try again.'), findsOneWidget);

    final wallet = _Wallet();
    facade.syncResult = Ok(wallet);
    await t.tap(find.text('Review'));
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(BullButton, 'Send'));
    await pumpUntilFound(t, find.text('Payment sent'));
    await t.tap(find.text('Done'));
    await t.pumpAndSettle();
    expect(find.text('Wallet Home'), findsOneWidget);
  });
}
