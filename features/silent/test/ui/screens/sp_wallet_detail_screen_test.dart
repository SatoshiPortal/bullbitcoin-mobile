import 'package:bull_ui/bull_ui.dart'
    show BullTransactionListItem, bullUiLocalizationsDelegate;

import 'dart:async';

import 'package:primitives/primitives.dart';
import 'package:bull_ui/testing.dart';
import 'package:silent/src/domain/silent_failure.dart';
import 'package:silent/src/presentation/sp_cubit.dart';
import 'package:silent/src/presentation/sp_state.dart';
import 'package:silent/src/ui/screens/sp_wallet_detail_screen.dart';
import 'package:silent/src/domain/entities/sp_coin.dart';
import 'package:silent/src/domain/entities/sp_notification.dart';
import 'package:silent/src/domain/entities/sp_payment.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../../sp_cubit_harness.dart';
import '../../sp_test_streams.dart';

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

Widget _buildPage({required SpCubit cubit}) => MaterialApp(
  theme: ThemeData(extensions: testBullExtensions),
  localizationsDelegates: const [
    bullUiLocalizationsDelegate,
    ...SilentLocalizations.localizationsDelegates,
  ],
  supportedLocales: SilentLocalizations.supportedLocales,
  home: BlocProvider.value(
    value: cubit,
    child: SpWalletDetailScreen(
      exitRedirectPath: '/exit-target',
      balanceBuilder: (context, amount) => Text('host balance $amount'),
      settingsIconBuilder: (_) => const Icon(Icons.settings),
    ),
  ),
);

