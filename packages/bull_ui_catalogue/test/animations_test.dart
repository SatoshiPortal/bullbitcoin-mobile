import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/preview.dart';
import 'package:bull_ui_catalogue/catalogue_theme.dart';
import 'package:bull_ui_catalogue/main.dart';
import 'package:bull_ui_catalogue/use_cases/animations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart'
    show Brightness, MaterialApp, Size;

Future<void> pumpStoryboard(WidgetTester tester, Widget storyboard) async {
  tester.view.physicalSize = const Size(1400, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(theme: catalogueThemeData(Brightness.dark), home: storyboard),
  );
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

  group('use cases with their default knobs', () {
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
        await tester.pumpWidget(
          BullUiCatalogue(initialRoute: '/?path=$path&preview'),
        );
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
