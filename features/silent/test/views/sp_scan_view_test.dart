import 'package:bull_ui/bull_ui.dart'
    show BullButton, BullTopBar, BullUiLocalizations;
import 'package:bull_ui/testing.dart';
import 'package:flutter/semantics.dart' show SemanticsAction;

import 'package:silent/src/domain/silent_failure.dart';
import 'package:primitives/primitives.dart';
import 'package:silent/src/presentation/sp_cubit.dart';
import 'package:silent/src/views/sp_scan_view.dart';
import 'package:silent/src/domain/entities/sp_scan_status.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../sp_cubit_harness.dart';
import '../sp_test_streams.dart';

import 'package:silent/localizations.dart';
import 'package:silent/src/domain/entities/sp_wallet_data.dart';

Widget _buildPage(SpCubit cubit) => MaterialApp(
  theme: ThemeData(extensions: testBullExtensions),
  localizationsDelegates: const [
    BullUiLocalizations.delegate,
    ...SilentLocalizations.localizationsDelegates,
  ],
  supportedLocales: SilentLocalizations.supportedLocales,
  home: BlocProvider<SpCubit>.value(value: cubit, child: const SpScanView()),
);

void main() {
  late SpCubitHarness harness;
  late MockLoadSpWalletDataUsecase loadUsecase;
  late MockStopSpScanUsecase stopUsecase;
  late MockScanSpWalletUsecase scanUsecase;
  late MockWatchSpNotificationsUsecase watchUsecase;
  late SpCubit cubit;

  setUp(() {
    harness = SpCubitHarness();
    loadUsecase = harness.loadUsecase;
    stopUsecase = harness.stopUsecase;
    scanUsecase = harness.scanUsecase;
    watchUsecase = harness.watchUsecase;

    when(
      () => loadUsecase.execute(),
    ).thenAnswer((_) async => Ok<SpWalletData, SilentFailure>(spWalletData()));
    when(() => stopUsecase.execute()).thenAnswer((_) async => const Ok(null));
    when(() => scanUsecase.execute(startHeight: any(named: 'startHeight')))
        .thenAnswer((_) async => const Ok<void, SilentFailure>(null));
    when(() => watchUsecase.execute())
        .thenAnswer((_) => openSpNotificationStream());

    cubit = harness.build();
  });

  tearDown(() => cubit.close());

  /// A pass in flight over blocks [1, 9].
  SpScanStatus pass({int current = 1, DateTime? startedAt}) => SpScanStatus(
    activity: SpScanActivity.scanning,
    phase: SpScanPhase.receive,
    from: 1,
    to: 9,
    current: current,
    startedAt: startedAt ?? DateTime.now(),
  );

  /// A pass that took a minute ends with the scanner caught up.
  Future<void> finishPass(WidgetTester tester) async {
    harness.scan(
      pass(startedAt: DateTime.now().subtract(const Duration(minutes: 1))),
    );
    await tester.pump();
    harness.scan(
      const SpScanStatus(activity: SpScanActivity.watching, to: 900000),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
  }

  Future<void> loadWith(WidgetTester tester, SpWalletData data) async {
    when(() => loadUsecase.execute())
        .thenAnswer((_) async => Ok<SpWalletData, SilentFailure>(data));
    await cubit.load();
    await tester.pumpWidget(_buildPage(cubit));
    await tester.pump();
  }

  testWidgets('renders scan page title', (tester) async {
    await tester.pumpWidget(_buildPage(cubit));
    expect(_label('Scan'), findsOneWidget);
  });

  testWidgets('scanning shows progress indicator and Stop', (tester) async {
    harness.scan(pass());
    await loadWith(tester, spWalletData());

    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    expect(_label('Stop'), findsOneWidget);
  });

  testWidgets('scan progress shows determinate bar and current/target', (
    tester,
  ) async {
    await cubit.load();
    await tester.pumpWidget(_buildPage(cubit));

    // Two pumps: the first lets the broadcast stream deliver to the cubit,
    // the second rebuilds on the emitted state.
    harness.scan(pass(current: 5));
    await tester.pump();
    await tester.pump();

    // Inclusive range [1, 9]: block 5 is the 5th of 9, not the 4th of 8.
    expect(find.text('56%'), findsOneWidget);
    expect(find.text('Step 1 of 2: Receiving · Block 5 / 9'), findsOneWidget);
    expect(find.text('Elapsed'), findsOneWidget);
    final indicator = tester.widget<LinearProgressIndicator>(
      find.byType(LinearProgressIndicator),
    );
    expect(indicator.value, closeTo(5 / 9, 0.001));
  });

  testWidgets('Stop turns scanning off', (tester) async {
    harness.scan(pass());
    await loadWith(tester, spWalletData());

    await tester.tap(_label('Stop'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    verify(() => stopUsecase.execute()).called(1);
    expect(harness.autoScanRepo.isEnabledNow, isFalse);
  });

  testWidgets('a scanner that is being retried says so, and can be stopped', (
    tester,
  ) async {
    harness.scan(
      const SpScanStatus(
        activity: SpScanActivity.retrying,
        phase: SpScanPhase.receive,
        from: 1,
        to: 9,
        current: 5,
        failure: SilentBackendUnreachable('HTTP GET failed: timeout'),
      ),
    );
    await loadWith(tester, spWalletData());

    expect(find.text("Can't reach the server. Retrying…"), findsOneWidget);
    // The pass it was in keeps its progress.
    expect(find.text('56%'), findsOneWidget);
    expect(_label('Stop'), findsOneWidget);
  });

  testWidgets('a synced wallet that lost its server shows no progress figure', (
    tester,
  ) async {
    // What a scanner waiting at the tip leaves behind when it fails: the tip
    // it had reached, and no pass.
    harness.scan(
      const SpScanStatus(
        activity: SpScanActivity.retrying,
        to: 9,
        failure: SilentBackendUnreachable('HTTP GET failed: unreachable'),
      ),
    );
    await loadWith(tester, spWalletData());

    expect(find.text("Can't reach the server. Retrying…"), findsOneWidget);
    expect(find.text('0%'), findsNothing);
    expect(find.text('Scanning'), findsNothing);
    expect(find.byType(LinearProgressIndicator), findsNothing);
    expect(_label('Stop'), findsOneWidget);
  });

  testWidgets('Stop while retrying with no pass turns scanning off', (
    tester,
  ) async {
    harness.scan(
      const SpScanStatus(
        activity: SpScanActivity.retrying,
        to: 9,
        failure: SilentBackendUnreachable('HTTP GET failed: unreachable'),
      ),
    );
    await loadWith(tester, spWalletData());

    await tester.tap(_label('Stop'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(harness.autoScanRepo.isEnabledNow, isFalse);
  });

  testWidgets('never scanned with bounds shows the start-height chooser', (
    tester,
  ) async {
    await loadWith(
      tester,
      spWalletData(chainTip: 900000, minBirthdayHeight: 709632),
    );

    expect(find.byType(Slider), findsOneWidget);
    expect(find.text('EARLIEST'), findsOneWidget);
    expect(_label('Start scan from 709632'), findsOneWidget);
  });

  testWidgets('a known birthday is where the chooser starts', (tester) async {
    await loadWith(
      tester,
      spWalletData(
        chainTip: 900000,
        minBirthdayHeight: 709632,
        birthdayHeight: 850000,
      ),
    );

    expect(_label('Start scan from 850000'), findsOneWidget);
    // The earliest block is still one tap away.
    expect(_label('Earliest'), findsOneWidget);
  });

  testWidgets('tapping Start from chosen height scans from that height', (
    tester,
  ) async {
    await loadWith(
      tester,
      spWalletData(chainTip: 900000, minBirthdayHeight: 709632),
    );

    await tester.tap(_label('Start scan from 709632'));
    await tester.pump();

    verify(() => scanUsecase.execute(startHeight: 709632)).called(1);
  });

  testWidgets('uses the scan server tip when the chain tip is unknown', (
    tester,
  ) async {
    when(() => harness.scanTipUsecase.execute())
        .thenAnswer((_) async => const Ok(900000));
    await loadWith(tester, spWalletData(minBirthdayHeight: 709656));
    await tester.pumpAndSettle();
    expect(_label('Start scan from 709656'), findsOneWidget);
    verify(() => harness.scanTipUsecase.execute()).called(1);
  });

  testWidgets('behind with scanning on offers Stop, not Start', (tester) async {
    await loadWith(
      tester,
      spWalletData(lastScannedHeight: 899990, chainTip: 900000),
    );

    expect(find.text('10 blocks behind'), findsOneWidget);
    expect(_label('Start scan'), findsNothing);

    await tester.tap(_label('Stop'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    verify(() => stopUsecase.execute()).called(1);
    expect(harness.autoScanRepo.isEnabledNow, isFalse);
    expect(_label('Start scan'), findsOneWidget);
  });

  testWidgets('behind with scanning off shows how far, and Start turns it on', (
    tester,
  ) async {
    await harness.autoScanUsecase.execute(isEnabled: false);
    await loadWith(
      tester,
      spWalletData(lastScannedHeight: 800000, chainTip: 900000),
    );

    expect(find.text('100000 blocks behind'), findsOneWidget);
    expect(find.text('~1 year 10 months'), findsOneWidget);
    expect(find.byType(Slider), findsNothing);

    expect(find.text('Scanning is off'), findsOneWidget);

    await tester.tap(_label('Start scan'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    // Resume: no start height (null) is forwarded.
    verify(() => scanUsecase.execute(startHeight: null)).called(1);
    expect(harness.autoScanRepo.isEnabledNow, isTrue);
  });

  testWidgets('caught up with auto scanning off says so and offers a scan', (
    tester,
  ) async {
    await harness.autoScanUsecase.execute(isEnabled: false);

    await loadWith(
      tester,
      spWalletData(lastScannedHeight: 900000, chainTip: 900000),
    );

    // One message carrying both facts, not a status line contradicting a
    // bare "Caught up" underneath it.
    expect(find.text('Synced. Scanning is off.'), findsOneWidget);
    expect(find.text('Scanning is on'), findsNothing);
    // Nothing else will scan, so the user needs the button back.
    expect(_label('Start scan'), findsOneWidget);
  });

  testWidgets('the auto scan status shows on every state, not just caught up', (
    tester,
  ) async {
    // Behind the tip, so this renders the resume view, which said nothing about
    // automatic scanning at all.
    await loadWith(
      tester,
      spWalletData(lastScannedHeight: 899990, chainTip: 900000),
    );

    expect(find.text('Scanning is on'), findsOneWidget);
  });

  testWidgets('caught up at the tip offers Stop, not Start', (tester) async {
    await loadWith(
      tester,
      spWalletData(lastScannedHeight: 900000, chainTip: 900000),
    );

    expect(find.text(_synced), findsOneWidget);
    expect(find.byType(Slider), findsNothing);
    // Nothing left to start: the action turns scanning off.
    expect(_label('Start scan'), findsNothing);
    expect(_label('Stop'), findsOneWidget);
    verifyNever(
      () => scanUsecase.execute(startHeight: any(named: 'startHeight')),
    );
  });

  testWidgets('shows total scan duration after a completed scan', (
    tester,
  ) async {
    await loadWith(
      tester,
      spWalletData(lastScannedHeight: 900000, chainTip: 900000),
    );

    await finishPass(tester);

    expect(find.text(_synced), findsOneWidget);
    expect(find.textContaining('Scanned in'), findsOneWidget);
  });

  testWidgets('scan summary can be dismissed using its semantics action', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    try {
      await loadWith(
        tester,
        spWalletData(lastScannedHeight: 900000, chainTip: 900000),
      );

      await finishPass(tester);

      final dismiss = find.bySemanticsLabel('Dismiss scan summary');
      expect(dismiss, findsOneWidget);
      final node = tester.getSemantics(dismiss);
      expect(
        node,
        isSemantics(
          isButton: true,
          hasEnabledState: true,
          isEnabled: true,
          hasTapAction: true,
        ),
      );
      tester.semantics.performAction(
        find.semantics.byLabel('Dismiss scan summary'),
        SemanticsAction.tap,
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Scanned in'), findsNothing);
      expect(find.text(_synced), findsOneWidget);
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('does not stop the scanner on dispose', (tester) async {
    await tester.pumpWidget(_buildPage(cubit));
    await tester.pump();

    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: Text('other'))),
    );
    await tester.pump();

    expect(find.text('other'), findsOneWidget);
    verifyNever(() => stopUsecase.execute());
  });
}

const _synced = 'Synced. New blocks are scanned while the app is open.';

/// Titles and buttons render their label in capitals; match the label itself.
Finder _label(String label) => find.byWidgetPredicate(
  (widget) =>
      (widget is BullButton && widget.label == label) ||
      (widget is BullTopBar && widget.title == label),
);
