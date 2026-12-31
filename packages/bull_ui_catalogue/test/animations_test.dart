import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/preview.dart';
import 'package:bull_ui_catalogue/catalogue_theme.dart';
import 'package:bull_ui_catalogue/main.dart';
import 'package:bull_ui_catalogue/use_cases/animations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart'
    show Brightness, MaterialApp, Size;
import 'package:widgetbook/widgetbook.dart' show runWidgetbook;

Future<void> pumpStoryboard(WidgetTester tester, Widget storyboard) async {
  tester.view.physicalSize = const Size(1400, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(theme: catalogueThemeData(Brightness.dark), home: storyboard),
  );
}

BullAppSetupScene appScene(BullPaymentProgress? progress) {
  final scene = progress?.setup;
  if (scene is BullAppSetupScene) return scene;
  fail('Expected the app setup scene.');
}

void main() {
  group('auto replay', () {
    testWidgets('plays every beat in order, then starts over', (tester) async {
      final shown = <(Key, String)>[];
      await tester.pumpWidget(
        AnimationLoop<String>(
          script: (
            beats: [
              (at: 0, state: 'a'),
              (at: 1, state: 'b'),
              (at: 2, state: 'c'),
            ],
            length: 3,
          ),
          builder: (key, state) {
            if (shown.isEmpty || shown.last != (key, state)) {
              shown.add((key, state));
            }
            return SizedBox(key: key);
          },
        ),
      );
      for (var i = 0; i < 65; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.pumpWidget(const SizedBox());
      expect(shown.map((s) => s.$2).toList(), [
        'a',
        'b',
        'c',
        'a',
        'b',
        'c',
        'a',
      ]);
      expect(shown[3].$1, isNot(shown[0].$1));
    });

    testWidgets('keeps pace with a scene when frames are slow', (tester) async {
      final shown = <String>[];
      await tester.pumpWidget(
        AnimationLoop<String>(
          script: (
            beats: [(at: 0, state: 'a'), (at: 1, state: 'b')],
            length: 2,
          ),
          builder: (key, state) {
            if (shown.isEmpty || shown.last != state) shown.add(state);
            return SizedBox(key: key);
          },
        ),
      );
      // One frame per second advances a bull_ui scene by a quarter second.
      for (var i = 0; i < 3; i++) {
        await tester.pump(const Duration(seconds: 1));
      }
      await tester.pumpWidget(const SizedBox());
      expect(shown, ['a']);
    });

    for (final network in BullPaymentNetwork.values) {
      test('a ${network.name} run confirms every step, then succeeds', () {
        final script = animationPaymentScript(network);
        final total = animationStepLabels(network).length;
        final states = script.beats.map((b) => b.state).toList();
        expect(states.first.phase, BullPaymentPhase.initiated);
        expect(
          states
              .where((s) => s.phase == BullPaymentPhase.sending)
              .map((s) => s.progress.completed),
          [for (var i = 0; i < total; i++) i],
        );
        expect(states.last.phase, BullPaymentPhase.success);
        expect(script.length, greaterThan(script.beats.last.at));
      });

      test('a ${network.name} run can fail midway', () {
        final script = animationPaymentScript(
          network,
          outcome: AnimationOutcome.fail,
        );
        final last = script.beats.last.state;
        expect(last.phase, BullPaymentPhase.failed);
        expect(last.progress.failedAt, isNotNull);
      });
    }

    test('app setup builds the arch before finalizing and ends on Ready', () {
      final script = animationPaymentScript(
        BullPaymentNetwork.appSetup,
        pause: 0,
      );
      final states = script.beats.map((beat) => beat.state).toList();
      expect(states.map((s) => animationStatus(s.phase, s.progress)), [
        'Preparing migration',
        'Preparing migration',
        'Preparing your app...',
        'Wallet inventory',
        'Finalizing',
        'Ready',
      ]);
      final scenes = states.map((s) => appScene(s.progress));
      expect(scenes.map((s) => s.admitted), [0, 0, 6, 12, 12, 12]);
      for (final scene in scenes.skip(4)) {
        expect(scene.phases, hasLength(2));
        expect(scene.phases.last.indeterminate, isTrue);
        expect(scene.phases.last.state, BullSetupPhaseState.active);
      }
      expect(script.length - script.beats.last.at, greaterThanOrEqualTo(2.585));
    });

    test('failed database setup keeps the failed stone and status', () {
      final progress = animationProgress(
        BullPaymentNetwork.appSetup,
        BullPaymentPhase.failed,
        failedAt: 1,
      );
      final scene = appScene(progress);
      expect(
        scene.owners[scene.focusedIndex].state,
        BullSetupOwnerState.failed,
      );
      expect(
        animationStatus(BullPaymentPhase.failed, progress),
        'Database paused',
      );
    });

    test('a connection run searches, probes and connects', () {
      final poses = animationConnectionScript().beats.map((b) => b.state.pose);
      expect(poses.first, BullConnectionPose.idle);
      expect(poses, contains(BullConnectionPose.probing));
      expect(poses.last, BullConnectionPose.connected);
      expect(
        animationConnectionScript(outcome: AnimationOutcome.fail)
            .beats
            .last
            .state
            .pose,
        BullConnectionPose.failed,
      );
    });

    for (final flow in BullVaultFlow.values) {
      test('a ${flow.name} vault run plays to the end', () {
        final script = animationVaultScript(flow);
        final last = script.beats.last.state;
        expect(last.progress, BullVaultProgress.done);
        final instants = BullRecoverBullVaultPreview.keyInstants(
          flow,
          progress: last.progress,
        );
        // The loop waits for the timeline to settle on its last step.
        expect(script.length, greaterThan(instants.last.at));
        expect(instants.last.step, animationVaultSteps(flow).length - 1);
      });
    }
  });

  group('storyboards', () {
    testWidgets('a database failure leaves the successful arch visible', (
      tester,
    ) async {
      const network = BullPaymentNetwork.appSetup;
      const phase = BullPaymentPhase.failed;
      await pumpStoryboard(
        tester,
        animationPaymentStoryboard((
          network: network,
          phase: phase,
          direction: BullPaymentDirection.outgoing,
          progress: animationProgress(network, phase, failedAt: 1),
        )),
      );
      final cards = tester.widgetList<BullPaymentScenePreview>(
        find.byType(BullPaymentScenePreview, skipOffstage: false),
      );
      final pulse = cards.singleWhere(
        (card) =>
            card.phase == BullPaymentPhase.success && card.elapsed == 1.855,
      );
      final scene = appScene(pulse.progress);
      expect(scene.fault, isFalse);
      expect(scene.phases.last.indeterminate, isTrue);
      expect(
        cards
            .where((card) => card.phase == phase)
            .every((card) => appScene(card.progress).fault),
        isTrue,
      );
    });

    for (final network in BullPaymentNetwork.values) {
      testWidgets('payment storyboard of ${network.name}', (tester) async {
        await pumpStoryboard(
          tester,
          animationPaymentStoryboard((
            network: network,
            phase: BullPaymentPhase.sending,
            direction: BullPaymentDirection.outgoing,
            progress: animationProgress(network, BullPaymentPhase.sending),
          )),
        );
        expect(tester.takeException(), isNull);
        expect(
          find.byType(BullPaymentScenePreview, skipOffstage: false),
          findsNWidgets(16),
        );
        expect(find.text('failed · 2.4 s', skipOffstage: false), findsOne);
        if (network == BullPaymentNetwork.appSetup) {
          expect(find.text('success · 1.295 s', skipOffstage: false), findsOne);
          expect(find.text('success · 1.855 s', skipOffstage: false), findsOne);
        }
      });
    }

    for (final flow in BullVaultFlow.values) {
      testWidgets('vault storyboard of ${flow.name}', (tester) async {
        await pumpStoryboard(
          tester,
          animationVaultStoryboard((
            flow: flow,
            progress: BullVaultProgress.done,
            failure: null,
            resume: false,
          )),
        );
        expect(tester.takeException(), isNull);
        final instants = BullRecoverBullVaultPreview.keyInstants(
          flow,
          progress: BullVaultProgress.done,
        );
        expect(
          find.byType(BullRecoverBullVaultPreview, skipOffstage: false),
          findsNWidgets(instants.length),
        );
      });
    }

    testWidgets('vault storyboard of a failure', (tester) async {
      await pumpStoryboard(
        tester,
        animationVaultStoryboard((
          flow: BullVaultFlow.create,
          progress: BullVaultProgress.working,
          failure: BullVaultFailure.storage,
          resume: false,
        )),
      );
      expect(tester.takeException(), isNull);
      expect(find.textContaining('terminal', skipOffstage: false), findsOne);
    });

    testWidgets('connection storyboard shows every pose', (tester) async {
      await pumpStoryboard(
        tester,
        animationConnectionStoryboard((
          pose: BullConnectionPose.searching,
          route: BullConnectionRoute.snowflake,
          filterPlate: true,
          steps: animationConnectionSteps(BullConnectionPose.searching, 1),
        )),
      );
      expect(tester.takeException(), isNull);
      expect(
        find.byType(BullRecoverBullConnectionPreview, skipOffstage: false),
        findsNWidgets(BullConnectionPose.values.length),
      );
    });
  });

  group('published animation stories with their default args', () {
    const families = ['payment', 'ark', 'onboarding', 'exchange'];
    final paths = [
      for (final family in families)
        for (final useCase in ['live', 'storyboard'])
          'animations/$family/bullpaymenttransition/$useCase',
      for (final type in ['bullrecoverbullconnection', 'bullrecoverbullvault'])
        for (final useCase in ['live', 'storyboard'])
          'animations/recoverbull/$type/$useCase',
    ];
    for (final path in paths) {
      testWidgets(path, (tester) async {
        tester.view.physicalSize = const Size(1400, 1000);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        // Start the test clock before runWidgetbook's warm-up frame starts
        // the story's animation tickers.
        await tester.pumpWidget(const SizedBox());
        runWidgetbook(catalogueConfig(initialRoute: '/?path=$path&preview'));
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pump(const Duration(milliseconds: 500));
        expect(tester.takeException(), isNull);
        final isLive = path.endsWith('/live');
        expect(
          find.byWidgetPredicate(
            (w) => isLive
                ? w is BullPaymentTransition ||
                      w is BullRecoverBullConnection ||
                      w is BullRecoverBullVault
                : w is AnimationStoryboard,
          ),
          findsOneWidget,
        );
        // Stop the tickers of live scenes before the binding checks for them.
        await tester.pumpWidget(const SizedBox());
      });
    }
  });
}
