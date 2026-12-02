import 'package:bull_ui/testing.dart';

import 'dart:async';

import 'package:silent/src/domain/silent_failure.dart';
import 'package:primitives/primitives.dart';
import 'package:silent/src/presentation/sp_cubit.dart';
import 'package:silent/src/ui/screens/sp_scan_screen.dart';
import 'package:silent/src/domain/entities/sp_notification.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../../sp_cubit_harness.dart';
import '../../sp_test_streams.dart';

import 'package:silent/localizations.dart';
import 'package:silent/src/domain/entities/sp_wallet_data.dart';

Widget _buildPage(SpCubit cubit) => MaterialApp(
  theme: ThemeData(extensions: testBullExtensions),
  localizationsDelegates: SilentLocalizations.localizationsDelegates,
  supportedLocales: SilentLocalizations.supportedLocales,
  home: BlocProvider<SpCubit>.value(value: cubit, child: const SpScanScreen()),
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

  Future<void> loadWith(WidgetTester tester, SpWalletData data) async {
    when(() => loadUsecase.execute())
        .thenAnswer((_) async => Ok<SpWalletData, SilentFailure>(data));
    await cubit.load();
    await tester.pumpWidget(_buildPage(cubit));
    await tester.pump();
  }

  testWidgets('renders scan page title', (tester) async {
    await tester.pumpWidget(_buildPage(cubit));
    expect(find.text('Scan'), findsOneWidget);
  });

  testWidgets('starting shows indeterminate progress and a working Stop', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final launch = Completer<Result<void, SilentFailure>>();
    when(() => scanUsecase.execute(startHeight: any(named: 'startHeight')))
        .thenAnswer((_) => launch.future);
    await loadWith(tester, spWalletData(lastScannedHeight: 5));
    final scanning = cubit.scan();
    await tester.pump();
    await tester.pump();

    final bar = tester.widget<LinearProgressIndicator>(
      find.byType(LinearProgressIndicator),
    );
    expect(bar.value, isNull);
    expect(find.text('Starting scan…'), findsOneWidget);
    final stop = find.semantics.byPredicate(
      (node) => node.label == 'Stop' && node.flagsCollection.isButton,
    );
    expect(
      stop.evaluate().single.getSemanticsData().hasAction(SemanticsAction.tap),
      isTrue,
    );

    // Stop during the launch is honoured once the launch returns.
    await tester.tap(find.text('Stop'));
    await tester.pump();
    expect(find.text('Stopping scan…'), findsOneWidget);
    verifyNever(() => stopUsecase.execute());
    launch.complete(const Ok(null));
    await scanning;
    verify(() => stopUsecase.execute()).called(1);
    semantics.dispose();
  });

  testWidgets('a lost server shows the scan retrying, with Stop', (
    tester,
  ) async {
    final controller = StreamController<SpNotification>.broadcast();
    addTearDown(controller.close);
    when(() => watchUsecase.execute()).thenAnswer((_) => controller.stream);
    await cubit.load();
    await tester.pumpWidget(_buildPage(cubit));

    controller.add(const SpScanStarted(1, 9));
    controller.add(const SpScanReceiveProgress(5, 9));
    controller.add(const SpScanFailed(SilentBackendUnreachable('io')));
    await tester.pump();
    await tester.pump();

    expect(find.text("Can't reach the server. Retrying…"), findsOneWidget);
    expect(find.text('5 / 9'), findsOneWidget);
    expect(find.text('Oops! Something went wrong'), findsNothing);
    expect(find.text('Retry'), findsNothing);
    expect(find.text('Stop'), findsOneWidget);
  });

  testWidgets('scan progress shows determinate bar and current/target', (
    tester,
  ) async {
    final controller = StreamController<SpNotification>.broadcast();
    addTearDown(controller.close);
    when(() => watchUsecase.execute()).thenAnswer((_) => controller.stream);

    await cubit.load();
    await tester.pumpWidget(_buildPage(cubit));

    // Two pumps per event: the first lets the broadcast stream deliver to the
    // cubit, the second rebuilds on the emitted state.
    controller.add(const SpScanStarted(1, 9));
    await tester.pump();
    await tester.pump();
    controller.add(const SpScanReceiveProgress(5, 9));
    await tester.pump();
    await tester.pump();

    expect(find.text('5 / 9'), findsOneWidget);
    // Inclusive range [1, 9]: block 5 is the 5th of 9, not the 4th of 8.
    expect(find.text('56%'), findsOneWidget);
    expect(find.text('Scan in progress'), findsOneWidget);
    expect(find.text('Checking for spent coins'), findsNothing);
    expect(find.textContaining('Elapsed'), findsOneWidget);
    final indicator = tester.widget<LinearProgressIndicator>(
      find.byType(LinearProgressIndicator),
    );
    expect(indicator.value, closeTo(5 / 9, 0.001));

    // The second pass restarts the bar, and says why.
    controller.add(const SpScanSpendProgress(3, 9, from: 1));
    await tester.pump();
    await tester.pump();
    expect(find.text('Scan in progress'), findsOneWidget);
    expect(find.text('Checking for spent coins'), findsOneWidget);
  });

  testWidgets('Stop button calls stopScan usecase once', (tester) async {
    final semantics = tester.ensureSemantics();
    final events = StreamController<SpNotification>.broadcast();
    addTearDown(events.close);
    when(() => watchUsecase.execute()).thenAnswer((_) => events.stream);
    await loadWith(tester, spWalletData());
    events.add(const SpScanStarted(1, 9));
    await tester.pump();
    await tester.pump();
    final stop = find.semantics.byPredicate(
      (node) => node.label == 'Stop' && node.flagsCollection.isButton,
    );
    expect(stop, findsOne);
    expect(
      stop.evaluate().single.getSemanticsData().hasAction(SemanticsAction.tap),
      isTrue,
    );

    await tester.tap(find.text('Stop'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    verify(() => stopUsecase.execute()).called(1);
    semantics.dispose();
  });

  testWidgets('never scanned with bounds shows the start-height chooser', (
    tester,
  ) async {
    await loadWith(
      tester,
      spWalletData(chainTip: 900000, minBirthdayHeight: 709632),
    );

    expect(find.byType(Slider), findsOneWidget);
    expect(find.text('Earliest'), findsOneWidget);
    expect(find.text('Start scan from 709632'), findsOneWidget);
  });

  testWidgets('tapping Start from chosen height scans from that height', (
    tester,
  ) async {
    await loadWith(
      tester,
      spWalletData(chainTip: 900000, minBirthdayHeight: 709632),
    );

    await tester.tap(find.text('Start scan from 709632'));
    await tester.pump();

    verify(() => scanUsecase.execute(startHeight: 709632)).called(1);
  });

  testWidgets('invalid text cannot silently scan from a different height', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await loadWith(
      tester,
      spWalletData(chainTip: 900000, minBirthdayHeight: 709632),
    );
    final input = find.byType(TextField);
    expect(
      tester.widget<TextField>(input).textInputAction,
      TextInputAction.done,
    );
    expect(
      find.semantics.byPredicate(
        (node) =>
            node.flagsCollection.isSlider &&
            node.label == 'Block height' &&
            node.value == '709632',
      ),
      findsOne,
    );
    await tester.ensureVisible(input);

    for (final invalid in ['', '709631', '900001', '9999999999999999999999']) {
      await tester.enterText(input, invalid);
      await tester.pump();
      expect(
        find.text('Enter a block height between 709632 and 900000.'),
        findsOneWidget,
      );
      expect(find.textContaining('Start scan from'), findsNothing);
      await tester.tap(find.text('Start scan'), warnIfMissed: false);
      await tester.pump();
      verifyNever(
        () => scanUsecase.execute(startHeight: any(named: 'startHeight')),
      );
    }

    await tester.ensureVisible(
      find.text('Enter a block height between 709632 and 900000.'),
    );
    await tester.pump();
    expect(
      find.semantics.byPredicate(
        (node) =>
            node.flagsCollection.isTextField && node.label == 'Block height',
      ),
      findsOne,
    );
    expect(
      find.semantics.byPredicate(
        (node) =>
            node.flagsCollection.isLiveRegion &&
            node.label == 'Enter a block height between 709632 and 900000.',
      ),
      findsOne,
    );
    final start = find.semantics.byPredicate(
      (node) => node.flagsCollection.isButton && node.label == 'Start scan',
    );
    expect(start, findsOne);
    expect(
      start.evaluate().single.getSemanticsData().hasAction(SemanticsAction.tap),
      isFalse,
    );
    semantics.dispose();

    await tester.ensureVisible(find.text('Earliest'));
    await tester.tap(find.text('Earliest'));
    await tester.pump();
    expect(tester.widget<TextField>(input).controller?.text, '709632');
    expect(find.text('Start scan from 709632'), findsOneWidget);

    await tester.ensureVisible(input);
    await tester.enterText(input, '900000');
    await tester.pump();
    expect(tester.widget<Slider>(find.byType(Slider)).value, 900000);
    expect(
      find.text('Enter a block height between 709632 and 900000.'),
      findsNothing,
    );
    await tester.tap(find.text('Start scan from 900000'));
    await tester.pump();
    verify(() => scanUsecase.execute(startHeight: 900000)).called(1);
  });

  testWidgets('the range error stays above Start while the keyboard is open', (
    tester,
  ) async {
    tester.view.viewInsets = FakeViewPadding(
      bottom: 300 * tester.view.devicePixelRatio,
    );
    addTearDown(tester.view.reset);
    await loadWith(
      tester,
      spWalletData(chainTip: 900000, minBirthdayHeight: 709632),
    );
    final input = find.byType(TextField);
    await tester.ensureVisible(input);
    await tester.enterText(input, '1');
    await tester.pump();

    final error = tester.getRect(
      find.text('Enter a block height between 709632 and 900000.'),
    );
    expect(
      error.bottom,
      lessThanOrEqualTo(tester.getRect(find.text('Start scan')).top),
    );
  });

  testWidgets('uses the scan server tip when the chain tip is unknown', (
    tester,
  ) async {
    when(() => harness.scanTipUsecase.execute())
        .thenAnswer((_) async => const Ok(900000));
    await loadWith(tester, spWalletData(minBirthdayHeight: 709656));
    await tester.pumpAndSettle();
    expect(find.text('Start scan from 709656'), findsOneWidget);
    verify(() => harness.scanTipUsecase.execute()).called(1);
  });

  testWidgets('offers to resume an interrupted first scan', (tester) async {
    await loadWith(tester, spWalletData(hasPendingScan: true));
    expect(find.text('Scan unfinished'), findsOneWidget);
    expect(find.byType(Slider), findsNothing);
    await tester.tap(find.text('Resume scan'));
    verify(() => scanUsecase.execute()).called(1);
    verifyNever(() => harness.scanTipUsecase.execute());
  });

  testWidgets('already scanned shows the next start read-only and resumes', (
    tester,
  ) async {
    await loadWith(
      tester,
      spWalletData(lastScannedHeight: 800000, chainTip: 900000),
    );

    expect(find.text('100000 blocks behind'), findsOneWidget);
    expect(find.text('~1 year 10 months'), findsOneWidget);
    expect(find.byType(Slider), findsNothing);

    await tester.tap(find.text('Start scan'));
    await tester.pump();

    // Resume: no start height (null) is forwarded.
    verify(() => scanUsecase.execute(startHeight: null)).called(1);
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
    expect(find.text('Synced, automatic scanning is off'), findsOneWidget);
    expect(find.text('Automatic scanning is on'), findsNothing);
    // Nothing else will scan, so the user needs the button back.
    expect(find.text('Start scan'), findsOneWidget);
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

    expect(find.text('Automatic scanning is on'), findsOneWidget);
  });

  testWidgets('caught up at the tip offers no scan action', (tester) async {
    await loadWith(
      tester,
      spWalletData(lastScannedHeight: 900000, chainTip: 900000),
    );

    expect(find.text('Auto scan enabled, synced'), findsOneWidget);
    expect(find.byType(Slider), findsNothing);
    // Nothing left to start by hand, so the button is gone.
    expect(find.text('Start scan'), findsNothing);
    verifyNever(
      () => scanUsecase.execute(startHeight: any(named: 'startHeight')),
    );
  });

  testWidgets('shows total scan duration after a completed scan', (
    tester,
  ) async {
    final controller = StreamController<SpNotification>.broadcast();
    addTearDown(controller.close);
    when(() => watchUsecase.execute()).thenAnswer((_) => controller.stream);
    when(() => loadUsecase.execute()).thenAnswer(
      (_) async => Ok<SpWalletData, SilentFailure>(
        spWalletData(lastScannedHeight: 900000, chainTip: 900000),
      ),
    );

    await cubit.load();
    await tester.pumpWidget(_buildPage(cubit));

    controller.add(const SpScanStarted(800000, 900000));
    await tester.pump();
    controller.add(const SpScanCompleted());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('Auto scan enabled, synced'), findsOneWidget);
    expect(find.textContaining('Scanned in'), findsOneWidget);
  });

  testWidgets('does not call stopScan on dispose', (tester) async {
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
