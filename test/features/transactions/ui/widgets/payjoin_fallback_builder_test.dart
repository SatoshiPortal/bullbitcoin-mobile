import 'dart:async';

import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart' show BullButton;
import 'package:transactions/testing.dart';
import 'package:bb_mobile/localizations.dart';
import 'package:bull_payjoin/bull_payjoin.dart';
import 'package:clock/clock.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:primitives/primitives.dart';

class _MockTransactionDetailsCubit extends Mock
    implements TransactionDetailsCubit {}

PayjoinSenderSession _session(PayjoinStatus status) => PayjoinSenderSession(
  status: status,
  uri: 'bitcoin:tb1qsender?pj=https://payjo.in',
  network: BitcoinNetwork.testnet,
  walletId: 'wallet',
  originalTransactionId: 'original-tx',
  amount: Sats.fromInt(50000),
  createdAt: DateTime(2026),
  expiresAt: DateTime(2026).add(const Duration(minutes: 1)),
);

/// Pinned the way the Status and Details footers do.
Widget _fallback(PayjoinSession? payjoin) => PayjoinFallbackBuilder(
  payjoin: payjoin,
  builder: (context, fallback) => fallback == null
      ? const SizedBox.shrink()
      : BullButton.secondary(
          label: fallback.kind.resolve(context),
          onPressed: fallback.onPressed,
        ),
);

