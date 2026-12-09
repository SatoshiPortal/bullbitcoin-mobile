import 'dart:ui';

import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/src/animations/payment_node_layout.dart';
import 'package:bull_ui/src/animations/payment_scenes.dart';
import 'package:flutter_test/flutter_test.dart';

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
            label: 'BTC-$i',
            accent: BullSetupAccent.orange,
            state: BullSetupAccountState.ready,
          ),
          BullSetupAccount(
            id: 'liquid-$i',
            label: 'LQ-$i',
            accent: BullSetupAccent.teal,
            state: BullSetupAccountState.ready,
          ),
        ],
        secretState: BullSetupSecretState.resolved,
        backup: BullSetupBackupState.none,
        walletLabel: 'WALLET-$i',
        backupLabel: 'BACKUP',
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
    expect(debugSetupCacheSizes.badges, lessThanOrEqualTo(129));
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
            BullSetupAccount(
              id: '$i',
              label: 'ACCOUNT $i',
              accent: BullSetupAccent.values[i],
              state: BullSetupAccountState.ready,
            ),
        ],
        secretState: BullSetupSecretState.resolved,
        backup: BullSetupBackupState.none,
        walletLabel: 'WALLET',
        backupLabel: 'BACKUP',
      ),
      BullWalletSetupScene(
        accounts: const [
          BullSetupAccount(
            id: 'bitcoin',
            label: 'BITCOIN',
            accent: BullSetupAccent.orange,
            state: BullSetupAccountState.ready,
          ),
          BullSetupAccount(
            id: 'liquid',
            label: 'LIQUID',
            accent: BullSetupAccent.teal,
            state: BullSetupAccountState.ready,
          ),
        ],
        secretState: BullSetupSecretState.resolved,
        backup: BullSetupBackupState.none,
        walletLabel: 'WALLET',
        backupLabel: 'BACKUP',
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
      if (index == 2) {
        final badge = initial.badge;
        expect(badge, isNotNull);
        if (badge != null) {
          expect(badge.left, greaterThanOrEqualTo(paymentFrame.left));
          expect(badge.top, greaterThanOrEqualTo(paymentFrame.top));
          expect(badge.right, lessThanOrEqualTo(paymentFrame.right));
          expect(badge.bottom, lessThanOrEqualTo(paymentFrame.bottom));
          expect(initial.obstacles.any(badge.overlaps), isFalse);
          expect(initial.labels.any(badge.overlaps), isFalse);
        }
      }
      paint(.01);
      expect(debugSetupGeometry?.labels, initial.labels);
      expect(debugSetupGeometry?.badge, initial.badge);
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
