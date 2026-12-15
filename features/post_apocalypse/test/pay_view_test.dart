import 'dart:async';
import 'dart:io';

import 'package:apocalypse/apocalypse.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/pages.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hashcover/hashcover.dart';
import 'package:material_ui/material_ui.dart';
import 'package:post_apocalypse/post_apocalypse.dart';
import 'package:post_apocalypse/src/post_apocalypse_feature.dart';
import 'package:preferences/preferences.dart' hide Language;
import 'package:primitives/primitives.dart';
import 'package:secrets/secrets.dart';
import 'package:secrets/testing.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

const _addr = 'bcrt1qxy2kgdygjrsqtzq2n0yrf2493p83kkfjhx0wlh';
const _keyHex =
    '0123456789abcdef0123456789abcdef0123456789abcdef'
    '0123456789abcdef0123456789abcdef0123456789abcdef';
const _words =
    'abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about';

class _Env extends Fake implements ActiveEnvironmentReader {
  @override
  Future<Result<Environment, PreferencesFailure>>
  readActiveEnvironment() async => const Ok(Environment.regtest);
}

class _Electrum implements PostApocalypseElectrum {
  @override
  Future<Result<T, PostApocalypseFailure>> run<T>({
    required BitcoinNetwork network,
    required Future<T> Function(ElectrumConnection connection) operation,
  }) async {
    try {
      return Ok(
        await operation(
          const ElectrumConnection(
            url: 'ssl://electrum.example:50002',
            retry: 1,
            validateDomain: true,
          ),
        ),
      );
    } on HashcoverError {
      return const Err(PostApocalypseSyncFailure());
    }
  }
}

class _Prep extends Fake implements PreparedSend {
  @override
  final SpendPath path;
  @override
  BigInt amountSat;
  @override
  final BigInt feeSat;
  @override
  final int shrincsInputs = 1;

  _Prep(this.path, this.amountSat, {int feeSat = 500})
    : feeSat = BigInt.from(feeSat);
}

class _Res extends Fake implements CounterReservation {
  final int _first;
  _Res(this._first);
  @override
  Future<BigInt> first() async => BigInt.from(_first);
  @override
  Future<BigInt> nextAfter() async => BigInt.from(_first + 1);
}

class _Wallet extends Fake implements HashcoverWallet {
  CounterState state = CounterState.next(BigInt.from(2));
  int signCalls = 0;
  int broadcastCalls = 0;
  bool failNextBroadcast = false;
  final List<SpendPath> preparedPaths = [];
  String broadcastTxid = 'stateful-locked-txid';

  @override
  Future<String> shrincsPublicKeyHex() async => _keyHex;
  @override
  Future<BigInt> statefulCapacity() async => BigInt.from(256);
  @override
  Future<CounterState> counterState() async => state;
  @override
  Future<BigInt?> highestUsedCounter() async => null;
  @override
  Future<HashcoverBalance> balance() async => HashcoverBalance(
    confirmedSat: BigInt.from(150000),
    pendingSat: BigInt.zero,
  );
  @override
  Future<List<HashcoverTx>> transactions() async => const [];
  @override
  Future<void> sync_({required ElectrumConnection connection}) async {}
  @override
  Future<String> nextAddress() async => _addr;

  @override
  Future<PreparedSend> prepareSend({
    required String address,
    BigInt? amountSat,
    required BigInt feeRateSatPerVb,
    required SpendPath path,
  }) async {
    preparedPaths.add(path);
    return _Prep(path, amountSat ?? BigInt.from(40000));
  }

  @override
  Future<CounterReservation> reserveCounters({
    required PreparedSend prepared,
  }) async {
    final cur = switch (state) {
      CounterState_Next(:final field0) => field0.toInt(),
      _ => 0,
    };
    state = CounterState.next(BigInt.from(cur + prepared.shrincsInputs));
    return _Res(cur);
  }

  @override
  Future<SignedTransaction> sign({
    required PreparedSend prepared,
    CounterReservation? reservation,
    required String mnemonic,
    String? passphrase,
  }) async {
    signCalls++;
    return SignedTransaction(
      rawTxHex: 'raw_${prepared.path.name}_$signCalls',
      txid: broadcastTxid,
    );
  }

  @override
  Future<String> broadcast({
    required String rawTxHex,
    required ElectrumConnection connection,
  }) async {
    broadcastCalls++;
    if (failNextBroadcast) {
      failNextBroadcast = false;
      throw const HashcoverError.electrum('transient');
    }
    return broadcastTxid;
  }

  @override
  void dispose() {}
}

