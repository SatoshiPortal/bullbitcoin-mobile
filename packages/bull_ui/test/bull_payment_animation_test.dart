import 'dart:io';
import 'dart:ui' as ui;

import 'package:bull_ui/generated/l10n/bull_ui_localizations_en.dart';
import 'package:bull_ui/generated/l10n/bull_ui_localizations_fr.dart';
import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/src/animations/payment_node_layout.dart'
    show layoutPayjoin, payjoinTraces;
import 'package:bull_ui/src/animations/payment_scenes.dart'
    show PaymentScenes, PaymentSceneText;
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart' show ByteData, FontLoader, TextSelection;
import 'package:flutter/widgets.dart'
    show CustomPaint, Size, TextScaler, TickerMode;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart'
    show
        Border,
        BoxDecoration,
        ColoredBox,
        Container,
        Locale,
        MaterialApp,
        MediaQueryData,
        Text;

BullSetupScene? setupDetails(BullPaymentNetwork network) => switch (network) {
  BullPaymentNetwork.appSetup => BullAppSetupScene(
    owners: const [
      BullSetupOwner(
        id: 'owner',
        label: 'Owner',
        state: BullSetupOwnerState.inFlight,
      ),
    ],
    phases: const [],
  ),
  BullPaymentNetwork.walletSetup => BullWalletSetupScene(
    accounts: const [
      BullSetupAccount(
        id: 'account',
        label: 'Account',
        accent: BullSetupAccent.orange,
        state: BullSetupAccountState.creating,
      ),
    ],
    backup: BullSetupBackupState.none,
    secretState: BullSetupSecretState.resolved,
    walletLabel: 'Wallet',
    backupLabel: 'Backup',
  ),
  _ => null,
};

/// The exchange network draws an order scene with one leg per step.
BullExchangeScene? exchangeDetails(BullPaymentNetwork network, int steps) =>
    network == BullPaymentNetwork.exchange
    ? BullExchangeScene(
        kind: BullExchangeKind.sell,
        wallet: BullExchangeWallet.bitcoin,
        legs: [
          for (var i = 0; i < steps; i++)
            i == 0
                ? BullExchangeLeg.payin
                : i == steps - 1
                ? BullExchangeLeg.payout
                : BullExchangeLeg.seal,
        ],
      )
    : null;

