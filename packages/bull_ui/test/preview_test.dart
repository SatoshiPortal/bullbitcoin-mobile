import 'dart:typed_data';

import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/preview.dart';
import 'package:bull_ui/src/animations/recoverbull/vault_timeline.dart'
    show VaultTimeline;
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart'
    show
        Column,
        SingleChildScrollView,
        Directionality,
        MaterialApp,
        RepaintBoundary,
        SizedBox,
        TextDirection;

BullPaymentProgress progressFor(BullPaymentNetwork network) {
  const steps = ['Created', 'Broadcast', 'Confirmed', 'Settled'];
  return BullPaymentProgress(
    steps: steps,
    completed: 1,
    setup: switch (network) {
      BullPaymentNetwork.appSetup => BullAppSetupScene(
        owners: const [
          BullSetupOwner(
            id: 'storage',
            label: 'Storage',
            state: BullSetupOwnerState.inFlight,
          ),
        ],
        phases: const [],
      ),
      BullPaymentNetwork.walletSetup => BullWalletSetupScene(
        accounts: const [
          BullSetupAccount(
            id: 'bitcoin',
            label: 'Bitcoin',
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
    },
    exchange: network == BullPaymentNetwork.exchange
        ? BullExchangeScene(
            kind: BullExchangeKind.sell,
            wallet: BullExchangeWallet.bitcoin,
            legs: const [
              BullExchangeLeg.payin,
              BullExchangeLeg.seal,
              BullExchangeLeg.seal,
              BullExchangeLeg.payout,
            ],
          )
        : null,
  );
}

List<String> vaultSteps(BullVaultFlow flow) => [
  for (
    var i = 0;
    i <
        switch (flow) {
          BullVaultFlow.create ||
          BullVaultFlow.recover ||
          BullVaultFlow.test => 6,
          _ => 3,
        };
    i++
  )
    'Step ${i + 1}',
];

const connectionSteps = <BullConnectionStep>[
  (label: 'Tor', state: BullConnectionStepState.done, status: 'Ready'),
  (label: 'Server', state: BullConnectionStepState.active, status: 'Waiting'),
];

final _boundary = GlobalKey();

/// Pumps a preview or the live animation at a fixed size and returns its raster bytes.
Future<Uint8List> frameOf(
  WidgetTester tester,
  Widget preview, {
  Duration? advance,
}) async {
  await tester.pumpWidget(
    Directionality(
      textDirection: TextDirection.ltr,
      child: MaterialApp(
        home: RepaintBoundary(
          key: _boundary,
          child: SizedBox(width: 336, height: 302, child: preview),
        ),
      ),
    ),
  );
  if (advance != null) {
    await tester.pump();
    await tester.pump(advance);
  }
  final boundary =
      _boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final data = await tester.runAsync(() async {
    final image = await boundary.toImage();
    try {
      return await image.toByteData();
    } finally {
      image.dispose();
    }
  });
  return data!.buffer.asUint8List();
}

void main() {
  group('payment scene preview', () {
    for (final network in BullPaymentNetwork.values) {
      for (final phase in BullPaymentPhase.values) {
        testWidgets('paints ${network.name} / ${phase.name}', (tester) async {
          await frameOf(
            tester,
            BullPaymentScenePreview(
              network: network,
              phase: phase,
              elapsed: 1.3,
              progress: progressFor(network),
            ),
          );
          expect(tester.takeException(), isNull);
        });
      }
    }

    testWidgets('gives the same frame twice', (tester) async {
      Widget preview() => BullPaymentScenePreview(
        network: BullPaymentNetwork.lightning,
        phase: BullPaymentPhase.sending,
        elapsed: 1.7,
        progress: progressFor(BullPaymentNetwork.lightning),
      );
      expect(
        await frameOf(tester, preview()),
        await frameOf(tester, preview()),
      );
    });

    testWidgets('time changes the frame', (tester) async {
      Widget at(double elapsed) => BullPaymentScenePreview(
        network: BullPaymentNetwork.bitcoin,
        phase: BullPaymentPhase.sending,
        elapsed: elapsed,
      );
      expect(
        await frameOf(tester, at(0.2)),
        isNot(await frameOf(tester, at(1.4))),
      );
    });

    testWidgets('app setup scrubs to the live pillars, pulse and final hold', (
      tester,
    ) async {
      const network = BullPaymentNetwork.appSetup;
      const phase = BullPaymentPhase.success;
      final progress = BullPaymentProgress(
        steps: const ['Database', 'Finalizing'],
        completed: 1,
        setup: BullAppSetupScene(
          owners: [
            for (var i = 0; i < 12; i++)
              BullSetupOwner(
                id: '$i',
                label: '$i',
                state: BullSetupOwnerState.admitted,
              ),
          ],
          phases: const [
            BullSetupPhase(
              label: 'Finalizing',
              state: BullSetupPhaseState.active,
              indeterminate: true,
            ),
          ],
        ),
      );
      Future<Uint8List> at(double seconds, {bool reduced = false}) => frameOf(
        tester,
        BullPaymentScenePreview(
          network: network,
          phase: phase,
          progress: progress,
          elapsed: seconds,
          reduced: reduced,
        ),
      );
      final still = await at(0, reduced: true);
      for (final ms in [1295, 1855, 2585]) {
        final live = await frameOf(
          tester,
          BullPaymentAnimation(
            network: network,
            phase: phase,
            progress: progress,
            framed: true,
          ),
          advance: Duration(milliseconds: ms),
        );
        final scrubbed = await at(ms / 1000);
        expect(listEquals(scrubbed, live), isTrue, reason: 'Live at $ms ms');
        expect(
          listEquals(scrubbed, still),
          ms == 2585,
          reason: 'Settled at $ms ms',
        );
      }
    });

    for (final phase in [BullPaymentPhase.success, BullPaymentPhase.failed]) {
      testWidgets('a setup ${phase.name} settles like the real widget', (
        tester,
      ) async {
        Widget at(double elapsed) => BullPaymentScenePreview(
          network: BullPaymentNetwork.walletSetup,
          phase: phase,
          elapsed: elapsed,
          progress: progressFor(BullPaymentNetwork.walletSetup),
        );
        final start = phase == BullPaymentPhase.failed ? .1 : .95;
        expect(await frameOf(tester, at(start)), await frameOf(tester, at(5)));
      });
    }
  });

  group('vault preview', () {
    for (final flow in BullVaultFlow.values) {
      for (final failure in <BullVaultFailure?>[
        null,
        ...BullVaultFailure.values,
      ]) {
        testWidgets('paints ${flow.name} / ${failure?.name}', (tester) async {
          await frameOf(
            tester,
            BullRecoverBullVaultPreview(
              flow: flow,
              steps: vaultSteps(flow),
              failure: failure,
              at: 12,
            ),
          );
          expect(tester.takeException(), isNull);
        });
      }
    }

    testWidgets('gives the same frame twice', (tester) async {
      Widget preview() => BullRecoverBullVaultPreview(
        flow: BullVaultFlow.recover,
        steps: vaultSteps(BullVaultFlow.recover),
        at: 4.37,
      );
      expect(
        await frameOf(tester, preview()),
        await frameOf(tester, preview()),
      );
    });

    testWidgets('scrubbing back gives the frame reached directly', (
      tester,
    ) async {
      Widget at(double seconds) => BullRecoverBullVaultPreview(
        flow: BullVaultFlow.create,
        steps: vaultSteps(BullVaultFlow.create),
        progress: BullVaultProgress.done,
        at: seconds,
      );
      final direct = await frameOf(tester, at(2.5));
      final later = await frameOf(tester, at(8));
      expect(later, isNot(direct));
      expect(await frameOf(tester, at(2.5)), direct);
    });

    group('key instants', () {
      test('start with the first step and follow the authored step starts', () {
        final instants = BullRecoverBullVaultPreview.keyInstants(
          BullVaultFlow.recover,
          progress: BullVaultProgress.done,
        );
        final starts = instants.where(
          (i) => i.kind == BullVaultInstantKind.stepStart,
        );
        expect(starts.first.at, 0);
        expect(starts.first.step, 0);
        expect(starts.map((i) => i.step), [0, 1, 2, 3, 4, 5]);
        final authored = VaultTimeline(BullVaultFlow.recover).starts;
        for (final i in starts) {
          expect(i.at, closeTo(authored[i.step], 1 / 60 + 1e-9));
        }
        expect(instants.map((i) => i.kind).toList().reversed.take(2), [
          BullVaultInstantKind.settled,
          BullVaultInstantKind.terminal,
        ]);
      });

      test('stop at the gate while the owner has not confirmed', () {
        final instants = BullRecoverBullVaultPreview.keyInstants(
          BullVaultFlow.recover,
        );
        expect(instants.last.kind, BullVaultInstantKind.held);
        expect(instants.last.step, 1);
      });

      test('end with the failure pose, settled', () {
        final instants = BullRecoverBullVaultPreview.keyInstants(
          BullVaultFlow.create,
          failure: BullVaultFailure.storage,
        );
        expect(
          instants.map((i) => i.kind),
          containsAllInOrder([
            BullVaultInstantKind.terminal,
            BullVaultInstantKind.settled,
          ]),
        );
        expect(instants.last.kind, BullVaultInstantKind.settled);
      });

      test('start a partial flow at its own beginning', () {
        final instants = BullRecoverBullVaultPreview.keyInstants(
          BullVaultFlow.unlockWithKey,
          progress: BullVaultProgress.done,
        );
        expect(instants.first.at, 0);
        expect(instants.first.step, 0);
        expect(
          instants.where((i) => i.kind == BullVaultInstantKind.stepStart),
          hasLength(3),
        );
      });
    });
  });

  group('connection preview', () {
    for (final pose in BullConnectionPose.values) {
      for (final route in BullConnectionRoute.values) {
        testWidgets('paints ${pose.name} / ${route.name}', (tester) async {
          await frameOf(
            tester,
            BullRecoverBullConnectionPreview(
              pose: pose,
              route: route,
              steps: connectionSteps,
              search: 1.2,
              terminal: pose == BullConnectionPose.connected ? 1 : 0,
            ),
          );
          expect(tester.takeException(), isNull);
        });
      }
    }

    testWidgets('gives the same frame twice', (tester) async {
      Widget preview() => const BullRecoverBullConnectionPreview(
        pose: BullConnectionPose.searching,
        route: BullConnectionRoute.snowflake,
        steps: connectionSteps,
        filterPlate: true,
        search: 2.1,
      );
      expect(
        await frameOf(tester, preview()),
        await frameOf(tester, preview()),
      );
    });
  });

  testWidgets('previews start no ticker and schedule no frame', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Directionality(
          textDirection: TextDirection.ltr,
          child: SingleChildScrollView(
            child: Column(
              children: [
                const BullPaymentScenePreview(
                  network: BullPaymentNetwork.bitcoin,
                  phase: BullPaymentPhase.sending,
                  elapsed: 1,
                ),
                BullRecoverBullVaultPreview(
                  flow: BullVaultFlow.create,
                  steps: vaultSteps(BullVaultFlow.create),
                  at: 3,
                ),
                const BullRecoverBullConnectionPreview(
                  pose: BullConnectionPose.probing,
                  route: BullConnectionRoute.direct,
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 1));
    expect(tester.binding.transientCallbackCount, 0);
    expect(tester.binding.hasScheduledFrame, isFalse);
  });
}
