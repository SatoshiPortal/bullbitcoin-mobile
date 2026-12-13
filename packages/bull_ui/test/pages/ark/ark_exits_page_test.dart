import 'package:bull_ui/pages.dart';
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
          refresh: 'Refresh',
          exitDone: 'Done',
          claimTxid: 'Claim transaction ID',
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
    expect(find.bySemanticsLabel('Start emergency exit'), findsOneWidget);
    await tester.tap(find.text('Start emergency exit'));
    expect(actions, 1);
  });

  testWidgets('null onNewExit and onSendOnChain hide start exit and send', (
    tester,
  ) async {
    ArkExitsPage buildPage({ArkExitDetailData? detail}) => ArkExitsPage(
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
        refresh: 'Refresh',
        exitDone: 'Done',
        claimTxid: 'Claim transaction ID',
        copied: 'Copied',
        steps: ArkExitStepsCopy(
          exitStepDoneSemantics: 'Done',
          exitStepCurrentSemantics: 'Current',
          exitStepUpcomingSemantics: 'Upcoming',
        ),
      ),
      detail: detail,
      onBack: () {},
      onNewExit: null,
      onSendOnChain: null,
      onRefresh: () async {},
      onDetails: (_) {},
    );

    await mountArk(tester, buildPage());
    expect(find.text('Start emergency exit'), findsNothing);
    expect(find.text('Send on-chain'), findsNothing);

    await mountArk(
      tester,
      buildPage(
        detail: const ArkExitDetailData(
          amount: '1,234 sats',
          status: 'Pending',
          tone: ArkExitTone.warning,
          unavailable: 'Unavailable',
          waiting: null,
          stale: null,
          claimTxid: null,
          steps: [],
        ),
      ),
    );
    expect(find.text('Done'), findsOneWidget);
  });
}
