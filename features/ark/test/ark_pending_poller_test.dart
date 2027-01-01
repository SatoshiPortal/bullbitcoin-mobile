import 'package:ark/ark.dart';
import 'package:bull_ark/src/ark_pending_poller.dart';
import 'package:bull_ark/src/views/ark_receive_view.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';

import 'ark_module_composition_test.dart'
    show Rig, accountPage, button, frame, page;
import 'ark_operations_test.dart' show account;
import 'ark_receive_flow_test.dart' show destination;

void main() {
  ArkSnapshot snapshot({
    int lightning = 0,
    int rounds = 0,
    int boards = 0,
    ArkOperationKind kind = ArkOperationKind.payment,
    ArkOperationStatus? status,
  }) => ArkSnapshot(
    account: account(),
    revision: 1,
    observedAt: DateTime.utc(2026),
    pendingLightningCount: lightning,
    pendingRoundCount: rounds,
    pendingBoardCount: boards,
    operations: [
      if (status != null)
        ArkOperation(
          id: 'o',
          kind: kind,
          status: status,
          chainSource: Uri.parse('http://localhost:3000'),
          configGeneration: 1,
        ),
    ],
  );

  test('only an unsettled payment or Lightning request is awaited', () {
    expect(arkAwaitsPayment(null), false);
    expect(arkAwaitsPayment(snapshot()), false);
    // A booked refresh or a board can stay pending for hours.
    expect(arkAwaitsPayment(snapshot(rounds: 2, boards: 1)), false);
    expect(arkAwaitsPayment(snapshot(lightning: 1)), true);
    for (final (status, awaited) in [
      (ArkOperationStatus.pending, true),
      (ArkOperationStatus.outcomeUnknown, true),
      (ArkOperationStatus.succeeded, false),
      (ArkOperationStatus.failed, false),
    ]) {
      expect(arkAwaitsPayment(snapshot(status: status)), awaited);
    }
    expect(
      arkAwaitsPayment(
        snapshot(
          kind: ArkOperationKind.emergencyExit,
          status: ArkOperationStatus.pending,
        ),
      ),
      false,
    );
  });

  testWidgets('a request on screen is synchronized until left', (tester) async {
    final rig = Rig();
    rig.client
      ..destination = Ok(
        ArkReceiveDestination(
          kind: ArkDestinationKind.ark,
          value: 'ark-address',
        ),
      )
      ..pass = const Err(ArkUnavailableFailure());
    int syncs() => rig.client.calls.where((c) => c == 'sync').length;
    await accountPage(tester, rig);
    button(tester, 'Receive').onPressed();
    final opened = syncs();
    await frame(tester);
    expect(syncs(), opened + 1);
    await tester.pump(const Duration(seconds: 20));
    final before = syncs();
    expect(before, opened + 2, reason: 'An address waits for a payment too');

    rig.client.destination = Ok(destination());
    final cubit = page<ArkReceiveView>(tester).cubit;
    await tester.tap(find.text('LIGHTNING'));
    await tester.pump();
    await cubit.request(lightning: true, amount: '1000');
    await tester.pump();
    await tester.pump();
    expect(syncs(), before + 1);
    await tester.pump(const Duration(seconds: 20));
    expect(syncs(), before + 2);

    rig.router.go('/');
    await tester.pumpAndSettle();
    await tester.pump(const Duration(minutes: 1));
    expect(syncs(), before + 2);
  });
}
