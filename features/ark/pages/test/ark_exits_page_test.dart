import 'package:ark_pages/ark_pages.dart'
    show ArkExitStepsCopy, ArkExitsCopy, ArkExitsData, ArkExitsPage;
import 'package:flutter_test/flutter_test.dart';

import 'ark_test_app.dart';

void main() {
  testWidgets('online empty exits still exposes the emergency exit action', (
    tester,
  ) async {
    var actions = 0;
    await mountArk(
      tester,
      ArkExitsPage(
        data: const ArkExitsData(
          online: true,
          empty: true,
          available: true,
          notes: [],
          waiting: null,
          rows: [],
        ),
        copy: const ArkExitsCopy(
          startEmergencyExit: 'Start emergency exit',
          exits: 'Exits',
          exitListTitle: 'Emergency exits',
          noEmergencyExits: 'No exits',
          noEmergencyExitsBody: 'No exits observed',
          emergencyOnlyTitle: 'Emergency only',
          emergencyOnlyBody: 'Only if needed',
          emergencySendInstead: 'Send normally when possible',
          exitServerOnline: 'Server online',
          exitServerOffline: 'Server offline',
          exitSendOnChain: 'Send on-chain',
          exitDone: 'Done',
          claimTxid: 'Claim transaction ID',
          copyLabel: 'Copy',
          copied: 'Copied',
          steps: ArkExitStepsCopy(
            exitStepDoneSemantics: 'Done',
            exitStepCurrentSemantics: 'Current',
            exitStepUpcomingSemantics: 'Upcoming',
          ),
        ),
        detail: null,
        onBack: () {},
        onNewExit: () => actions++,
        onSendOnChain: () {},
        onRefresh: () async {},
        onDetails: (_) {},
      ),
    );
    expect(find.text('No exits observed'), findsOneWidget);
    expect(find.text('Server online'), findsOneWidget);
    expectOneRefreshAction(tester);
    expect(find.bySemanticsLabel('Start emergency exit'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Start emergency exit'));
    expect(actions, 1);
  });
}
