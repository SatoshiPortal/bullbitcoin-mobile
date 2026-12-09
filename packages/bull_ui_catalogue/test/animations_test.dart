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
    Future<List<Key>> keysBuilt(
      WidgetTester tester, {
      required bool auto,
      bool reduced = false,
    }) async {
      final keys = <Key>[];
      await tester.pumpWidget(
        AnimationLoop(
          knobs: (auto: auto, period: 2, reduced: reduced, replay: 0),
          builder: (key) {
            if (!keys.contains(key)) keys.add(key);
            return SizedBox(key: key);
          },
        ),
      );
      for (var i = 0; i < 9; i++) {
        await tester.pump(const Duration(milliseconds: 500));
      }
      await tester.pumpWidget(const SizedBox());
      return keys;
    }

    testWidgets('restarts the animation every loop', (tester) async {
      expect(await keysBuilt(tester, auto: true), hasLength(3));
    });

    testWidgets('plays once when off', (tester) async {
      expect(await keysBuilt(tester, auto: false), hasLength(1));
    });

    testWidgets('holds the still pose under reduced motion', (tester) async {
      expect(await keysBuilt(tester, auto: true, reduced: true), hasLength(1));
    });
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
        for (final useCase in ['live', 'frame', 'storyboard'])
          'animations/$family/bullpaymenttransition/$useCase',
      for (final type in ['bullrecoverbullconnection', 'bullrecoverbullvault'])
        for (final useCase in ['live', 'frame', 'storyboard'])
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
        final isFrame = path.endsWith('/frame');
        expect(
          find.byWidgetPredicate(
            (w) => isLive
                ? w is BullPaymentTransition ||
                      w is BullRecoverBullConnection ||
                      w is BullRecoverBullVault
                : isFrame
                ? w is BullPaymentScenePreview ||
                      w is BullRecoverBullConnectionPreview ||
                      w is BullRecoverBullVaultPreview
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
