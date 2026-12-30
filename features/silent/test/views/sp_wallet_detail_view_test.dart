import 'package:transactions_pages/transactions_pages.dart'
    show TransactionHistoryRow, TransactionsLocalizations;
import 'package:bull_ui/bull_ui.dart'
    show
        BullAmountScope,
        BullAmountSnapshot,
        BullRefreshIndicator,
        BullRefreshIndicatorState,
        bullUiLocalizationsDelegate;

import 'dart:async';

import 'package:primitives/primitives.dart';
import 'package:bull_ui/testing.dart';
import 'package:silent/src/domain/silent_failure.dart';
import 'package:silent/src/presentation/sp_cubit.dart';
import 'package:silent/src/views/sp_wallet_detail_view.dart';
import 'package:silent/src/domain/entities/sp_coin.dart';
import 'package:silent/src/domain/entities/sp_notification.dart';
import 'package:silent/src/domain/entities/sp_scan_status.dart';
import 'package:silent/src/domain/entities/sp_payment.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';
import 'package:silent/src/sp_router.dart';

import '../sp_cubit_harness.dart';
import '../sp_test_streams.dart';

import 'package:silent/localizations.dart';
import 'package:silent/src/domain/entities/sp_wallet_data.dart';

// A funded wallet snapshot; only the fields these tests toggle are exposed.
SpWalletData _walletData({
  List<SpPayment> history = const <SpPayment>[],
  List<SpCoin> coins = const <SpCoin>[],
  bool isScanning = false,
  int? lastScannedHeight,
  int? chainTip,
}) => spWalletData(
  confirmedSat: Sats.fromInt(5000),
  history: history,
  coins: coins,
  isScanning: isScanning,
  lastScannedHeight: lastScannedHeight,
  chainTip: chainTip,
);

Widget _walletView(SpCubit cubit) => BlocProvider.value(
  value: cubit,
  child: SpWalletDetailView(
    exitRedirectPath: '/exit-target',
    balanceBuilder: (context, amount) => Text('host balance $amount'),
  ),
);

Widget _buildPage({required SpCubit cubit}) => MaterialApp(
  theme: ThemeData(extensions: testBullExtensions),
  localizationsDelegates: const [
    TransactionsLocalizations.delegate,
    bullUiLocalizationsDelegate,
    ...SilentLocalizations.localizationsDelegates,
  ],
  supportedLocales: SilentLocalizations.supportedLocales,
  home: BullAmountScope(
    snapshot: const BullAmountSnapshot(
      unit: BitcoinUnit.sats,
      hideAmounts: false,
      isReady: true,
    ),
    writeUnit: (_) async => true,
    child: _walletView(cubit),
  ),
);