void main() {
  test('fallback verification failures reach the payment notes', () {
    const failure = TransactionPayjoinVerificationFailure(
      'preflight unavailable',
    );
    final state = TransactionDetailsState(
      transaction: Transaction(payjoin: _session(PayjoinStatus.requested)),
      failure: failure,
    );
    expect(state.payjoinBroadcastFailure, same(failure));
    expect(state.loadFailure, isNull);
  });

  testWidgets('receiver details waits for the shared deadline then refreshes', (
    tester,
  ) async {
    final cubit = _MockTransactionDetailsCubit();
    final session = PayjoinReceiverSession(
      status: PayjoinStatus.proposed,
      id: '0123456789abcdef',
      network: BitcoinNetwork.testnet,
      walletId: 'wallet',
      createdAt: DateTime(2026),
      expiresAt: DateTime(2027),
      payjoinUri: 'bitcoin:address',
      hasOriginalTransaction: true,
      hasProposal: true,
      fallbackAvailableAt: clock.now().add(const Duration(seconds: 60)),
    );
    final state = TransactionDetailsState(
      transaction: Transaction(payjoin: session),
    );
    when(() => cubit.state).thenReturn(state);
    when(() => cubit.stream).thenAnswer((_) => const Stream.empty());
    var available = false;
    when(() => cubit.canBroadcastPayjoinOriginalTx())
        .thenAnswer((_) async => Ok(available));
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.themeData(AppThemeType.light),
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: BlocProvider<TransactionDetailsCubit>.value(
          value: cubit,
          child: Scaffold(body: _fallback(session)),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Receive without Payjoin'), findsNothing);
    verify(() => cubit.canBroadcastPayjoinOriginalTx()).called(1);
    available = true;
    await tester.pump(const Duration(seconds: 61));
    await tester.pump();
    expect(find.text('Receive without Payjoin'), findsOneWidget);
    verify(() => cubit.canBroadcastPayjoinOriginalTx()).called(1);
  });

  testWidgets('asks again when the deadline answer is still "not yet"', (
    tester,
  ) async {
    final cubit = _MockTransactionDetailsCubit();
    final session = PayjoinReceiverSession(
      status: PayjoinStatus.proposed,
      id: '0123456789abcdef',
      network: BitcoinNetwork.testnet,
      walletId: 'wallet',
      createdAt: DateTime(2026),
      expiresAt: DateTime(2027),
      payjoinUri: 'bitcoin:address',
      hasOriginalTransaction: true,
      hasProposal: true,
      fallbackAvailableAt: clock.now().add(const Duration(seconds: 60)),
    );
    final state = TransactionDetailsState(
      transaction: Transaction(payjoin: session),
    );
    when(() => cubit.state).thenReturn(state);
    when(() => cubit.stream).thenAnswer((_) => const Stream.empty());
    var checks = 0;
    // The engine's wall clock trails the widget timer by a moment: the
    // answer at the deadline is still "not yet".
    when(() => cubit.canBroadcastPayjoinOriginalTx()).thenAnswer((_) async {
      checks++;
      return Ok(checks >= 3);
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.themeData(AppThemeType.light),
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: BlocProvider<TransactionDetailsCubit>.value(
          value: cubit,
          child: Scaffold(body: _fallback(session)),
        ),
      ),
    );
    await tester.pump();
    expect(checks, 1);
    expect(find.text('Receive without Payjoin'), findsNothing);
    await tester.pump(const Duration(seconds: 60));
    await tester.pump();
    expect(checks, 2);
    expect(find.text('Receive without Payjoin'), findsNothing);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(checks, 3);
    expect(find.text('Receive without Payjoin'), findsOneWidget);
  });

  testWidgets('retries a failed eligibility check without a session change', (
    tester,
  ) async {
    final cubit = _MockTransactionDetailsCubit();
    // Seeded hidden: the session alone does not say whether the original
    // transaction is held, so only the cubit's answer can show the button.
    final session = PayjoinReceiverSession(
      status: PayjoinStatus.proposed,
      id: '0123456789abcdef',
      network: BitcoinNetwork.testnet,
      walletId: 'wallet',
      createdAt: DateTime(2026),
      expiresAt: DateTime(2027),
      payjoinUri: 'bitcoin:address',
      hasOriginalTransaction: false,
      hasProposal: true,
    );
    final state = TransactionDetailsState(
      transaction: Transaction(payjoin: session),
    );
    when(() => cubit.state).thenReturn(state);
    when(() => cubit.stream).thenAnswer((_) => const Stream.empty());
    var checks = 0;
    when(() => cubit.canBroadcastPayjoinOriginalTx()).thenAnswer((_) async {
      checks++;
      return checks < 3
          ? const Err(TransactionPayjoinVerificationFailure('server down'))
          : const Ok(true);
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.themeData(AppThemeType.light),
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: BlocProvider<TransactionDetailsCubit>.value(
          value: cubit,
          child: Scaffold(body: _fallback(session)),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Receive without Payjoin'), findsNothing);
    expect(checks, 1);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(checks, 2);
    expect(find.text('Receive without Payjoin'), findsNothing);
    await tester.pump(const Duration(seconds: 2));
    await tester.pump();
    expect(checks, 3);
    expect(find.text('Receive without Payjoin'), findsOneWidget);
  });

  testWidgets('shows processing feedback then hides when payjoin aborts', (
    tester,
  ) async {
    final cubit = _MockTransactionDetailsCubit();
    final updates = StreamController<TransactionDetailsState>.broadcast();
    var state = TransactionDetailsState(
      transaction: Transaction(payjoin: _session(PayjoinStatus.requested)),
    );
    when(() => cubit.state).thenAnswer((_) => state);
    when(() => cubit.stream).thenAnswer((_) => updates.stream);
    when(() => cubit.canBroadcastPayjoinOriginalTx()).thenAnswer(
      (_) async => Ok(state.payjoin?.canManuallyBroadcastOriginal ?? false),
    );
    when(() => cubit.broadcastPayjoinOriginalTx()).thenReturn(true);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.themeData(AppThemeType.light),
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: BlocProvider<TransactionDetailsCubit>.value(
          value: cubit,
          child: Scaffold(
            body: BlocBuilder<TransactionDetailsCubit, TransactionDetailsState>(
              builder: (context, current) => _fallback(current.payjoin),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Send without Payjoin'), findsOneWidget);
    state = TransactionDetailsState(
      transaction: Transaction(payjoin: _session(PayjoinStatus.requested)),
    );
    updates.add(state);
    await tester.pump();
    verify(() => cubit.canBroadcastPayjoinOriginalTx()).called(1);

    await tester.tap(find.text('Send without Payjoin'));
    await tester.pump();
    expect(find.text('Processing as a regular transaction…'), findsOneWidget);

    state = TransactionDetailsState(
      transaction: Transaction(payjoin: _session(PayjoinStatus.aborted)),
    );
    updates.add(state);
    await tester.pump();

    expect(find.text('Send without Payjoin'), findsNothing);
    await tester.pump(const Duration(seconds: 3));
    await updates.close();
  });
}
