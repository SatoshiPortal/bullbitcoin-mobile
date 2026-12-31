import 'dart:ui';

import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/src/animations/payment_node_layout.dart';
import 'package:bull_ui/src/animations/payment_scenes.dart';
import 'package:bull_ui/src/theme/app_theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  for (final ownerCount in [12, 25]) {
    for (final state in [
      BullSetupOwnerState.inFlight,
      BullSetupOwnerState.failed,
    ]) {
      testWidgets(
        'app arch paints no owner callout ($ownerCount owners, ${state.name})',
        (tester) async {
          expect(_archLabels(ownerCount, state), isEmpty);
        },
      );
    }
  }

  testWidgets('app arch keeps the global failure label and caption', (
    tester,
  ) async {
    expect(
      _archLabels(
        25,
        BullSetupOwnerState.failed,
        failure: BullSetupArchFailure.centre,
      ),
      hasLength(2),
    );
  });

  testWidgets('setup geometry caches remain bounded across scene identities', (
    tester,
  ) async {
    for (var i = 0; i < 132; i++) {
      final scene = BullWalletSetupScene(
        accounts: [
          BullSetupAccount(
            id: 'bitcoin-$i',
            state: BullSetupAccountState.ready,
          ),
          BullSetupAccount(id: 'liquid-$i', state: BullSetupAccountState.ready),
        ],
        secretState: BullSetupSecretState.resolved,
        backup: BullSetupBackupState.none,
      );
      final recorder = PictureRecorder();
      PaymentScenes().paint(
        Canvas(recorder),
        const Size(336, 696),
        network: BullPaymentNetwork.walletSetup,
        phase: BullPaymentPhase.success,
        elapsed: 1,
        time: 1,
        roll: 0,
        springRoll: 0,
        palette: PaymentAnimationPalette.standard,
        setup: scene,
      );
      recorder.endRecording().dispose();
    }
    expect(debugSetupCacheSizes.sizes, lessThanOrEqualTo(259));
    expect(debugSetupCacheSizes.labels, lessThanOrEqualTo(129));
  });

  testWidgets('A finished wallet turns green, with nothing stamped beside it', (
    tester,
  ) async {
    const palette = PaymentAnimationPalette.standard;
    Future<int> greenPixels(BullPaymentPhase phase) async {
      final recorder = PictureRecorder();
      PaymentScenes().paint(
        Canvas(recorder),
        const Size(336, 696),
        network: BullPaymentNetwork.walletSetup,
        phase: phase,
        elapsed: settledSceneElapsed,
        time: 1,
        roll: 0,
        springRoll: 0,
        palette: palette,
        setup: BullWalletSetupScene(
          accounts: const [
            BullSetupAccount(id: 'account', state: BullSetupAccountState.ready),
          ],
          backup: BullSetupBackupState.none,
          secretState: BullSetupSecretState.resolved,
        ),
      );
      final picture = recorder.endRecording();
      final data = await tester.runAsync(() async {
        final image = await picture.toImage(336, 696);
        final bytes = await image.toByteData();
        image.dispose();
        picture.dispose();
        return bytes;
      });
      if (data == null) fail('Expected image bytes');
      var green = 0;
      for (var i = 0; i < data.lengthInBytes; i += 4) {
        if (data.getUint8(i + 1) > 100 &&
            data.getUint8(i + 1) > data.getUint8(i) * 1.5) {
          green++;
        }
      }
      return green;
    }

    expect(await greenPixels(BullPaymentPhase.sending), 0);
    expect(await greenPixels(BullPaymentPhase.success), greaterThan(200));
  });

  test('Wallet parts reported at once still move one after the other', () {
    BullWalletSetupScene scene(BullSetupAccountState state) =>
        BullWalletSetupScene(
          accounts: [
            for (final id in ['bitcoin', 'liquid'])
              BullSetupAccount(id: id, state: state),
          ],
          secretState: BullSetupSecretState.resolved,
          backup: BullSetupBackupState.none,
        );
    final beats = WalletSetupBeats()
      ..observe(scene(BullSetupAccountState.ready), 1, finished: true);
    double start(String key) => 10 - beats.since(key, 10);
    final order = [
      for (final key in ['secret', 'ready bitcoin', 'ready liquid', 'end'])
        start(key),
    ];
    expect(order.first, 1);
    for (var i = 1; i < order.length; i++) {
      expect(order[i], greaterThan(order[i - 1]));
    }
    // A later report does not restart a part.
    beats.observe(scene(BullSetupAccountState.ready), 5, finished: true);
    expect(start('end'), closeTo(order.last, 1e-9));
  });

  testWidgets('A wallet reads ready once its success lands', (tester) async {
    Widget page(BullPaymentPhase phase) => MaterialApp(
      theme: AppTheme.themeData(AppThemeType.dark),
      localizationsDelegates: BullUiLocalizations.localizationsDelegates,
      home: BullPaymentTransition(
        network: BullPaymentNetwork.walletSetup,
        phase: phase,
        status: phase == BullPaymentPhase.success ? 'Ready' : 'Working',
        progress: BullPaymentProgress(
          steps: const ['Ready'],
          completed: 1,
          setup: BullWalletSetupScene(
            accounts: const [
              BullSetupAccount(
                id: 'account',
                state: BullSetupAccountState.ready,
              ),
            ],
            secretState: BullSetupSecretState.resolved,
            backup: BullSetupBackupState.none,
          ),
        ),
        onDone: () {},
      ),
    );
    Finder caption(String text) =>
        find.textContaining(RegExp('^$text\$', caseSensitive: false));
    await tester.pumpWidget(page(BullPaymentPhase.sending));
    await tester.pumpWidget(page(BullPaymentPhase.success));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(caption('Working'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 2500));
    await tester.pump();
    expect(caption('Ready'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('Setup labels avoid scene ink and remain stable under tilt', (
    tester,
  ) async {
    final scenes = <BullSetupScene>[
      BullAppSetupScene(
        owners: [
          for (var i = 0; i < 15; i++)
            BullSetupOwner(
              id: '$i',
              label: 'Owner $i',
              state: i == 7
                  ? BullSetupOwnerState.inFlight
                  : BullSetupOwnerState.pending,
            ),
        ],
        phases: const [],
      ),
      BullWalletSetupScene(
        accounts: [
          for (var i = 0; i < 4; i++)
            BullSetupAccount(id: '$i', state: BullSetupAccountState.ready),
        ],
        secretState: BullSetupSecretState.resolved,
        backup: BullSetupBackupState.none,
      ),
      BullWalletSetupScene(
        accounts: const [
          BullSetupAccount(id: 'bitcoin', state: BullSetupAccountState.ready),
          BullSetupAccount(id: 'liquid', state: BullSetupAccountState.ready),
        ],
        secretState: BullSetupSecretState.resolved,
        backup: BullSetupBackupState.none,
      ),
    ];
    for (final (index, scene) in scenes.indexed) {
      void paint(double roll) {
        final recorder = PictureRecorder();
        PaymentScenes().paint(
          Canvas(recorder),
          const Size(336, 696),
          network: scene is BullAppSetupScene
              ? BullPaymentNetwork.appSetup
              : BullPaymentNetwork.walletSetup,
          phase: index == 2
              ? BullPaymentPhase.success
              : BullPaymentPhase.sending,
          elapsed: 3,
          time: 3,
          roll: roll,
          springRoll: 0,
          palette: PaymentAnimationPalette.standard,
          setup: scene,
        );
        recorder.endRecording().dispose();
      }

      paint(0);
      final initial = debugSetupGeometry;
      expect(initial, isNotNull);
      if (initial == null) continue;
      for (final rect in initial.labels) {
        expect(rect.left, greaterThanOrEqualTo(paymentFrame.left));
        expect(rect.top, greaterThanOrEqualTo(paymentFrame.top));
        expect(rect.right, lessThanOrEqualTo(paymentFrame.right));
        expect(rect.bottom, lessThanOrEqualTo(paymentFrame.bottom));
        expect(initial.obstacles.any(rect.overlaps), isFalse, reason: '$rect');
      }
      paint(.01);
      expect(debugSetupGeometry?.labels, initial.labels);
    }
  });
}

List<Rect>? _archLabels(
  int ownerCount,
  BullSetupOwnerState state, {
  BullSetupArchFailure? failure,
}) {
  final scene = BullAppSetupScene(
    owners: [
      for (var i = 0; i < ownerCount; i++)
        BullSetupOwner(
          id: '$i',
          label: 'Owner $i',
          state: i == 0 ? state : BullSetupOwnerState.pending,
        ),
    ],
    phases: const [],
    failure: failure,
    caption: 'Storage unavailable',
  );
  final recorder = PictureRecorder();
  PaymentScenes().paint(
    Canvas(recorder),
    const Size(336, 696),
    network: BullPaymentNetwork.appSetup,
    phase: scene.fault ? BullPaymentPhase.failed : BullPaymentPhase.sending,
    elapsed: 1,
    time: 1,
    roll: 0,
    springRoll: 0,
    palette: PaymentAnimationPalette.standard,
    setup: scene,
    stepCount: 1,
    text: const PaymentSceneText(steps: ['Setup']),
  );
  recorder.endRecording().dispose();
  return debugSetupGeometry?.labels;
}