void main() {
  late SpCubitHarness harness;
  late MockLoadSpWalletDataUsecase loadUsecase;

  late SpCubit cubit;

  setUp(() {
    harness = SpCubitHarness();
    loadUsecase = harness.loadUsecase;
    when(
      () => loadUsecase.execute(),
    ).thenAnswer((_) async => Ok<SpWalletData, SilentFailure>(_walletData()));
    when(() => harness.watchUsecase.execute())
        .thenAnswer((_) => openSpNotificationStream());

    cubit = harness.build();
  });

  tearDown(() => cubit.close());

  Future<void> pumpPage(WidgetTester tester) async {
    await tester.pumpWidget(_buildPage(cubit: cubit));
  }

  testWidgets('renders wallet title', (tester) async {
    await pumpPage(tester);

    expect(find.bySemanticsLabel('Silent Payment Wallet'), findsOneWidget);
  });

  testWidgets('renders bottom action buttons', (tester) async {
    await pumpPage(tester);

    expect(find.text('RECEIVE'), findsOneWidget);
    expect(find.text('SEND'), findsOneWidget);
    // Scanning moved to SP settings; the wallet keeps only receive and send.
    expect(find.text('Scan'), findsNothing);
  });

  testWidgets('passes the current sats to the host balance widget', (
    tester,
  ) async {
    await cubit.load();
    await pumpPage(tester);

    expect(find.text('host balance 5000'), findsOneWidget);
    expect(find.byTooltip('Silent Payments Wallet Settings'), findsOneWidget);
  });

  testWidgets('the nudge Scan button scans in place, without routing away', (
    tester,
  ) async {
    // Auto scanning off and the wallet behind, so the nudge card renders.
    await harness.autoScanUsecase.execute(isEnabled: false);
    when(() => loadUsecase.execute()).thenAnswer(
      (_) async => Ok<SpWalletData, SilentFailure>(
        _walletData(lastScannedHeight: 899990, chainTip: 900000),
      ),
    );

    when(
      () => harness.scanUsecase.execute(startHeight: any(named: 'startHeight')),
    ).thenAnswer((_) async => const Ok<void, SilentFailure>(null));

    await cubit.load();
    await pumpPage(tester);
    await tester.pump();

    expect(find.textContaining('Last scanned'), findsOneWidget);

    await tester.tap(find.text('Scan'));
    await tester.pump();

    // The scan starts here; the user is not sent to the scan screen.
    verify(() => harness.scanUsecase.execute(startHeight: null)).called(1);
  });

  testWidgets('shows no Activity heading, matching the other wallets', (
    tester,
  ) async {
    await pumpPage(tester);
    await tester.pump();

    expect(find.text('Activity'), findsNothing);
  });

  testWidgets('shows empty state message when no history', (tester) async {
    await cubit.load();
    await pumpPage(tester);
    await tester.pump();

    expect(find.text('No transactions yet.'), findsOneWidget);
  });

  testWidgets('shows payment tiles when history is non-empty', (tester) async {
    when(() => loadUsecase.execute()).thenAnswer(
      (_) async => Ok<SpWalletData, SilentFailure>(
        _walletData(
          history: [
            SpPayment(
              txid: 'aa' * 32,
              direction: SpPaymentDirection.receive,
              status: SpPaymentStatus.unconfirmed,
              amountSat: Sats.fromInt(1000),
            ),
          ],
        ),
      ),
    );
    await cubit.load();
    await pumpPage(tester);
    await tester.pump();

    expect(find.byType(TransactionHistoryRow), findsOneWidget);
  });

  // The flag itself is computed by LoadSpWalletDataUsecase (see its test); the
  // screen only has to render it.
  for (final (hasSpOutput, source) in [
    (true, 'Silent Payment'),
    (false, 'Taproot'),
  ]) {
    testWidgets('a received payment names its $source provenance', (
      tester,
    ) async {
      when(() => loadUsecase.execute()).thenAnswer(
        (_) async => Ok<SpWalletData, SilentFailure>(
          _walletData(
            history: [
              SpPayment(
                txid: 'aa' * 32,
                direction: SpPaymentDirection.receive,
                status: SpPaymentStatus.unconfirmed,
                amountSat: Sats.fromInt(1000),
                hasSpOutput: hasSpOutput,
              ),
            ],
          ),
        ),
      );
      await cubit.load();
      await pumpPage(tester);
      await tester.pump();

      final row = find.byType(TransactionHistoryRow);
      expect(
        find.descendant(of: row, matching: find.text(source)),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel(RegExp('Received[\\s\\S]*$source')),
        findsOneWidget,
      );
    });
  }

  testWidgets('shows verifying payment status', (tester) async {
    final timestamp = BigInt.from(
      DateTime.now()
              .subtract(const Duration(minutes: 5))
              .millisecondsSinceEpoch ~/
          1000,
    );
    when(() => loadUsecase.execute()).thenAnswer(
      (_) async => Ok<SpWalletData, SilentFailure>(
        _walletData(
          history: [
            SpPayment(
              txid: 'aa' * 32,
              direction: SpPaymentDirection.receive,
              status: SpPaymentStatus.confirmedUnverified,
              amountSat: Sats.fromInt(1000),
              height: 800000,
              timestamp: timestamp,
            ),
          ],
        ),
      ),
    );
    await cubit.load();
    await pumpPage(tester);
    await tester.pump();

    expect(find.textContaining('Verifying'), findsOneWidget);
    expect(find.textContaining('ago'), findsOneWidget);
    expect(find.textContaining('Block 800000'), findsNothing);
  });

  testWidgets('shows local time and keeps confirmation in semantics', (
    tester,
  ) async {
    final timestamp = BigInt.from(
      DateTime(2026, 12, 17, 19, 8).millisecondsSinceEpoch ~/ 1000,
    );
    when(() => loadUsecase.execute()).thenAnswer(
      (_) async => Ok<SpWalletData, SilentFailure>(
        _walletData(
          history: [
            SpPayment(
              txid: 'aa' * 32,
              direction: SpPaymentDirection.receive,
              status: SpPaymentStatus.verified,
              amountSat: Sats.fromInt(1000),
              height: 800000,
              timestamp: timestamp,
            ),
          ],
        ),
      ),
    );
    await cubit.load();
    await pumpPage(tester);
    await tester.pump();

    expect(find.text('7:08\u202FPM'), findsOneWidget);
    expect(find.byIcon(Icons.check_circle), findsNothing);
    expect(find.bySemanticsLabel(RegExp(r'\bConfirmed\b')), findsOneWidget);
    expect(find.textContaining('Block 800000'), findsNothing);
  });

  testWidgets('shows a separate action for failed verification', (
    tester,
  ) async {
    when(() => loadUsecase.execute()).thenAnswer(
      (_) async => Ok<SpWalletData, SilentFailure>(
        _walletData(
          history: [
            SpPayment(
              txid: 'bb' * 32,
              direction: SpPaymentDirection.send,
              status: SpPaymentStatus.verifyFailed,
              amountSat: Sats.fromInt(2000),
            ),
          ],
        ),
      ),
    );
    await cubit.load();
    await pumpPage(tester);
    await tester.pump();

    final status = find.widgetWithText(TextButton, 'Verification failed');
    expect(status, findsOneWidget);
    expect(tester.getSize(status).height, greaterThanOrEqualTo(48));
    expect(find.byType(TransactionHistoryRow), findsOneWidget);
    expect(find.text('-2,000 SATS', findRichText: true), findsOneWidget);
  });

  testWidgets('a confirmed payment with no time sits under Verifying', (
    tester,
  ) async {
    when(() => loadUsecase.execute()).thenAnswer(
      (_) async => Ok<SpWalletData, SilentFailure>(
        _walletData(
          history: [
            SpPayment(
              txid: 'cc' * 32,
              direction: SpPaymentDirection.receive,
              status: SpPaymentStatus.verified,
              amountSat: Sats.fromInt(1000),
              height: 800000,
            ),
          ],
        ),
      ),
    );
    await cubit.load();
    await pumpPage(tester);
    await tester.pump();

    expect(find.text('VERIFYING'), findsOneWidget);
    expect(find.text('Confirmed'), findsOneWidget);
    expect(find.text('Pending'), findsNothing);
  });

  testWidgets('warns when the Blindbit server is behind the chain', (
    tester,
  ) async {
    final notifications = StreamController<SpNotification>.broadcast();
    addTearDown(notifications.close);
    when(() => harness.watchUsecase.execute())
        .thenAnswer((_) => notifications.stream);
    when(() => loadUsecase.execute()).thenAnswer(
      (_) async => Ok<SpWalletData, SilentFailure>(
        _walletData(lastScannedHeight: 968876, chainTip: 970180),
      ),
    );
    await cubit.load();
    await pumpPage(tester);

    // The scanner has caught up with a server whose tip is 968876.
    harness.scan(
      const SpScanStatus(activity: SpScanActivity.watching, to: 968876),
    );
    await tester.pump();
    await tester.pump();

    expect(
      find.text(
        'The scan server is 1304 blocks behind the chain, so recent payments '
        'may be missing until it catches up.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('tells the user to switch server on a checkpoint mismatch', (
    tester,
  ) async {
    final notifications = StreamController<SpNotification>.broadcast();
    addTearDown(notifications.close);
    when(() => harness.watchUsecase.execute())
        .thenAnswer((_) => notifications.stream);
    await cubit.load();
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, _) => _walletView(cubit)),
        GoRoute(
          path: SpRoute.spSettings.path,
          name: SpRoute.spSettings.name,
          builder: (_, _) => const Scaffold(body: Text('Settings destination')),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      MaterialApp.router(
        routerConfig: router,
        theme: ThemeData(extensions: testBullExtensions),
        localizationsDelegates: const [
          TransactionsLocalizations.delegate,
          bullUiLocalizationsDelegate,
          ...SilentLocalizations.localizationsDelegates,
        ],
        supportedLocales: SilentLocalizations.supportedLocales,
      ),
    );

    notifications.add(const SpHeaderCheckpointMismatch());
    await tester.pump();

    // The hero status names the problem; the advice lives on the header
    // validation page and the status opens settings directly.
    expect(find.text('Electrum server sends a wrong chain'), findsOneWidget);
    await tester.tap(
      find.bySemanticsLabel(RegExp('Electrum server sends a wrong chain')),
    );
    await tester.pumpAndSettle();
    expect(find.text('Settings destination'), findsOneWidget);
  });

  testWidgets('a failed header validation does not hide a needed scan', (
    tester,
  ) async {
    final notifications = StreamController<SpNotification>.broadcast();
    addTearDown(notifications.close);
    when(() => harness.watchUsecase.execute())
        .thenAnswer((_) => notifications.stream);
    await cubit.load();
    await pumpPage(tester);

    notifications.add(
      const SpHeaderProgressFailed(SpHeaderValidationPhase.replay),
    );
    await tester.pump();
    await tester.pump();

    expect(find.text('Scan needed'), findsOneWidget);
    expect(find.text('Header verification failed'), findsNothing);
  });

  testWidgets('a failed header validation leads once the scan is done', (
    tester,
  ) async {
    final notifications = StreamController<SpNotification>.broadcast();
    addTearDown(notifications.close);
    when(() => harness.watchUsecase.execute())
        .thenAnswer((_) => notifications.stream);
    when(() => loadUsecase.execute()).thenAnswer(
      (_) async => Ok<SpWalletData, SilentFailure>(
        _walletData(lastScannedHeight: 900000, chainTip: 900000),
      ),
    );
    await cubit.load();
    await pumpPage(tester);

    notifications.add(
      const SpHeaderProgressFailed(SpHeaderValidationPhase.replay),
    );
    await tester.pump();
    await tester.pump();

    expect(find.text('Header verification failed'), findsOneWidget);
    expect(find.text('Synced'), findsNothing);
  });

  group('the scan status', () {
    Future<void> loadAt(WidgetTester tester, {required int scanned}) async {
      when(() => loadUsecase.execute()).thenAnswer(
        (_) async => Ok<SpWalletData, SilentFailure>(
          _walletData(lastScannedHeight: scanned, chainTip: 900000),
        ),
      );
      await cubit.load();
      await pumpPage(tester);
      await tester.pump();
    }

    testWidgets('of a wallet at the tip is Synced while scanning is on', (
      tester,
    ) async {
      await loadAt(tester, scanned: 900000);

      expect(find.text('Synced'), findsOneWidget);
      expect(find.text('Scanning is off'), findsNothing);
    });

    // Off, the wallet falls behind with the next block: Synced would not
    // hold for long, and would hide that nothing is scanning.
    testWidgets('of a wallet at the tip is off while scanning is off', (
      tester,
    ) async {
      await harness.autoScanUsecase.execute(isEnabled: false);

      await loadAt(tester, scanned: 900000);

      expect(find.text('Scanning is off'), findsOneWidget);
      expect(find.text('Synced'), findsNothing);
    });

    testWidgets('of a wallet behind is off, with the card that scans', (
      tester,
    ) async {
      await harness.autoScanUsecase.execute(isEnabled: false);

      await loadAt(tester, scanned: 899990);

      expect(find.text('Scanning is off'), findsOneWidget);
      expect(find.text('Scan behind'), findsNothing);
      expect(find.textContaining('Last scanned'), findsOneWidget);
    });
  });

  testWidgets('shows scan strip when scanning', (tester) async {
    when(() => loadUsecase.execute()).thenAnswer(
      (_) async => Ok<SpWalletData, SilentFailure>(
        _walletData(lastScannedHeight: 800000),
      ),
    );
    harness.scan(const SpScanStatus(activity: SpScanActivity.scanning));
    await cubit.load();
    await pumpPage(tester);
    await tester.pump();

    expect(find.byType(LinearProgressIndicator), findsWidgets);
    expect(find.text('Scanning'), findsOneWidget);
    expect(find.bySemanticsLabel('Scan'), findsOneWidget);
    expect(find.textContaining('null'), findsNothing);
  });

  testWidgets('a pull keeps the scan line without adding one', (tester) async {
    final notifications = StreamController<SpNotification>.broadcast();
    addTearDown(notifications.close);
    when(() => harness.watchUsecase.execute())
        .thenAnswer((_) => notifications.stream);
    when(() => loadUsecase.execute()).thenAnswer(
      (_) async => Ok<SpWalletData, SilentFailure>(
        _walletData(lastScannedHeight: 800000),
      ),
    );
    await cubit.load();
    await pumpPage(tester);
    harness.scan(
      const SpScanStatus(
        activity: SpScanActivity.scanning,
        phase: SpScanPhase.receive,
        from: 800000,
        to: 801000,
        current: 800000,
      ),
    );
    notifications.add(
      const SpHeaderProgressStarted(
        phase: SpHeaderValidationPhase.initialSync,
        start: 800000,
        end: 801000,
      ),
    );
    await tester.pump();
    await tester.pump();
    final progress = find.byType(LinearProgressIndicator);
    final visible = find.byElementPredicate((element) {
      if (element.widget is! LinearProgressIndicator) return false;
      final fade = element.findAncestorWidgetOfExactType<FadeTransition>();
      return fade == null || fade.opacity.value > 0;
    });
    // Header validation shows as the hero status, not as a second line.
    expect(visible, findsOneWidget);
    final shown = tester
        .state<BullRefreshIndicatorState>(find.byType(BullRefreshIndicator))
        .show();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 500));
    // The Silent wallet home has no refresh line of its own, so its scan line
    // stays the only progress shown during a pull.
    expect(find.byKey(const ValueKey('bull-refresh-progress')), findsNothing);
    expect(progress, findsOneWidget);
    expect(visible, findsOneWidget);
    await tester.pumpAndSettle();
    await shown;
  });
}
