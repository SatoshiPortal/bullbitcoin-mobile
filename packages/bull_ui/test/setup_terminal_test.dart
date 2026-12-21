import 'dart:math' as math;

import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/app_theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('Setup failure exposes an accessible 48dp back control at 160%', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 780);
    addTearDown(tester.view.reset);
    final semantics = tester.ensureSemantics();
    var returned = false;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.themeData(AppThemeType.dark),
        localizationsDelegates: bullUiLocalizationsDelegates,
        home: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(1.6)),
          child: BullPaymentTransition(
            network: BullPaymentNetwork.appSetup,
            phase: BullPaymentPhase.failed,
            progress: BullPaymentProgress(
              steps: const ['Database'],
              completed: 0,
              setup: BullAppSetupScene(
                owners: const [],
                phases: const [],
                failure: BullSetupArchFailure.centre,
              ),
            ),
            status: 'Database paused',
            bottom: TextButton(
              onPressed: () => returned = true,
              style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
              child: const Text('Back'),
            ),
            onDone: () {},
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.bySemanticsLabel('Back'), findsOneWidget);
    expect(
      tester.getSize(find.widgetWithText(TextButton, 'Back')).shortestSide,
      greaterThanOrEqualTo(48),
    );
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Back'));
    expect(returned, isTrue);
    semantics.dispose();
  });
  for (final terminal in [BullPaymentPhase.failed, BullPaymentPhase.success]) {
    testWidgets(
      'A $terminal setup completes once and stays settled after a new snapshot',
      (tester) async {
        var calls = 0;
        final key = GlobalKey();
        final theme = AppTheme.themeData(AppThemeType.dark);
        Future<void> render(
          BullPaymentPhase phase,
          bool reduced,
          String owner,
        ) async {
          final setup = BullAppSetupScene(
            owners: [
              BullSetupOwner(
                id: 'db',
                label: owner,
                state: switch (phase) {
                  BullPaymentPhase.success => BullSetupOwnerState.admitted,
                  BullPaymentPhase.failed => BullSetupOwnerState.failed,
                  _ => BullSetupOwnerState.inFlight,
                },
              ),
            ],
            phases: const [],
          );
          await tester.pumpWidget(
            MaterialApp(
              theme: theme,
              localizationsDelegates: bullUiLocalizationsDelegates,
              home: MediaQuery(
                data: MediaQueryData(disableAnimations: reduced),
                child: RepaintBoundary(
                  key: key,
                  child: BullPaymentTransition(
                    network: BullPaymentNetwork.appSetup,
                    phase: phase,
                    progress: BullPaymentProgress(
                      steps: const ['Database', 'Ready'],
                      completed: 0,
                      setup: setup,
                    ),
                    status: owner,
                    onDone: () => calls++,
                  ),
                ),
              ),
            ),
          );
          await tester.pump();
        }

        await render(BullPaymentPhase.sending, false, 'First');
        for (final owner in ['First', 'Replacement']) {
          await render(terminal, false, owner);
          if (terminal == BullPaymentPhase.success && owner == 'First') {
            expect(calls, 0);
            await tester.pump(const Duration(milliseconds: 2584));
            expect(calls, 0);
            await tester.pump(const Duration(milliseconds: 1));
          }
          expect(tester.binding.transientCallbackCount, 0);
          await render(terminal, true, owner);
          expect(tester.binding.transientCallbackCount, 0);
          expect(calls, 1);
        }
      },
    );
  }
  for (final height in [640.0, 780.0]) {
    testWidgets('The bottom panel clears the arch focus at $height', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(360, height);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final scene = BullAppSetupScene(
        owners: const [],
        phases: const [],
        failure: BullSetupArchFailure.centre,
      );
      Future<void> show(bool control) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.themeData(AppThemeType.dark),
            localizationsDelegates: bullUiLocalizationsDelegates,
            home: BullPaymentTransition(
              network: BullPaymentNetwork.appSetup,
              phase: BullPaymentPhase.failed,
              progress: BullPaymentProgress(
                steps: const ['Database'],
                completed: 0,
                setup: scene,
              ),
              status: 'Database paused',
              bottom: control
                  ? TextButton(onPressed: () {}, child: const Text('Retry'))
                  : null,
              onDone: () {},
            ),
          ),
        );
        await tester.pump();
      }

      await show(false);
      expect(find.text('Retry'), findsNothing);
      await show(true);
      final button = find.widgetWithText(TextButton, 'Retry');
      final panel = tester.getRect(
        find.ancestor(of: button, matching: find.byType(SingleChildScrollView)),
      );
      final canvas = tester.getRect(
        find.descendant(
          of: find.byType(BullPaymentAnimation),
          matching: find.byType(CustomPaint),
        ),
      );
      // The fault marker is centred at (168, 322) on the 336 × 696 design.
      final scale = math.min(canvas.width / 336, canvas.height / 696);
      final focalY = canvas.center.dy + (322 - 696 / 2) * scale;
      expect(panel.contains(tester.getCenter(button)), isTrue);
      expect(
        panel.top,
        greaterThan(focalY),
        reason: 'Panel top ${panel.top}, focal y $focalY',
      );
    });
  }
}