void main() {
  const paymentPalette = PaymentAnimationPalette.standard;
  const payjoinSteps = ['Requested', 'Proposed', 'Broadcasted', 'Confirmed'];

  TestRecordingCanvas paintPayjoin(
    BullPaymentPhase phase, {
    int? skippedAt,
    int? failedAt,
    int completed = 2,
    bool incoming = false,
  }) {
    final canvas = TestRecordingCanvas();
    PaymentScenes().paint(
      canvas,
      const Size(336, 696),
      network: BullPaymentNetwork.payjoin,
      direction: incoming
          ? BullPaymentDirection.incoming
          : BullPaymentDirection.outgoing,
      phase: phase,
      elapsed: 1,
      time: 1,
      roll: 0,
      springRoll: 0,
      palette: paymentPalette,
      stepCount: payjoinSteps.length,
      completed: completed,
      skippedAt: skippedAt,
      failedAt: failedAt,
      currentState: BullPaymentStepState.broadcast,
    );
    return canvas;
  }

  Iterable<(ui.Rect, ui.Paint)> rectangles(TestRecordingCanvas canvas) sync* {
    for (final record in canvas.invocations) {
      final call = record.invocation;
      if (call.memberName != #drawRect) continue;
      if (call.positionalArguments case [
        final ui.Rect box,
        final ui.Paint paint,
      ]) {
        yield (box, paint);
      }
    }
  }

  int nodeFill(TestRecordingCanvas canvas, ui.Offset center) =>
      rectangles(canvas)
          .singleWhere(
            (entry) =>
                entry.$1.center == center &&
                entry.$1.width == 12 &&
                entry.$2.style == ui.PaintingStyle.fill,
          )
          .$2
          .color
          .toARGB32();

  Iterable<int> colors(TestRecordingCanvas canvas) => canvas.invocations.expand(
    (record) => record.invocation.positionalArguments.whereType<ui.Paint>().map(
      (paint) => paint.color.toARGB32() | 0xff000000,
    ),
  );

  for (final phase in [BullPaymentPhase.sending, BullPaymentPhase.success]) {
    test('the skipped Payjoin proposal leaves only an unlit receiver trace '
        'in ${phase.name}', () {
      final traces = payjoinTraces(incoming: false);
      int strokesFrom(TestRecordingCanvas canvas, ui.Offset start) =>
          canvas.invocations.where((record) {
            final invocation = record.invocation;
            if (invocation.memberName != #drawPath) return false;
            final path = invocation.positionalArguments.first as ui.Path;
            final metric = path.computeMetrics().firstOrNull;
            final origin = metric?.getTangentForOffset(0)?.position;
            return origin != null && (origin - start).distance < .01;
          }).length;

      // The base stroke stays visible; the second stroke lights the input.
      final fallback = paintPayjoin(phase, skippedAt: 1);
      expect(strokesFrom(paintPayjoin(phase), traces.receiver.first), 2);
      expect(strokesFrom(fallback, traces.sender.first), 2);
      expect(strokesFrom(fallback, traces.receiver.first), 1);
    });
  }

  group('Payjoin fallback drawing', () {
    final output = payjoinTraces(incoming: false).output;
    final span = output.last - output.first;
    final broadcast = output.first + span * .25;
    final confirmation = output.first + span * .75;
    for (final phase in [BullPaymentPhase.sending, BullPaymentPhase.success]) {
      test('the broadcast node is white, never orange, in ${phase.name}', () {
        final fill = nodeFill(paintPayjoin(phase, skippedAt: 1), broadcast);
        expect(
          fill & 0xffffff,
          paymentPalette.foreground.toARGB32() & 0xffffff,
        );
      });
      test('the broadcast node only pulses while pending in ${phase.name}', () {
        final canvas = paintPayjoin(phase, skippedAt: 1);
        final rings = rectangles(canvas).where(
          (entry) =>
              entry.$1.center == broadcast &&
              entry.$1.width > 12 &&
              entry.$2.style == ui.PaintingStyle.stroke,
        );
        expect(rings, hasLength(phase == BullPaymentPhase.sending ? 1 : 0));
      });
      test(
        'a skipped receive proposal keeps its normal nodes in ${phase.name}',
        () {
          final layout = layoutPayjoin(
            count: 4,
            incoming: true,
            labels: const [],
          );
          final canvas = paintPayjoin(phase, skippedAt: 1, incoming: true);
          final confirmed = phase == BullPaymentPhase.success;
          expect(
            nodeFill(canvas, layout.nodes[1]),
            paymentPalette.background.toARGB32(),
          );
          expect(
            nodeFill(canvas, layout.nodes[2]) & 0xffffff,
            paymentPalette.foreground.toARGB32() & 0xffffff,
          );
          expect(
            nodeFill(canvas, layout.nodes[3]),
            (confirmed ? paymentPalette.foreground : paymentPalette.background)
                .toARGB32(),
          );
        },
      );
    }
    test('the confirmation node is solid white, not green', () {
      expect(
        nodeFill(
          paintPayjoin(BullPaymentPhase.success, skippedAt: 1),
          confirmation,
        ),
        paymentPalette.foreground.toARGB32(),
      );
    });
    test('a confirmed Payjoin without a skip has no orange', () {
      expect(
        colors(paintPayjoin(BullPaymentPhase.success)),
        isNot(contains(paymentPalette.broadcast.toARGB32())),
      );
    });
    test('a failed proposal uses red, not orange', () {
      final canvas = paintPayjoin(
        BullPaymentPhase.failed,
        completed: 1,
        failedAt: 1,
      );
      expect(colors(canvas), contains(paymentPalette.failure.toARGB32()));
      expect(
        colors(canvas),
        isNot(contains(paymentPalette.broadcast.toARGB32())),
      );
    });
  });

  test('success treatment is high contrast on the payment background', () {
    const palette = PaymentAnimationPalette.standard;
    final foreground = palette.success.computeLuminance();
    final background = palette.background.computeLuminance();
    expect((foreground + .05) / (background + .05), greaterThan(4.5));
  });

  for (final appTheme in AppThemeType.values) {
    for (final highContrast in [false, true]) {
      testWidgets(
        '$appTheme success displays the proven localized milestone, high contrast $highContrast',
        (tester) async {
          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.themeData(appTheme),
              localizationsDelegates: const [bullUiLocalizationsDelegate],
              home: MediaQuery(
                data: MediaQueryData(
                  disableAnimations: true,
                  highContrast: highContrast,
                ),
                child: BullPaymentTransition(
                  network: BullPaymentNetwork.bitcoin,
                  phase: BullPaymentPhase.success,
                  progress: BullPaymentProgress(
                    steps: const ['Signée', 'Diffusée'],
                    completed: 2,
                  ),
                  status: 'En attente de confirmation',
                  onDone: () {},
                ),
              ),
            ),
          );
          expect(find.text('DIFFUSÉE'), findsOneWidget);
          expect(find.text('En attente de confirmation'), findsOneWidget);
          final headline = tester.widget<Text>(find.text('DIFFUSÉE'));
          expect(
            headline.style?.color,
            PaymentAnimationPalette.standard.success,
          );
        },
      );
    }
  }

  testWidgets('refunded state does not use success treatment', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.themeData(AppThemeType.dark),
        localizationsDelegates: const [bullUiLocalizationsDelegate],
        home: MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: BullPaymentTransition(
            network: BullPaymentNetwork.boltz,
            phase: BullPaymentPhase.failed,
            progress: BullPaymentProgress(
              steps: const ['Locked', 'Completed'],
              completed: 1,
              failedAt: 1,
              refund: BullPaymentRefund.done,
            ),
            status: 'Refunded',
            onDone: () {},
          ),
        ),
      ),
    );
    final headline = tester.widget<Text>(find.text('REFUNDED'));
    expect(
      headline.style?.color,
      isNot(PaymentAnimationPalette.standard.success),
    );
  });

  for (final network in BullPaymentNetwork.values) {
    for (final phase in BullPaymentPhase.values) {
      testWidgets('$network $phase paints a static reduced-motion pose', (
        tester,
      ) async {
        var done = 0;
        var impacts = 0;
        await tester.pumpWidget(
          MaterialApp(
            home: MediaQuery(
              data: const MediaQueryData(disableAnimations: true),
              child: BullPaymentAnimation(
                network: network,
                progress: network.isSetup
                    ? BullPaymentProgress(
                        steps: const ['Setup'],
                        completed: 0,
                        setup: setupDetails(network),
                      )
                    : network == BullPaymentNetwork.exchange
                    ? BullPaymentProgress(
                        steps: const ['Order'],
                        completed: 0,
                        exchange: exchangeDetails(network, 1),
                      )
                    : null,
                phase: phase,
                onDone: () => done++,
                onImpact: () => impacts++,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final terminal =
            phase == BullPaymentPhase.success ||
            phase == BullPaymentPhase.failed;
        expect(done, terminal ? 1 : 0);
        expect(impacts, 0);
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('bottom shows the owner supplied control under the rail', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.themeData(AppThemeType.dark),
        home: MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: BullPaymentTransition(
            network: BullPaymentNetwork.lightning,
            phase: BullPaymentPhase.sending,
            status: 'Payment pending',
            bottom: const Text('Status | Details'),
            onDone: () {},
          ),
        ),
      ),
    );
    expect(find.text('Status | Details'), findsOneWidget);
    expect(find.text('View details'), findsNothing);
    expect(find.text('View status'), findsNothing);
  });

  testWidgets(
    'short viewports keep text scaling and the owner action reachable',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 320));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final semantics = tester.ensureSemantics();
      var retries = 0;
      var back = 0;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.themeData(AppThemeType.dark),
          localizationsDelegates: bullUiLocalizationsDelegates,
          home: MediaQuery(
            data: const MediaQueryData(
              disableAnimations: true,
              textScaler: TextScaler.linear(2),
            ),
            child: BullPaymentTransition(
              network: BullPaymentNetwork.payjoin,
              phase: BullPaymentPhase.failed,
              status:
                  'The original transaction is still available to broadcast',
              progress: BullPaymentProgress(
                steps: const ['Requested', 'Proposed', 'Broadcasted'],
                completed: 1,
                failedAt: 1,
              ),
              onBack: () => back++,
              onDone: () {},
              bottom: BullButton.secondary(
                label: 'Retry original',
                onPressed: () => retries++,
              ),
            ),
          ),
        ),
      );
      final headline = find.text(
        'THE ORIGINAL TRANSACTION IS STILL AVAILABLE TO BROADCAST',
      );
      expect(MediaQuery.textScalerOf(tester.element(headline)).scale(10), 20);
      final backButton = find.byTooltip('Back');
      expect(tester.getSize(backButton).shortestSide, greaterThanOrEqualTo(48));
      expect(
        tester.getRect(find.byType(BullPaymentAnimation)).bottom,
        lessThan(tester.getRect(find.byType(BullPaymentStepRail)).top),
      );
      await tester.ensureVisible(find.text('Retry original'));
      await tester.pump();
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await tester.tap(find.bySemanticsLabel('Retry original'));
      expect(retries, 1);
      await tester.tap(backButton);
      expect(back, 1);
      expect(tester.takeException(), isNull);
      semantics.dispose();
    },
  );

  testWidgets('fast completion keeps the intro then plays one terminal phase', (
    tester,
  ) async {
    var done = 0;
    Widget screen(BullPaymentPhase phase) => MaterialApp(
      theme: AppTheme.themeData(AppThemeType.dark),
      home: BullPaymentTransition(
        network: BullPaymentNetwork.bitcoin,
        phase: phase,
        status: phase == BullPaymentPhase.sending ? 'Sending' : 'Sent',
        onDone: () => done++,
      ),
    );

    await tester.pumpWidget(screen(BullPaymentPhase.sending));
    await tester.pump();
    await tester.pumpWidget(screen(BullPaymentPhase.success));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('SENDING'), findsOneWidget);
    expect(done, 0);
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.text('SENT'), findsOneWidget);
    for (var frame = 0; frame < 50; frame++) {
      await tester.pump(const Duration(milliseconds: 40));
    }
    expect(done, 1);
    await tester.pump(const Duration(seconds: 2));
    expect(done, 1);
  });

  testWidgets('an inactive scene cannot finish in the background', (
    tester,
  ) async {
    var done = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: BullPaymentAnimation(
          network: BullPaymentNetwork.ark,
          phase: BullPaymentPhase.success,
          onDone: () => done++,
        ),
      ),
    );
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump(const Duration(seconds: 3));
    expect(done, 0);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    expect(done, 1);
  });

  for (final network in [
    BullPaymentNetwork.appSetup,
    BullPaymentNetwork.walletSetup,
  ]) {
    testWidgets(
      '${network.name} resumes its finale after background and offstage pauses',
      (tester) async {
        var calls = 0;
        var impacts = 0;
        Widget scene({required bool visible, bool reduced = false}) =>
            MaterialApp(
              home: TickerMode(
                enabled: visible,
                child: MediaQuery(
                  data: MediaQueryData(disableAnimations: reduced),
                  child: BullPaymentAnimation(
                    network: network,
                    phase: BullPaymentPhase.success,
                    progress: BullPaymentProgress(
                      steps: const ['Ready'],
                      completed: 1,
                      setup: setupDetails(network),
                    ),
                    onImpact: () => impacts++,
                    onDone: () => calls++,
                  ),
                ),
              ),
            );
        await tester.pumpWidget(scene(visible: true));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        expect(tester.binding.transientCallbackCount, 0);
        await tester.pump(const Duration(seconds: 2));
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 99));
        expect(impacts, 0);
        await tester.pump(const Duration(milliseconds: 1));
        expect(impacts, 1);
        await tester.pump(const Duration(milliseconds: 200));
        await tester.pumpWidget(scene(visible: false));
        expect(tester.binding.transientCallbackCount, 0);
        await tester.pump(const Duration(seconds: 2));
        expect(calls, 0);
        await tester.pumpWidget(scene(visible: true));
        await tester.pump();
        // 600 ms of foreground time has already elapsed.
        final remaining = network == BullPaymentNetwork.appSetup ? 1985 : 300;
        await tester.pump(Duration(milliseconds: remaining - 1));
        expect(calls, 0);
        await tester.pump(const Duration(milliseconds: 1));
        expect(calls, 1);
        expect(tester.binding.transientCallbackCount, 0);
        await tester.pumpWidget(scene(visible: true, reduced: true));
        expect(calls, 1);
        expect(impacts, 1);
      },
    );

    testWidgets(
      '${network.name} reduced success notifies after its first frame',
      (tester) async {
        var calls = 0;
        await tester.pumpWidget(
          MaterialApp(
            home: MediaQuery(
              data: const MediaQueryData(disableAnimations: true),
              child: BullPaymentAnimation(
                network: network,
                phase: BullPaymentPhase.success,
                progress: BullPaymentProgress(
                  steps: const ['Ready'],
                  completed: 1,
                  setup: setupDetails(network),
                ),
                onDone: () => calls++,
              ),
            ),
          ),
        );
        expect(calls, 1);
        await tester.pump(const Duration(seconds: 1));
        expect(calls, 1);
        expect(tester.binding.transientCallbackCount, 0);
      },
    );
  }

  const steps = ['Lockup sent', 'Boltz locked', 'Claimed'];
  Widget host(
    Widget child, {
    Locale locale = const Locale('en'),
    AppThemeType theme = AppThemeType.dark,
    TextScaler textScaler = TextScaler.noScaling,
  }) => MaterialApp(
    locale: locale,
    theme: AppTheme.themeData(theme),
    localizationsDelegates: bullUiLocalizationsDelegates,
    supportedLocales: const [Locale('en'), Locale('fr'), Locale('es')],
    home: MediaQuery(
      data: MediaQueryData(disableAnimations: true, textScaler: textScaler),
      child: child,
    ),
  );
  BullPaymentTransition transition({
    BullPaymentNetwork network = BullPaymentNetwork.boltz,
    BullPaymentPhase phase = BullPaymentPhase.sending,
    BullPaymentDirection direction = BullPaymentDirection.outgoing,
    BullPaymentProgress? progress,
    String? statusTag,
    String status = 'Sending',
    VoidCallback? onDone,
  }) => BullPaymentTransition(
    statusTag: statusTag,
    network: network,
    phase: phase,
    direction: direction,
    progress: progress,
    status: status,
    onDone: onDone ?? () {},
  );

  const labels = [
    'Lockup sent',
    'Boltz locked',
    'Claim broadcast',
    'Completed',
  ];
  for (final network in BullPaymentNetwork.values) {
    for (final direction in BullPaymentDirection.values) {
      for (final phase in BullPaymentPhase.values) {
        for (final nodes in [2, 3, 4]) {
          for (final completed in {0, nodes - 1, nodes}) {
            testWidgets(
              '$network $direction $phase $completed/$nodes nodes paints',
              (tester) async {
                await tester.pumpWidget(
                  host(
                    transition(
                      network: network,
                      direction: direction,
                      phase: phase,
                      statusTag: 'PAID',
                      progress: BullPaymentProgress(
                        steps: labels.take(nodes).toList(),
                        setup: setupDetails(network),
                        exchange: exchangeDetails(network, nodes),
                        completed: completed,
                        failedAt: phase == BullPaymentPhase.failed
                            ? completed.clamp(0, nodes - 1)
                            : null,
                        refund: phase == BullPaymentPhase.failed
                            ? BullPaymentRefund.available
                            : null,
                      ),
                    ),
                  ),
                );
                await tester.pumpAndSettle();
                expect(tester.takeException(), isNull);
              },
            );
          }
        }
      }
    }
  }

  for (final network in BullPaymentNetwork.values) {
    for (final direction in BullPaymentDirection.values) {
      for (final nodes in [2, 3, 4]) {
        testWidgets('$network $direction skips node 1 of $nodes', (
          tester,
        ) async {
          await tester.pumpWidget(
            host(
              transition(
                network: network,
                direction: direction,
                progress: BullPaymentProgress(
                  steps: labels.take(nodes).toList(),
                  setup: setupDetails(network),
                  exchange: exchangeDetails(network, nodes),
                  completed: 1,
                  skippedAt: 1,
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        });
      }
    }
  }

  for (final fraction in <double?>[null, 0, .4, 1]) {
    for (final phase in BullPaymentPhase.values) {
      for (final completed in [0, 1, 2, 3, 4]) {
        testWidgets('ark exit fraction $fraction $phase $completed/4 paints', (
          tester,
        ) async {
          await tester.pumpWidget(
            host(
              transition(
                network: BullPaymentNetwork.arkExit,
                phase: phase,
                progress: BullPaymentProgress(
                  steps: const [
                    'Exit started',
                    'Unrolling',
                    'Exit delay',
                    'Claim',
                  ],
                  completed: completed,
                  failedAt: phase == BullPaymentPhase.failed
                      ? completed.clamp(0, 3)
                      : null,
                  currentFraction: completed < 4 ? fraction : null,
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        });
      }
    }
  }

  test('currentFraction takes part in equality and is bounded', () {
    BullPaymentProgress make(double? f) =>
        BullPaymentProgress(steps: steps, completed: 1, currentFraction: f);
    expect(make(.5), make(.5));
    expect(make(.5), isNot(make(null)));
    expect(make(.5).hashCode, make(.5).hashCode);
    expect(() => make(1.5), throwsA(isA<AssertionError>()));
  });

  test('a caller descriptor overrides the network descriptor', () {
    PaymentSceneText resolve(String? descriptor) => PaymentSceneText.resolve(
      BullUiLocalizationsEn(),
      network: BullPaymentNetwork.lightning,
      phase: BullPaymentPhase.sending,
      direction: BullPaymentDirection.outgoing,
      descriptor: descriptor,
    );
    expect(resolve('EXCHANGE // ORDER').descriptor, 'EXCHANGE // ORDER');
    expect(resolve(null).descriptor, 'LIGHTNING // INVOICE');
    expect(resolve('').descriptor, 'LIGHTNING // INVOICE');
  });

  testWidgets('the transition forwards a descriptor override', (tester) async {
    await tester.pumpWidget(
      host(
        BullPaymentTransition(
          network: BullPaymentNetwork.lightning,
          phase: BullPaymentPhase.sending,
          descriptor: 'EXCHANGE // ORDER',
          status: 'Sending',
          onDone: () {},
        ),
      ),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
    final animation = tester.widget<BullPaymentAnimation>(
      find.byType(BullPaymentAnimation),
    );
    expect(animation.descriptor, 'EXCHANGE // ORDER');
    expect(find.text('EXCHANGE'), findsOneWidget);
  });

  Finder chipFrame(Finder chip) => find.ancestor(
    of: chip,
    matching: find.byWidgetPredicate(
      (widget) => widget is Container && widget.decoration is BoxDecoration,
    ),
  );

  for (final (fallbackLabel, chipText, theme) in [
    (null, 'PAYJOIN', AppThemeType.dark),
    for (final theme in AppThemeType.values)
      ('Without Payjoin', 'WITHOUT PAYJOIN', theme),
  ]) {
    testWidgets(
      'a confirmed Payjoin transition displays $chipText in ${theme.name}',
      (tester) async {
        await tester.pumpWidget(
          host(
            BullPaymentTransition(
              network: BullPaymentNetwork.payjoin,
              phase: BullPaymentPhase.success,
              fallbackChipLabel: fallbackLabel,
              status: 'Confirmed',
              onDone: () {},
            ),
            theme: theme,
          ),
        );
        const palette = PaymentAnimationPalette.standard;
        final chip = find.text(chipText);
        expect(chip, findsOneWidget);
        expect(
          tester.widget<Text>(chip).style?.color,
          fallbackLabel == null ? palette.foreground : palette.broadcast,
        );
        final frame = chipFrame(chip);
        final dot = find.descendant(
          of: frame,
          matching: find.byType(ColoredBox),
        );
        expect(
          tester.widget<ColoredBox>(dot).color,
          fallbackLabel == null ? palette.payjoin : palette.broadcast,
        );
        final decoration = tester.widget<Container>(frame).decoration;
        expect(
          (decoration as BoxDecoration).border,
          Border.all(color: palette.gray),
        );
        final animation = tester.widget<BullPaymentAnimation>(
          find.byType(BullPaymentAnimation),
        );
        expect(animation.descriptor, isNull);
      },
    );
  }

  for (final descriptor in ['Order pending', ' // ORDER', 'EXCHANGE // ']) {
    testWidgets('descriptor "$descriptor" does not replace the network chip', (
      tester,
    ) async {
      await tester.pumpWidget(
        host(
          BullPaymentTransition(
            network: BullPaymentNetwork.lightning,
            phase: BullPaymentPhase.sending,
            descriptor: descriptor,
            status: 'Sending',
            onDone: () {},
          ),
        ),
      );
      expect(find.text('LIGHTNING'), findsOneWidget);
      expect(find.text('ORDER PENDING'), findsNothing);
      expect(find.text('EXCHANGE'), findsNothing);
    });
  }

  for (final network in [
    BullPaymentNetwork.appSetup,
    BullPaymentNetwork.walletSetup,
  ]) {
    test('$network does not expose technical setup corner text', () {
      String tag(
        BullPaymentPhase phase, {
        String? observed,
        List<String> steps = const [],
      }) => PaymentSceneText.resolve(
        BullUiLocalizationsFr(),
        network: network,
        phase: phase,
        direction: BullPaymentDirection.outgoing,
        statusTag: observed,
        steps: steps,
      ).tag;
      for (final phase in BullPaymentPhase.values) {
        expect(tag(phase, observed: 'STOCKAGE 7/15'), isEmpty);
      }
    });
  }

  test('an Ark exit is never labelled sent or sending', () {
    PaymentSceneText resolve(BullPaymentPhase phase) =>
        PaymentSceneText.resolve(
          BullUiLocalizationsEn(),
          network: BullPaymentNetwork.arkExit,
          phase: phase,
          direction: BullPaymentDirection.outgoing,
        );
    expect(resolve(BullPaymentPhase.sending).tag, 'EXITING');
    expect(resolve(BullPaymentPhase.success).tag, 'EXITED');
    expect(resolve(BullPaymentPhase.failed).tag, 'FAILED');
  });

  testWidgets('a refundable swap stays in progress and shows no result', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    var done = 0;
    await tester.pumpWidget(
      host(
        BullPaymentTransition(
          network: BullPaymentNetwork.boltz,
          phase: BullPaymentPhase.sending,
          progress: BullPaymentProgress(
            steps: const ['Lockup sent', 'Boltz locked', 'Claimed'],
            completed: 1,
            failedAt: 1,
            refund: BullPaymentRefund.available,
          ),
          status: 'Refund available',
          onDone: () => done++,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(
      find.bySemanticsLabel('Stopped before step 2 of 3 · Boltz locked'),
      findsOneWidget,
    );
    expect(done, 0);
    semantics.dispose();
  });

  testWidgets('a refunded swap plays one terminal result', (tester) async {
    var done = 0;
    await tester.pumpWidget(
      host(
        BullPaymentTransition(
          network: BullPaymentNetwork.boltz,
          phase: BullPaymentPhase.failed,
          progress: BullPaymentProgress(
            steps: const ['Lockup sent', 'Boltz locked', 'Claimed'],
            completed: 1,
            failedAt: 1,
            refund: BullPaymentRefund.done,
          ),
          status: 'Refunded',
          onDone: () => done++,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(done, 1);
  });

  test('the Ark exit descriptor is localized', () {
    expect(
      PaymentSceneText.resolve(
        BullUiLocalizationsEn(),
        network: BullPaymentNetwork.arkExit,
        phase: BullPaymentPhase.sending,
        direction: BullPaymentDirection.outgoing,
      ).descriptor,
      'ARK // UNILATERAL EXIT',
    );
    expect(
      PaymentSceneText.resolve(
        BullUiLocalizationsFr(),
        network: BullPaymentNetwork.arkExit,
        phase: BullPaymentPhase.sending,
        direction: BullPaymentDirection.outgoing,
      ).descriptor,
      'ARK // SORTIE UNILATÉRALE',
    );
  });

  test('skippedAt and refund take part in equality', () {
    BullPaymentProgress make({int? skippedAt, BullPaymentRefund? refund}) =>
        BullPaymentProgress(
          steps: steps,
          completed: 1,
          skippedAt: skippedAt,
          refund: refund,
        );
    expect(make(skippedAt: 1), make(skippedAt: 1));
    expect(make(skippedAt: 1), isNot(make()));
    expect(make(skippedAt: 1).hashCode, make(skippedAt: 1).hashCode);
    expect(make(refund: BullPaymentRefund.done), isNot(make()));
  });

  group('scene text', () {
    PaymentSceneText resolve(
      BullPaymentPhase phase,
      BullPaymentDirection direction, {
      String? tag,
      BullPaymentNetwork network = BullPaymentNetwork.bitcoin,
    }) => PaymentSceneText.resolve(
      BullUiLocalizationsEn(),
      network: network,
      phase: phase,
      direction: direction,
      statusTag: tag,
    );

    test('an incoming payment is never labelled as sending', () {
      expect(
        resolve(BullPaymentPhase.sending, BullPaymentDirection.incoming).tag,
        'RECEIVING',
      );
      expect(
        resolve(BullPaymentPhase.success, BullPaymentDirection.incoming).tag,
        'RECEIVED',
      );
      expect(
        resolve(BullPaymentPhase.sending, BullPaymentDirection.outgoing).tag,
        'SENDING',
      );
      expect(
        resolve(BullPaymentPhase.success, BullPaymentDirection.outgoing).tag,
        'SENT',
      );
      for (final phase in BullPaymentPhase.values) {
        expect(
          resolve(phase, BullPaymentDirection.incoming).tag,
          isNot('SENDING'),
        );
      }
    });

    test('the caller status tag wins over the fallback', () {
      expect(
        resolve(
          BullPaymentPhase.sending,
          BullPaymentDirection.incoming,
          tag: 'CLAIMABLE',
        ).tag,
        'CLAIMABLE',
      );
      expect(
        resolve(
          BullPaymentPhase.sending,
          BullPaymentDirection.incoming,
          tag: '',
        ).tag,
        'RECEIVING',
      );
    });

    test('descriptors name the network and the Payjoin BIP', () {
      expect(
        resolve(
          BullPaymentPhase.sending,
          BullPaymentDirection.outgoing,
          network: BullPaymentNetwork.payjoin,
        ).descriptor,
        'PAYJOIN // BIP 77',
      );
      expect(
        resolve(
          BullPaymentPhase.sending,
          BullPaymentDirection.outgoing,
        ).descriptor,
        'BITCOIN // ON-CHAIN',
      );
      expect(
        PaymentSceneText.resolve(
          BullUiLocalizationsFr(),
          network: BullPaymentNetwork.lightning,
          phase: BullPaymentPhase.sending,
          direction: BullPaymentDirection.incoming,
        ).tag,
        'RÉCEPTION',
      );
    });
  });

  testWidgets('rail names the current step and the steps left', (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      host(
        transition(progress: BullPaymentProgress(steps: steps, completed: 1)),
      ),
    );
    expect(find.text('Step 2 of 3 · Boltz locked'), findsNothing);
    expect(find.text('1 step left'), findsNothing);
    expect(
      find.bySemanticsLabel('Step 2 of 3 · Boltz locked. 1 step left'),
      findsOneWidget,
    );
    final node = tester.getSemantics(
      find.bySemanticsLabel('Step 2 of 3 · Boltz locked. 1 step left'),
    );
    expect(node.flagsCollection.isLiveRegion, isTrue);
    semantics.dispose();
  });

  testWidgets('rail announces one step left in the plural form', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      host(
        transition(progress: BullPaymentProgress(steps: steps, completed: 2)),
      ),
    );
    expect(
      find.bySemanticsLabel('Step 3 of 3 · Claimed. 1 step left'),
      findsOneWidget,
    );
    semantics.dispose();
  });

  testWidgets('rail is localized', (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      host(
        transition(progress: BullPaymentProgress(steps: steps, completed: 2)),
        locale: const Locale('fr'),
      ),
    );
    expect(
      find.bySemanticsLabel('Étape 3 sur 3 · Claimed. 1 étape restante'),
      findsOneWidget,
    );
    semantics.dispose();
  });

  testWidgets('rail reports the failed step without a remaining count', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      host(
        transition(
          phase: BullPaymentPhase.failed,
          progress: BullPaymentProgress(
            steps: steps,
            completed: 1,
            failedAt: 1,
          ),
        ),
      ),
    );
    expect(
      find.bySemanticsLabel('Stopped before step 2 of 3 · Boltz locked'),
      findsOneWidget,
    );
    expect(find.bySemanticsLabel(RegExp('left')), findsNothing);
    semantics.dispose();
  });

  for (final refund in [null, ...BullPaymentRefund.values]) {
    testWidgets('rail distinguishes a $refund refund from a loss', (
      tester,
    ) async {
      await tester.pumpWidget(
        host(
          transition(
            phase: refund == BullPaymentRefund.available
                ? BullPaymentPhase.sending
                : BullPaymentPhase.failed,
            progress: BullPaymentProgress(
              steps: steps,
              completed: 1,
              failedAt: 1,
              refund: refund,
            ),
          ),
        ),
      );
      final red = find.byWidgetPredicate(
        (widget) =>
            widget is Container &&
            widget.color == PaymentAnimationPalette.standard.failure,
      );
      expect(find.byType(BullPaymentStepRail), findsOneWidget);
      expect(red, refund == null ? findsOneWidget : findsNothing);
      if (refund != null) {
        const palette = PaymentAnimationPalette.standard;
        final color = refund == BullPaymentRefund.available
            ? palette.gray
            : palette.foreground;
        expect(
          find.descendant(
            of: find.byType(BullPaymentStepRail),
            matching: find.byWidgetPredicate(
              (widget) => widget is Container && widget.color == color,
            ),
          ),
          findsOneWidget,
        );
      }
    });
  }

  for (final (locale, direction, labels, index, announcement) in [
    (
      const Locale('en'),
      BullPaymentDirection.outgoing,
      ['Signing', 'Broadcasted', 'Confirmed'],
      1,
      'Step 2 of 3 · Broadcasted. 1 step left',
    ),
    (
      const Locale('fr'),
      BullPaymentDirection.incoming,
      ['Paiement détecté', 'Confirmé'],
      0,
      'Étape 1 sur 2 · Paiement détecté. 1 étape restante',
    ),
  ]) {
    testWidgets('the $locale $direction rail announces the observed step', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      try {
        final progress = BullPaymentProgress(
          steps: labels,
          completed: index,
          sentStep: index,
          currentState: BullPaymentStepState.broadcast,
        );
        await tester.pumpWidget(
          host(
            transition(
              network: BullPaymentNetwork.bitcoin,
              direction: direction,
              progress: progress,
            ),
            locale: locale,
          ),
        );
        const palette = PaymentAnimationPalette.standard;
        expect(
          find.descendant(
            of: find.byType(BullPaymentStepRail),
            matching: find.byWidgetPredicate(
              (widget) =>
                  widget is Container && widget.color == palette.success,
            ),
          ),
          findsNWidgets(index + 1),
        );
        expect(find.bySemanticsLabel(announcement), findsOneWidget);
        expect(progress.completed, index);
      } finally {
        semantics.dispose();
      }
    });
  }

  testWidgets('a transition without progress shows no rail', (tester) async {
    await tester.pumpWidget(host(transition()));
    expect(find.textContaining('Step '), findsNothing);
    // The transition no longer offers a skip detour: the Status | Details
    // switch lives in [bottom], owned by the caller.
    expect(find.text('View details'), findsNothing);
    expect(find.text('View status'), findsNothing);
  });

  group('Payjoin fallback rail', () {
    final rail = find.byType(BullPaymentStepRail);
    final segments = find.descendant(
      of: rail,
      matching: find.byType(Container),
    );
    for (final phase in [BullPaymentPhase.sending, BullPaymentPhase.success]) {
      for (final direction in BullPaymentDirection.values) {
        testWidgets('the skipped ${direction.name} proposal is orange in '
            '${phase.name}', (tester) async {
          await tester.pumpWidget(
            host(
              transition(
                network: BullPaymentNetwork.payjoin,
                direction: direction,
                phase: phase,
                progress: BullPaymentProgress(
                  steps: payjoinSteps,
                  completed: 2,
                  skippedAt: 1,
                  currentState: BullPaymentStepState.broadcast,
                ),
              ),
            ),
          );

          expect(segments, findsNWidgets(4));
          final proposal = segments.at(1);
          expect(
            tester.widget<Container>(proposal).color,
            paymentPalette.broadcast,
          );
          expect(tester.getSize(proposal).height, 4);
          expect(tester.getSize(segments.first).height, 6);
        });
      }
    }
    testWidgets('a confirmed Payjoin without a skip has four green segments', (
      tester,
    ) async {
      await tester.pumpWidget(
        host(
          transition(
            network: BullPaymentNetwork.payjoin,
            phase: BullPaymentPhase.success,
            progress: BullPaymentProgress(steps: payjoinSteps, completed: 2),
          ),
        ),
      );
      expect(segments, findsNWidgets(4));
      expect(
        tester.widgetList<Container>(segments).map((segment) => segment.color),
        everyElement(paymentPalette.success),
      );
    });
    testWidgets('a Payjoin held for manual broadcast has a gray dashed step', (
      tester,
    ) async {
      await tester.pumpWidget(
        host(
          transition(
            network: BullPaymentNetwork.payjoin,
            progress: BullPaymentProgress(
              steps: payjoinSteps,
              completed: 1,
              currentState: BullPaymentStepState.held,
            ),
          ),
        ),
      );
      final dashes = find.descendant(
        of: rail,
        matching: find.byType(CustomPaint),
      );
      final painter = tester.widget<CustomPaint>(dashes).painter;
      if (painter == null) fail('The held step must have a dash painter.');
      final canvas = TestRecordingCanvas();
      painter.paint(canvas, const Size(16, 6));
      expect(
        rectangles(canvas)
            .map((entry) => (entry.$1, entry.$2.color.toARGB32())),
        [
          (const ui.Rect.fromLTWH(0, 0, 4, 6), paymentPalette.gray.toARGB32()),
          (const ui.Rect.fromLTWH(8, 0, 4, 6), paymentPalette.gray.toARGB32()),
        ],
      );
    });
    testWidgets('a failed Payjoin proposal remains red', (tester) async {
      await tester.pumpWidget(
        host(
          transition(
            network: BullPaymentNetwork.payjoin,
            phase: BullPaymentPhase.failed,
            progress: BullPaymentProgress(
              steps: payjoinSteps,
              completed: 1,
              failedAt: 1,
            ),
          ),
        ),
      );
      expect(
        tester.widget<Container>(segments.at(1)).color,
        paymentPalette.failure,
      );
    });
  });

  testWidgets('complete progress never plays a result before the phase', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    var done = 0;
    await tester.pumpWidget(
      host(
        transition(
          network: BullPaymentNetwork.payjoin,
          progress: BullPaymentProgress(steps: steps, completed: 3),
          onDone: () => done++,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.bySemanticsLabel('Step 3 of 3 · Claimed. Complete'),
      findsOneWidget,
    );
    expect(done, 0);
    semantics.dispose();
  });

  testWidgets('a broadcast without a sent milestone is live, not confirmed', (
    tester,
  ) async {
    const palette = PaymentAnimationPalette.standard;
    await tester.pumpWidget(
      host(
        transition(
          network: BullPaymentNetwork.bitcoin,
          progress: BullPaymentProgress(
            steps: const ['Signing', 'Broadcasted', 'Confirmed'],
            completed: 1,
            currentState: BullPaymentStepState.broadcast,
          ),
        ),
      ),
    );
    final rail = find.byType(BullPaymentStepRail);
    expect(
      find.descendant(
        of: rail,
        matching: find.byWidgetPredicate(
          (widget) => widget is Container && widget.color == palette.foreground,
        ),
      ),
      findsOneWidget,
    );
    final semantics = tester.ensureSemantics();
    await tester.pump();
    expect(
      find.bySemanticsLabel('Step 2 of 3 · Broadcasted. 1 step left'),
      findsOneWidget,
    );
    semantics.dispose();
  });

  testWidgets('only success makes the on-chain headline green', (tester) async {
    const palette = PaymentAnimationPalette.standard;
    Future<Color?> headline(BullPaymentPhase phase, String title) async {
      await tester.pumpWidget(
        host(
          transition(
            network: BullPaymentNetwork.bitcoin,
            phase: phase,
            status: 'Pending in the mempool',
            progress: BullPaymentProgress(
              steps: const ['Signing', 'Broadcasted', 'Confirmed'],
              completed: 1,
              currentState: BullPaymentStepState.broadcast,
              sentStep: 1,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('BROADCASTED'), findsNothing);
      return tester.widget<Text>(find.text(title)).style?.color;
    }

    expect(
      await headline(BullPaymentPhase.sending, 'PENDING IN THE MEMPOOL'),
      palette.foreground,
    );
    expect(
      await headline(BullPaymentPhase.success, 'CONFIRMED'),
      palette.success,
    );
  });

  for (final (phase, refund, expectedImpacts) in [
    (BullPaymentPhase.success, null, 0),
    (BullPaymentPhase.failed, null, 1),
    (BullPaymentPhase.failed, BullPaymentRefund.done, 1),
    (BullPaymentPhase.failed, BullPaymentRefund.available, 0),
  ]) {
    testWidgets('Bitcoin $phase/$refund impacts only with a visible badge', (
      tester,
    ) async {
      var impacts = 0;
      var done = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: BullPaymentAnimation(
            network: BullPaymentNetwork.bitcoin,
            phase: phase,
            progress: BullPaymentProgress(
              steps: const ['Signing', 'Broadcasted', 'Confirmed'],
              completed: 1,
              refund: refund,
            ),
            onImpact: () => impacts++,
            onDone: () => done++,
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 1499));
      if (phase == BullPaymentPhase.failed) expect(impacts, 0);
      await tester.pump(const Duration(milliseconds: 2));
      expect(impacts, expectedImpacts);
      await tester.pump(const Duration(milliseconds: 500));
      expect(impacts, expectedImpacts);
      expect(done, 1);
    });
  }

  testWidgets('the last status turns green only with the success phase', (
    tester,
  ) async {
    const palette = PaymentAnimationPalette.standard;
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      host(
        transition(
          network: BullPaymentNetwork.bitcoin,
          phase: BullPaymentPhase.success,
          progress: BullPaymentProgress(
            steps: const ['Signing', 'Broadcasted', 'Confirmed'],
            completed: 1,
            currentState: BullPaymentStepState.broadcast,
          ),
        ),
      ),
    );
    final label = tester.widget<Text>(find.text('CONFIRMED'));
    expect(label.style?.color, palette.success);
    expect(
      find.bySemanticsLabel('Step 3 of 3 · Confirmed. Complete'),
      findsOneWidget,
    );
    semantics.dispose();
  });

  testWidgets('reduced motion consumes the observed Bitcoin flash only once', (
    tester,
  ) async {
    Future<void> show({required bool reduced, required bool sent}) async {
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(disableAnimations: reduced),
            child: BullPaymentAnimation(
              network: BullPaymentNetwork.bitcoin,
              phase: BullPaymentPhase.sending,
              framed: true,
              progress: BullPaymentProgress(
                steps: const ['Signing', 'Broadcasted', 'Confirmed'],
                completed: sent ? 1 : 0,
                sentStep: 1,
                currentState: sent
                    ? BullPaymentStepState.broadcast
                    : BullPaymentStepState.active,
              ),
            ),
          ),
        ),
      );
    }

    Future<int?> brightness() async {
      final paint = tester.widget<CustomPaint>(
        find.descendant(
          of: find.byType(BullPaymentAnimation),
          matching: find.byType(CustomPaint),
        ),
      );
      return tester.runAsync<int?>(() async {
        final recorder = ui.PictureRecorder();
        paint.painter?.paint(ui.Canvas(recorder), const Size(336, 302));
        final picture = recorder.endRecording();
        final image = await picture.toImage(336, 302);
        try {
          final bytes = await image.toByteData(
            format: ui.ImageByteFormat.rawRgba,
          );
          // A point outside the cube where the flash brightens the backdrop.
          return bytes?.getUint8((64 * 336 + 280) * 4);
        } finally {
          image.dispose();
          picture.dispose();
        }
      });
    }

    await show(reduced: true, sent: true);
    final settled = await brightness();
    await show(reduced: false, sent: true);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(await brightness(), settled);

    await show(reduced: false, sent: false);
    await show(reduced: false, sent: true);
    await tester.pump(const Duration(milliseconds: 60));
    expect(await brightness(), greaterThan((settled ?? 255) + 100));
  });

  testWidgets('leaving reduced motion does not reintroduce the payment intro', (
    tester,
  ) async {
    final progress = BullPaymentProgress(
      steps: const ['Signing', 'Broadcasted', 'Confirmed'],
      completed: 1,
      sentStep: 1,
      currentState: BullPaymentStepState.broadcast,
    );
    Widget view({required bool reduced}) => MaterialApp(
      theme: AppTheme.themeData(AppThemeType.dark),
      localizationsDelegates: bullUiLocalizationsDelegates,
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: reduced),
        child: transition(
          network: BullPaymentNetwork.bitcoin,
          progress: progress,
        ),
      ),
    );
    await tester.pumpWidget(view(reduced: true));
    await tester.pumpWidget(view(reduced: false));
    expect(
      tester
          .widget<BullPaymentAnimation>(find.byType(BullPaymentAnimation))
          .phase,
      BullPaymentPhase.sending,
    );
  });

  testWidgets('the success phase still plays its single result', (
    tester,
  ) async {
    var done = 0;
    await tester.pumpWidget(
      host(
        transition(
          phase: BullPaymentPhase.success,
          progress: BullPaymentProgress(steps: steps, completed: 3),
          onDone: () => done++,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(done, 1);
  });

  group('the fallback chip at 360 dp and 130% text size', () {
    setUpAll(() async {
      final font = [
        File('assets/fonts/GolosText.ttf'),
        File('../../assets/fonts/GolosText.ttf'),
      ].firstWhere((file) => file.existsSync());
      await (FontLoader(
        BullTypography.fontFamily,
      )..addFont(font.readAsBytes().then(ByteData.sublistView))).load();
    });

    for (final (language, label) in [
      ('en', 'Without Payjoin'),
      ('fr', 'Sans Payjoin'),
    ]) {
      testWidgets('shows the full $language label', (tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          host(
            BullPaymentTransition(
              network: BullPaymentNetwork.payjoin,
              phase: BullPaymentPhase.success,
              fallbackChipLabel: label,
              status: 'Confirmed',
              onBack: () {},
              onDone: () {},
            ),
            locale: Locale(language),
            textScaler: const TextScaler.linear(1.3),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        final text = label.toUpperCase();
        expect(find.bySemanticsLabel(text), findsOneWidget);
        final chip = find.text(text);
        final frame = tester.getRect(chipFrame(chip));
        expect(frame.width, lessThanOrEqualTo(360 * .46 + .01));
        final paragraph = tester.renderObject<RenderParagraph>(chip);
        expect(paragraph.didExceedMaxLines, isFalse);
        for (var index = 0; index < text.length; index++) {
          if (text[index] == ' ') continue;
          final boxes = paragraph.getBoxesForSelection(
            TextSelection(baseOffset: index, extentOffset: index + 1),
          );
          expect(boxes, isNotEmpty, reason: 'Glyph at index $index');
          for (final box in boxes) {
            final rect = box.toRect();
            expect(
              frame.contains(paragraph.localToGlobal(rect.topLeft)),
              isTrue,
            );
            expect(
              frame.contains(paragraph.localToGlobal(rect.bottomRight)),
              isTrue,
            );
          }
        }
      });
    }
  });
}