class _MockSpCubit extends Mock implements SpCubit {}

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

    expect(find.text('Silent Payment Wallet'), findsOneWidget);
  });

  testWidgets('renders bottom action buttons', (tester) async {
    await pumpPage(tester);

    expect(find.text('Receive'), findsOneWidget);
    expect(find.text('Send'), findsOneWidget);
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

  testWidgets(
    'a failed balance read shows unavailable, never the last amount',
    (tester) async {
      await cubit.load();
      await pumpPage(tester);
      expect(find.text('host balance 5000'), findsOneWidget);

      when(() => loadUsecase.execute())
          .thenAnswer((_) async => const Err(SilentUnexpected('read failed')));
      await cubit.load();
      await tester.pump();

      expect(find.text('Balance unavailable'), findsOneWidget);
      expect(find.textContaining('host balance'), findsNothing);
      expect(find.text('No transactions yet.'), findsNothing);

      when(
        () => loadUsecase.execute(),
      ).thenAnswer((_) async => Ok<SpWalletData, SilentFailure>(_walletData()));
      await cubit.load();
      await tester.pump();
      expect(find.text('host balance 5000'), findsOneWidget);
      expect(find.text('Balance unavailable'), findsNothing);
    },
  );

  testWidgets('a wallet behind shows one status with its last scan', (
    tester,
  ) async {
    // Auto scanning off and the wallet behind: the status alone says so.
    await harness.autoScanUsecase.execute(isEnabled: false);
    when(() => loadUsecase.execute()).thenAnswer(
      (_) async => Ok<SpWalletData, SilentFailure>(
        _walletData(lastScannedHeight: 899990, chainTip: 900000),
      ),
    );

    await cubit.load();
    await pumpPage(tester);
    await tester.pump();

    final status = find.widgetWithText(ListTile, 'Scan behind');
    expect(status, findsOneWidget);
    expect(
      find.descendant(
        of: status,
        matching: find.textContaining('Last scanned'),
      ),
      findsOneWidget,
    );
    expect(find.byType(ListTile), findsOneWidget);
    expect(find.text('Scan'), findsNothing);
  });

  testWidgets('a synced wallet shows Synced with a check, not a link', (
    tester,
  ) async {
    when(() => loadUsecase.execute()).thenAnswer(
      (_) async => Ok<SpWalletData, SilentFailure>(
        _walletData(lastScannedHeight: 900000, chainTip: 900000),
      ),
    );

    await cubit.load();
    await pumpPage(tester);
    await tester.pump();

    expect(find.text('Synced'), findsOneWidget);
    expect(find.byIcon(Icons.check_circle), findsOneWidget);
    // A plain line: no row to tap.
    expect(find.byType(ListTile), findsNothing);
    expect(find.byIcon(Icons.chevron_right), findsNothing);
  });

  testWidgets('a running scan shows the time remaining next to it', (
    tester,
  ) async {
    final mock = _MockSpCubit();
    when(() => mock.state).thenReturn(
      const SpState(
        isScanning: true,
        scanPhase: SpScanPhase.receive,
        scanFrom: 800000,
        scanCurrent: 850000,
        scanTo: 900000,
        scanEtaSecs: 491,
        minBirthdayHeight: 709656,
      ),
    );
    when(() => mock.stream).thenAnswer((_) => const Stream.empty());
    when(() => mock.load()).thenAnswer((_) async {});
    when(() => mock.close()).thenAnswer((_) async {});

    await tester.pumpWidget(_buildPage(cubit: mock));
    await tester.pump();

    final status = find.widgetWithText(ListTile, 'Scan in progress');
    expect(status, findsOneWidget);
    expect(
      find.descendant(of: status, matching: find.text('~8m 11s remaining')),
      findsOneWidget,
    );
    // Block 850000 of 800000..900000, inclusive: just past halfway.
    expect(find.text('Block 850000 / 900000'), findsOneWidget);
    expect(find.text('50%'), findsOneWidget);
  });

  testWidgets('a running scan reads Scan in progress', (tester) async {
    final events = StreamController<SpNotification>.broadcast();
    addTearDown(events.close);
    when(() => harness.watchUsecase.execute()).thenAnswer((_) => events.stream);
    when(() => loadUsecase.execute()).thenAnswer(
      (_) async => Ok<SpWalletData, SilentFailure>(
        _walletData(lastScannedHeight: 800000, chainTip: 900000),
      ),
    );
    await cubit.load();
    await pumpPage(tester);

    events.add(const SpScanStarted(800001, 900000));
    await tester.pump();
    await tester.pump();

    expect(find.widgetWithText(ListTile, 'Scan in progress'), findsOneWidget);
    expect(find.text('Receiving'), findsNothing);
  });

  testWidgets('shows no Activity heading, matching the other wallets', (
    tester,
  ) async {
    await pumpPage(tester);
    await tester.pump();

    expect(find.text('Activity'), findsNothing);
  });

  testWidgets('an empty history reads like the other wallets', (tester) async {
    await cubit.load();
    await pumpPage(tester);
    await tester.pump();

    // The shared list's empty state: text only, no icon of its own.
    expect(find.text('No transactions yet.'), findsOneWidget);
    expect(find.byIcon(Icons.search_off), findsNothing);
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

    expect(find.byType(BullTransactionListItem), findsOneWidget);
  });

  // The flag itself is computed by LoadSpWalletDataUsecase (see its test); the
  // screen only has to render it.
  testWidgets('shows SP badge when a payment is flagged as an SP output', (
    tester,
  ) async {
    final txid = 'aa' * 32;
    when(() => loadUsecase.execute()).thenAnswer(
      (_) async => Ok<SpWalletData, SilentFailure>(
        _walletData(
          history: [
            SpPayment(
              txid: txid,
              direction: SpPaymentDirection.receive,
              status: SpPaymentStatus.unconfirmed,
              amountSat: Sats.fromInt(1000),
              hasSpOutput: true,
            ),
          ],
        ),
      ),
    );
    await cubit.load();
    await pumpPage(tester);
    await tester.pump();

    expect(find.text('SP'), findsOneWidget);
  });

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

  testWidgets('shows verified payment time ago with confirmation icon', (
    tester,
  ) async {
    final timestamp = BigInt.from(
      DateTime.now()
              .subtract(const Duration(hours: 2))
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

    expect(find.textContaining('ago'), findsOneWidget);
    expect(find.byIcon(Icons.check_circle), findsOneWidget);
    expect(find.textContaining('Block 800000'), findsNothing);
  });

  testWidgets('shows failed verification with error background', (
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

    expect(find.text('Verification failed'), findsOneWidget);
    expect(find.byType(BullTransactionListItem), findsOneWidget);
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

    expect(find.text('Verifying'), findsOneWidget);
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

    notifications.add(const SpScanStarted(957218, 968876));
    notifications.add(const SpScanCompleted());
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
    await pumpPage(tester);

    notifications.add(const SpHeaderCheckpointMismatch());
    await tester.pump();

    expect(find.text('Electrum server sends a wrong chain'), findsOneWidget);
    expect(
      find.text(
        'This server does not follow the real Bitcoin chain. Switch to '
        'another Electrum server in the settings.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('shows scan strip when scanning', (tester) async {
    final semantics = tester.ensureSemantics();
    when(() => loadUsecase.execute()).thenAnswer(
      (_) async => Ok<SpWalletData, SilentFailure>(
        _walletData(lastScannedHeight: 800000),
      ),
    );
    await cubit.load();
    final launch = Completer<Result<void, SilentFailure>>();
    when(
      () => harness.scanUsecase.execute(startHeight: any(named: 'startHeight')),
    ).thenAnswer((_) => launch.future);
    unawaited(cubit.scan());
    await pumpPage(tester);
    await tester.pump();

    expect(find.byType(LinearProgressIndicator), findsWidgets);
    final row = find.widgetWithText(ListTile, 'Starting scan…');
    expect(tester.getSize(row).height, greaterThanOrEqualTo(48));
    final status = find.semantics.byPredicate(
      (node) =>
          node.label.contains('Starting scan…') &&
          node.getSemanticsData().hasAction(SemanticsAction.tap),
    );
    expect(status, findsOne);
    expect(find.text('No transactions yet.'), findsOneWidget);
    semantics.dispose();
  });
}