class _Facade extends Fake implements PostApocalypse {
  final _Wallet w;
  final Fingerprint fp;
  _Facade(this.w, this.fp);
  @override
  final ValueNotifier<bool> activated = ValueNotifier(true);
  @override
  final ValueNotifier<int?> balanceSat = ValueNotifier(150000);
  @override
  void rememberBalance(int? value) => balanceSat.value = value;
  @override
  Future<Result<HashcoverWallet, PostApocalypseFailure>> wallet() async =>
      Ok(w);
  @override
  Future<Result<HashcoverWallet, PostApocalypseFailure>> syncedWallet() async =>
      Ok(w);
  @override
  Future<Fingerprint?> activatedFingerprint() async => fp;
  @override
  Future<bool> anotherPhoneSigned() async => false;
  void dispose() {
    activated.dispose();
    balanceSat.dispose();
  }
}

class _Apoc extends Fake implements Apocalypse {
  @override
  final ValueNotifier<ApocalypseState> state = ValueNotifier(
    const ApocalypseState(applies: true, on: true, lastSeen: 1),
  );
  @override
  final ValueNotifier<bool> sendingOff = ValueNotifier(true);
  @override
  Future<ApocalypseState> refresh() async => state.value;
  void dispose() {
    state.dispose();
    sendingOff.dispose();
  }
}

void main() {
  late Directory scratch;
  late Secrets secrets;
  late Secret importedSecret;

  setUpAll(() async {
    scratch = Directory.systemTemp.createTempSync('pa_pay_test_');
    FakeSecureStoragePlatform().install();
    secrets = Secrets(
      authority: unlockedSessionAuthority(),
      scratchDirectory: () async => scratch.path,
    );
    importedSecret = (await secrets.import(
      words: _words.split(' '),
      language: Language.english,
    ) as Ok<Secret, SecretFailure>).value;
  });

  tearDownAll(() {
    if (scratch.existsSync()) scratch.deleteSync(recursive: true);
  });

  setUp(() {
    final prev = SharedPreferencesAsyncPlatform.instance;
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    addTearDown(() => SharedPreferencesAsyncPlatform.instance = prev);
  });

  Future<void> pumpUntil(WidgetTester t, bool Function() done) async {
    final clock = Stopwatch()..start();
    while (!done() && clock.elapsed < const Duration(seconds: 20)) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await t.pump();
    }
    await t.pumpAndSettle();
  }

  testWidgets(
    'locked review supports stateful SHRINCS, keeps signed tx on broadcast failure, and pops with txid on resend',
    (t) async {
      final wallet = _Wallet()..failNextBroadcast = true;
      final facade = _Facade(wallet, importedSecret.id);
      final apoc = _Apoc();
      final stateful = PostApocalypseStatefulSigning();
      final router = GoRouter(
        initialLocation: '/home',
        routes: [
          GoRoute(
            path: '/home',
            builder: (_, _) => const Scaffold(body: Text('Home')),
          ),
          postApocalypseSendRoute(
            facade: facade,
            apocalypse: apoc,
            secrets: secrets,
            electrum: _Electrum(),
            activeEnvironment: _Env(),
            homePath: '/home',
            statefulSigning: () => stateful,
          ),
        ],
      );
      addTearDown(() {
        facade.dispose();
        apoc.dispose();
        router.dispose();
      });

      await t.pumpWidget(
        MaterialApp.router(
          theme: ThemeData(
            extensions: testBullExtensions,
            textTheme: testBullTypography.toTextTheme(),
          ),
          localizationsDelegates: bullUiLocalizationsDelegates,
          routerConfig: router,
        ),
      );
      await t.pumpAndSettle();

      String? txid;
      unawaited(
        PostApocalypseNavigation.pay(
          t.element(find.text('Home')),
          address: _addr,
          amountSat: BigInt.from(45000),
        ).then((v) => txid = v),
      );
      await t.pumpAndSettle();

      expect(find.byType(PaymentReviewPage), findsOneWidget);
      expect(wallet.preparedPaths, [SpendPath.stateful]);

      // Toggle stateless in extra -> re-prepares with stateless, then back to stateful.
      await t.tap(find.textContaining('Advanced settings'));
      await t.pumpAndSettle();
      await t.tap(find.textContaining('stateless'));
      await t.tap(find.byTooltip('Close'));
      await t.pumpAndSettle();
      expect(wallet.preparedPaths, [SpendPath.stateful, SpendPath.stateless]);

      // First Send fails broadcast -> stays on Review with signed tx kept.
      await t.tap(find.widgetWithText(BullButton, 'Send'));
      await pumpUntil(
        t,
        () =>
            wallet.broadcastCalls == 1 &&
            t.widgetList(find.byType(BullInfoCard)).isNotEmpty,
      );
      expect(wallet.signCalls, 1);
      expect(wallet.broadcastCalls, 1);
      expect(txid, isNull);
      expect(find.byType(PaymentReviewPage), findsOneWidget);

      // Retry Send resends kept signed tx without re-signing and pops with txid.
      await t.tap(find.widgetWithText(BullButton, 'Send'));
      await pumpUntil(t, () => t.widgetList(find.text('Home')).isNotEmpty);
      expect(wallet.signCalls, 1);
      expect(wallet.broadcastCalls, 2);
      expect(txid, wallet.broadcastTxid);
      expect(find.text('Home'), findsOneWidget);
    },
  );
}
