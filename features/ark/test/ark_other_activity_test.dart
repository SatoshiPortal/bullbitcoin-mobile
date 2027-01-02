import 'package:ark/ark.dart';
import 'package:bitcoin_price/testing.dart';
import 'package:bull_ark/src/ark_home_exit_warning.dart';
import 'package:bull_ark/src/ark_other_activity.dart';
import 'package:bull_ark/src/domain/ark_exit_groups.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart';
import 'package:transactions/transactions.dart';

import 'ark_information_widget_test.dart' show app;
import 'ark_operations_test.dart' show account;

ArkSnapshot _snapshot({
  List<ArkMovement> movements = const [],
  List<ArkExit> exits = const [],
}) => ArkSnapshot(
  account: account(),
  revision: 1,
  observedAt: DateTime.utc(2026, 11, 16),
  movements: movements,
  exitDetails: exits,
  operations: [
    ArkOperation(
      id: 'start',
      kind: ArkOperationKind.emergencyExit,
      status: ArkOperationStatus.succeeded,
      chainSource: Uri.parse('http://esplora.example'),
      configGeneration: 1,
      actualIds: const ['a', 'b'],
    ),
  ],
);

ArkMovement _movement(
  ArkMovementKind kind, {
  ArkMovementDirection direction = ArkMovementDirection.unknown,
  ArkMovementStatus status = ArkMovementStatus.successful,
}) => ArkMovement(
  id: kind.name,
  kind: kind,
  status: status,
  direction: direction,
  amount: Sats.fromInt(5000),
  createdAt: DateTime.utc(2026, 11, 16),
  transactionId: 'tx-${kind.name}',
);

void main() {
  testWidgets('Activity gets the payments, not the automatic renewals', (
    tester,
  ) async {
    final opened = <ArkMovementKind>[];
    final seen = arkActivity(
      _snapshot(
        movements: [
          _movement(
            ArkMovementKind.lightningReceive,
            direction: ArkMovementDirection.incoming,
          ),
          _movement(
            ArkMovementKind.payment,
            direction: ArkMovementDirection.outgoing,
          ),
          _movement(ArkMovementKind.board, status: ArkMovementStatus.pending),
          _movement(ArkMovementKind.renewal),
        ],
      ),
      onOpen: (_, movement) => opened.add(movement.kind),
    );
    await tester.pumpWidget(
      MultiBlocProvider(
        providers: [BitcoinPriceFixture.prices()],
        child: app(
          Material(
            child: Builder(
              builder: (context) => ListView(
                children: [
                  for (final entry in seen)
                    entry.row(
                      context,
                      flow: entry.flow,
                      labels: const [],
                      showDivider: false,
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(seen.map((e) => (e.flow, e.at == null)), [
      (OtherActivityFlow.incoming, false),
      (OtherActivityFlow.outgoing, false),
      (OtherActivityFlow.own, true),
    ]);
    expect(seen.last.transactionId, 'tx-board');
    expect(find.textContaining(RegExp('^Ark · ')), findsNWidgets(2));
    await tester.tap(find.text('BTC → Ark · Pending'));
    expect(opened, [ArkMovementKind.board]);
  });

  testWidgets('without Ark, Activity gets nothing', (tester) async {
    await tester.pumpWidget(
      app(
        ArkOtherActivity(
          host: null,
          builder: (_, activity) => Text('${activity.length} rows'),
        ),
      ),
    );
    expect(find.text('0 rows'), findsOneWidget);
  });

  testWidgets('home shows one notice for VTXOs exited together', (
    tester,
  ) async {
    ArkExit part(String id, ArkExitStatus status, {int? height}) => ArkExit(
      id: id,
      amount: Sats.fromInt(1000),
      status: status,
      claimableHeight: height,
    );
    final notices = arkExitNotices(
      _snapshot(
        exits: [
          part('a', ArkExitStatus.pending, height: 120),
          part('b', ArkExitStatus.pending),
          part('over', ArkExitStatus.claimed),
        ],
      ),
    );
    await tester.pumpWidget(app(Material(child: Column(children: notices))));
    await tester.pumpAndSettle();
    expect(find.byType(ArkHomeExitNotice), findsOneWidget);
    expect(find.textContaining('2,000'), findsOneWidget);
  });

  test('the warning opens the exit that still has to confirm', () {
    ArkExit part(String id, {int? height}) => ArkExit(
      id: id,
      amount: Sats.fromInt(1000),
      status: ArkExitStatus.pending,
      claimableHeight: height,
    );
    final snapshot = _snapshot(
      exits: [part('delay', height: 120), part('fees')],
    );
    expect(
      arkExitGroups(snapshot).length,
      2,
      reason: 'two exits, not one group',
    );
    expect(arkExitToContinue(snapshot), 'fees');
  });

  testWidgets('home says what an exit needs from the user', (tester) async {
    final account = _snapshot(exits: const []).account;
    for (final (:needed, :feesWentUp, :text) in [
      (
        needed: Sats.fromInt(2115),
        feesWentUp: false,
        text: 'Add at least 2,115 sats',
      ),
      (needed: null, feesWentUp: true, text: 'Network fees went up'),
      (needed: null, feesWentUp: false, text: 'Tap to see what to do'),
    ]) {
      await tester.pumpWidget(
        app(
          Material(
            child: ArkHomeExitWarning(
              attention: (
                account: account,
                needed: needed,
                feesWentUp: feesWentUp,
              ),
              exit: 'a',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining(text), findsOneWidget);
    }
  });
}
