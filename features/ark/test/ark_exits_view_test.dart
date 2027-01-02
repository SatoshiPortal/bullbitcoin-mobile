import 'dart:async';

import 'package:ark/ark.dart';
import 'package:ark_pages/ark_pages.dart' show ArkExitSteps, ArkExitStepState;
import 'package:bull_ark/src/views/ark_exits_view.dart';
import 'package:bull_ui/bull_ui.dart'
    show
        BullAmount,
        BullButton,
        BullDetailsTable,
        BullDetailsTableItem,
        BullIdentifierSheet,
        BullPaymentPhase,
        BullPaymentTransition,
        BullPullableBody,
        BullRefreshIndicator,
        BullTextLink,
        SizedBox,
        ValueKey,
        VoidCallback,
        bullShortIdentifier;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart'
    show
        Builder,
        CustomScrollView,
        GestureDetector,
        MaterialPageRoute,
        Navigator,
        Offset,
        Text;
import 'package:primitives/primitives.dart';

import 'ark_information_widget_test.dart' show app;
import 'ark_operations_test.dart' show account;

ArkExit exitRow({
  String id = 'shared',
  ArkExitStatus status = ArkExitStatus.claimable,
  int? height = 99,
  String? txid = 'observed-txid',
}) => ArkExit(
  id: id,
  amount: Sats.fromInt(1234),
  status: status,
  claimableHeight: height,
  claimTxid: txid,
);
ArkSnapshot view({
  ArkAccountId? owner,
  bool stale = false,
  int? tip = 100,
  ArkRecoveryStatus recovery = ArkRecoveryStatus.complete,
  ArkExitStatus exits = ArkExitStatus.claimable,
  List<ArkExit>? rows,
  bool online = false,
}) => ArkSnapshot(
  account: owner ?? account(),
  revision: 2,
  observedAt: DateTime.utc(2026, 11, 16),
  stale: stale,
  tipHeight: tip,
  recovery: recovery,
  exits: exits,
  exitDetails: rows ?? [exitRow()],
  vtxoCompleteness: ArkSectionCompleteness.unknown,
  serverInfo: online
      ? ArkServerInfo(
          publicKey: 'public-server-key',
          minimumBoard: Sats.fromInt(1200),
          maximumVtxo: Sats.fromInt(800000),
          boardConfirmations: 3,
          roundIntervalSeconds: 10,
          vtxoLifetimeBlocks: 4320,
        )
      : null,
);

class Harness {
  ArkSnapshot snapshot;
  int exits = 0, sends = 0, refreshes = 0;
  final bool withSend;
  final Sats? waitingForFunds;
  final bool stuck, unreached;
  final ArkExitFees? feesToApprove;
  final String? initialExit;
  final approved = <Sats>[];
  final renewed = <List<String>>[];

  /// The payment animation preference; the tests of the page keep it off.
  final Future<bool> Function()? readAnimations;
  Harness(
    this.snapshot, {
    this.withSend = false,
    this.waitingForFunds,
    this.feesToApprove,
    this.initialExit,
    this.stuck = false,
    this.unreached = false,
    this.readAnimations = _off,
  });
  static Future<bool> _off() async => false;
  ArkExitsView get screen => ArkExitsView(
    snapshot: snapshot,
    initialExit: initialExit,
    onReviewExit: () => exits++,
    onSendOnChain: withSend ? () => sends++ : null,
    onRenew: (ids) async {
      renewed.add(ids);
      return true;
    },
    waitingForFunds: waitingForFunds,
    feesToApprove: feesToApprove,
    onApproveFees: (total) async {
      approved.add(total);
      return const Ok(null);
    },
    stuck: stuck,
    unreached: unreached,
    onRefresh: () => refreshes++,
    readPaymentAnimations: readAnimations,
  );
  bool get untouched => exits == 0;
}

List<BullButton> buttons(WidgetTester tester) =>
    tester.widgetList<BullButton>(find.byType(BullButton)).toList();
BullButton button(WidgetTester tester, String label) =>
    tester.widget<BullButton>(find.widgetWithText(BullButton, label));
List<BullDetailsTableItem> items(WidgetTester tester) => [
  for (final table in tester.widgetList<BullDetailsTable>(
    find.byType(BullDetailsTable),
  ))
    ...table.items.whereType<BullDetailsTableItem>(),
];

/// The rows of the exits card.
Finder exitRows() => find.byWidgetPredicate((widget) {
  final key = widget.key;
  return key is ValueKey<String> && key.value.startsWith('exit-row-');
});

Future<void> openDetail(WidgetTester tester, [int index = 0]) async {
  final tile = exitRows().at(index);
  await tester.ensureVisible(tile);
  await tester.tap(tile);
  await tester.pump();
}

/// Pull-to-refresh is the list's refresh entry, as on the app's wallets.
VoidCallback pullToRefresh(WidgetTester tester) {
  final onRefresh = tester
      .widget<BullRefreshIndicator>(find.byType(BullRefreshIndicator))
      .onRefresh;
  return () => onRefresh();
}

void main() {
  for (final (name, initial) in [
    ('opened on an exit from outside, Back leaves the page', 'shared'),
    ('opened on the list, Back from an exit returns to the list', null),
  ]) {
    testWidgets(name, (tester) async {
      await tester.pumpWidget(
        app(
          Builder(
            builder: (context) => GestureDetector(
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => ArkExitsView(
                    snapshot: view(),
                    initialExit: initial,
                    onReviewExit: () {},
                    readPaymentAnimations: Harness._off,
                  ),
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      if (initial == null) await openDetail(tester);
      await tester.pumpAndSettle();
      expect(exitRows(), findsNothing);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(
        find.byType(ArkExitsView),
        initial == null ? findsOneWidget : findsNothing,
      );
      if (initial == null) expect(exitRows(), findsOneWidget);
    });
  }

  testWidgets('exit details keep the refresh button and the parallax pull', (
    tester,
  ) async {
    var refreshes = 0;
    await tester.pumpWidget(
      app(
        ArkExitsView(
          snapshot: view(),
          onReviewExit: () {},
          onRefresh: () => refreshes++,
          readPaymentAnimations: Harness._off,
        ),
      ),
    );
    await openDetail(tester);
    expect(find.byTooltip('Refresh'), findsNothing);
    final body = find.byType(BullPullableBody);
    expect(body, findsOneWidget);
    final pull = tester.widget<BullPullableBody>(body);
    expect(pull.slowPlane, isNotNull);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, 420));
    await tester.pumpAndSettle();
    expect(refreshes, 1);
  });

  testWidgets('exit rows open a detail view without advancing anything', (
    tester,
  ) async {
    final h = Harness(view(rows: [exitRow(status: ArkExitStatus.submitted)]));
    await tester.pumpWidget(app(h.screen));
    expect(find.byType(BullDetailsTable), findsNothing);
    expect(find.text('Claiming'), findsOneWidget);
    await openDetail(tester);
    expect(find.text('observed-txid'), findsOneWidget);
    expect(find.byType(ArkExitSteps), findsOneWidget);
    expect(h.untouched, true);
    expect(find.textContaining('confirmed'), findsNothing);
    expect(find.textContaining('automatically'), findsNothing);
    expect(
      find.text('Claim transaction sent. Waiting for confirmation.'),
      findsOneWidget,
    );
  });

  testWidgets('claimed exits stay listed as history, grouped as started', (
    tester,
  ) async {
    final claimTxid = 'c' * 64;
    ArkOperation op(String id, ArkOperationKind kind) => ArkOperation(
      id: id,
      kind: kind,
      status: kind == ArkOperationKind.claim
          ? ArkOperationStatus.succeeded
          : ArkOperationStatus.pending,
      chainSource: Uri.parse('http://localhost:3000'),
      configGeneration: 1,
      actualIds: const ['first', 'second'],
      claimRecovery: kind == ArkOperationKind.claim
          ? ArkClaimRecovery(
              txid: claimTxid,
              destination: 'bcrt1qdestination',
              net: Sats.fromInt(1900),
              fee: Sats.fromInt(100),
            )
          : null,
    );
    final snapshot = ArkSnapshot(
      account: account(),
      revision: 2,
      observedAt: DateTime.utc(2026, 11, 16),
      tipHeight: 100,
      // Bark no longer lists an exit once it is claimed.
      exits: ArkExitStatus.none,
      vtxos: [
        for (final id in ['first', 'second'])
          ArkVtxo(
            id: id,
            amount: Sats.fromInt(1000),
            expiryHeight: 500,
            state: ArkVtxoState.exited,
          ),
      ],
      operations: [
        op('start', ArkOperationKind.emergencyExit),
        op('claim', ArkOperationKind.claim),
      ],
      movements: [
        for (final (i, id) in ['first', 'second'].indexed)
          ArkMovement(
            id: '$i',
            kind: ArkMovementKind.exit,
            status: ArkMovementStatus.successful,
            direction: ArkMovementDirection.unknown,
            amount: Sats.fromInt(1000),
            fee: Sats.zero,
            createdAt: DateTime(2026, 11, 14, 9),
            completedAt: DateTime(2026, 11, 15, 10, i),
            inputVtxoIds: [id],
          ),
      ],
    );
    await tester.pumpWidget(app(Harness(snapshot).screen));
    expect(find.text('No emergency exits'), findsNothing);
    // One entry for the two VTXOs exited together, with their total.
    expect(find.text('Claimed'), findsOneWidget);
    expect(find.text('2,000 sats'), findsOneWidget);
    await openDetail(tester);
    expect(find.textContaining(claimTxid.substring(0, 6)), findsWidgets);
    expect(find.text('Amount received'), findsOneWidget);
    expect(find.text('1,900 sats'), findsOneWidget);
    expect(find.text('Completed'), findsOneWidget);
    expect(find.textContaining('10:01'), findsOneWidget);
  });

  testWidgets('opened on an exit with new fees to accept, it asks at once', (
    tester,
  ) async {
    final row = exitRow(status: ArkExitStatus.pending, height: null);
    final h = Harness(
      view(rows: [row]),
      initialExit: row.id,
      feesToApprove: ArkExitFees(
        due: const [],
        remaining: Sats.fromInt(9000),
        accepted: Sats.fromInt(2000),
      ),
    );
    await tester.pumpWidget(app(h.screen));
    await tester.pumpAndSettle();
    expect(find.text('Approve new fees'), findsOneWidget);
    expect(h.approved, isEmpty);
    await tester.tap(find.text('APPROVE'));
    await tester.pumpAndSettle();
    expect(h.approved, [Sats.fromInt(9000)]);
    expect(find.text('Approve new fees'), findsNothing);
  });

  testWidgets('an exit waiting for fees says how much to add', (tester) async {
    final h = Harness(
      view(rows: [exitRow(status: ArkExitStatus.pending, height: null)]),
      waitingForFunds: Sats.fromInt(4000),
    );
    await tester.pumpWidget(app(h.screen));
    const message = 'Add at least 4,000 sats to your Secure Bitcoin wallet';
    expect(find.textContaining(message), findsOneWidget);
    await openDetail(tester);
    expect(find.textContaining(message), findsOneWidget);
  });

  testWidgets('fees that went up are reviewed and approved', (tester) async {
    final h = Harness(
      view(rows: [exitRow(status: ArkExitStatus.pending, height: null)]),
      feesToApprove: ArkExitFees(
        due: const [],
        remaining: Sats.fromInt(8975),
        accepted: Sats.fromInt(2985),
        paid: Sats.fromInt(825),
      ),
    );
    await tester.pumpWidget(app(h.screen));
    const message = 'Your emergency exit is paused';
    expect(find.textContaining(message), findsOneWidget);
    await tester.tap(find.text('REVIEW NEW FEES'));
    await tester.pumpAndSettle();
    expect(find.text('2,985 sats'), findsOneWidget);
    expect(find.text('825 sats'), findsOneWidget);
    expect(find.text('9,800 sats'), findsOneWidget);
    await tester.tap(find.text('CANCEL'));
    await tester.pumpAndSettle();
    expect(h.approved, isEmpty);
    await tester.tap(find.text('REVIEW NEW FEES'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('APPROVE'));
    await tester.pumpAndSettle();
    expect(h.approved, [Sats.fromInt(9800)]);
    expect(find.text('APPROVE'), findsNothing);
    await openDetail(tester);
    expect(find.textContaining(message), findsOneWidget);
  });

  testWidgets('an exit that keeps failing says what to check', (tester) async {
    final h = Harness(
      view(rows: [exitRow(status: ArkExitStatus.pending, height: null)]),
      stuck: true,
    );
    await tester.pumpWidget(app(h.screen));
    const message = 'Your emergency exit could not continue.';
    expect(find.textContaining(message), findsOneWidget);
    await openDetail(tester);
    expect(find.textContaining(message), findsOneWidget);
  });

  for (final (name, vtxos) in [
    ('several VTXOs', ['a', 'b']),
    ('one VTXO', ['a']),
  ]) {
    testWidgets('an exit while the server is online warns first: $name', (
      tester,
    ) async {
      final seen = view(online: true);
      final h = Harness(
        ArkSnapshot(
          account: seen.account,
          revision: 1,
          observedAt: seen.observedAt,
          tipHeight: 100,
          exits: ArkExitStatus.none,
          recovery: ArkRecoveryStatus.complete,
          vtxoCompleteness: ArkSectionCompleteness.complete,
          stale: false,
          serverInfo: seen.serverInfo,
          vtxos: [
            for (final id in vtxos)
              ArkVtxo(
                id: id,
                amount: Sats.fromInt(1000),
                expiryHeight: 500,
                state: ArkVtxoState.spendable,
              ),
          ],
        ),
      );
      await tester.pumpWidget(app(h.screen));
      Future<void> start() async {
        button(tester, 'START EMERGENCY EXIT').onPressed();
        await tester.pumpAndSettle();
      }

      await start();
      expect(find.text('The Ark server is online'), findsOneWidget);
      expect(find.textContaining('Just testing?'), findsOneWidget);
      button(tester, 'CANCEL').onPressed();
      await tester.pumpAndSettle();
      expect(h.exits, 0);
      expect(h.renewed, isEmpty);
      await start();
      if (vtxos.length > 1) {
        button(tester, 'RENEW VTXOS FIRST').onPressed();
        await tester.pumpAndSettle();
        expect(h.renewed, [vtxos]);
        expect(h.exits, 0);
        await start();
      } else {
        expect(find.text('RENEW VTXOS FIRST'), findsNothing);
      }
      button(tester, 'CONTINUE ANYWAY').onPressed();
      await tester.pumpAndSettle();
      expect(h.exits, 1);
    });
  }

  testWidgets('nothing missing shows no funds message', (tester) async {
    final h = Harness(view(rows: [exitRow(status: ArkExitStatus.pending)]));
    await tester.pumpWidget(app(h.screen));
    expect(find.textContaining('Secure Bitcoin wallet'), findsNothing);
  });

  testWidgets('detail back returns to the list instead of leaving', (
    tester,
  ) async {
    final h = Harness(view());
    await tester.pumpWidget(app(h.screen));
    await openDetail(tester);
    expect(find.text('DONE'), findsOneWidget);
    await tester.tap(find.byTooltip('Back'));
    await tester.pump();
    expect(find.text('DONE'), findsNothing);
    expect(find.bySemanticsLabel('Start emergency exit'), findsOneWidget);
    expect(h.untouched, true);
  });

  testWidgets(
    'refresh is passive until requested and cannot cross an account replacement',
    (tester) async {
      var refreshes = 0;
      final h = Harness(view());
      await tester.pumpWidget(
        app(
          ArkExitsView(
            snapshot: h.snapshot,
            onReviewExit: () {},
            onRefresh: () => refreshes++,
          ),
        ),
      );
      expect(refreshes, 0);
      final refresh = pullToRefresh(tester);
      refresh();
      expect(refreshes, 1);
      final original = account();
      await tester.pumpWidget(
        app(
          ArkExitsView(
            snapshot: view(
              owner: ArkAccountId(
                parent: original.parent,
                network: original.network,
                serverIdentity: 'other',
              ),
            ),
            onReviewExit: () {},
          ),
        ),
      );
      refresh();
      expect(refreshes, 1);
    },
  );
  testWidgets('read-only detail shows explicit sats and exact copy metadata', (
    tester,
  ) async {
    final h = Harness(view());
    await tester.pumpWidget(app(h.screen));
    expect(h.untouched, true);
    await openDetail(tester);
    expect(find.text('−1,234'), findsOneWidget);
    expect(find.text('Claim transaction'), findsOneWidget);
    expect(find.text('Ready to claim'), findsWidgets);
    expect(
      tester
          .widgetList<BullTextLink>(find.byType(BullTextLink))
          .map((link) => link.copyValue),
      contains('observed-txid'),
    );
    expect(h.untouched, true);
  });
  testWidgets(
    'old callbacks cannot cross account/server with identical row ID',
    (tester) async {
      final a = Harness(view());
      await tester.pumpWidget(app(a.screen));
      final old = [for (final b in buttons(tester)) b.onPressed];
      await openDetail(tester);
      old.addAll([for (final b in buttons(tester)) b.onPressed]);
      final original = account();
      final b = Harness(
        view(
          owner: ArkAccountId(
            parent: original.parent,
            network: original.network,
            serverIdentity: 'different-server',
          ),
        ),
      );
      await tester.pumpWidget(app(b.screen));
      // The replaced account closes the detail view.
      expect(find.text('DONE'), findsNothing);
      for (final callback in old) {
        callback();
      }
      expect(a.untouched, true);
      expect(b.untouched, true);
    },
  );
  for (final recovery in [
    ArkRecoveryStatus.unknown,
    ArkRecoveryStatus.incomplete,
    ArkRecoveryStatus.failed,
  ]) {
    testWidgets(
      'fresh protective review remains available with recovery $recovery',
      (tester) async {
        final h = Harness(view(recovery: recovery));
        await tester.pumpWidget(app(h.screen));
        for (final button in buttons(tester)) {
          expect(button.disabled, false);
          button.onPressed();
        }
        expect(h.exits, 1);
      },
    );
  }
  for (final invalid in [
    view(stale: true),
    view(tip: null),
    view(exits: ArkExitStatus.unknown),
    view(exits: ArkExitStatus.failed),
  ]) {
    testWidgets(
      'old and rendered review callbacks refuse unavailable exit observation ${invalid.stale}/${invalid.tipHeight}/${invalid.exits}',
      (tester) async {
        final h = Harness(view());
        await tester.pumpWidget(app(h.screen));
        final old = [for (final b in buttons(tester)) b.onPressed];
        await openDetail(tester);
        old.addAll([for (final b in buttons(tester)) b.onPressed]);
        h.snapshot = invalid;
        await tester.pumpWidget(app(h.screen));
        expect(find.text('−1,234'), findsOneWidget);
        for (final callback in old) {
          callback();
        }
        // Done only closes the detail; every action stays refused.
        for (final button in buttons(tester).where((b) => b.label != 'Done')) {
          expect(button.disabled, true);
          button.onPressed();
        }
        await tester.tap(find.byTooltip('Back'));
        await tester.pump();
        expect(find.text('1,234 sats'), findsOneWidget);
        for (final button in buttons(tester)) {
          expect(button.disabled, true);
          button.onPressed();
        }
        expect(h.untouched, true);
      },
    );
  }
  testWidgets('VTXOs exited together show as one exit', (tester) async {
    final h = Harness(
      ArkSnapshot(
        account: account(),
        revision: 2,
        observedAt: DateTime.utc(2026, 11, 16),
        tipHeight: 100,
        exits: ArkExitStatus.pending,
        exitDetails: [
          exitRow(id: 'first', status: ArkExitStatus.claimable, height: 90),
          exitRow(id: 'second', status: ArkExitStatus.pending, height: null),
          exitRow(id: 'alone', status: ArkExitStatus.claimable),
        ],
        operations: [
          ArkOperation(
            id: 'started-together',
            kind: ArkOperationKind.emergencyExit,
            status: ArkOperationStatus.pending,
            chainSource: Uri.parse('http://localhost:3000'),
            configGeneration: 1,
            actualIds: const ['first', 'second'],
          ),
        ],
      ),
    );
    await tester.pumpWidget(app(h.screen));
    // Two blocks: the pair and the one started on its own.
    expect(exitRows(), findsNWidgets(2));
    expect(find.text('2,468 sats'), findsOneWidget);
    expect(find.text('2 VTXOs'), findsOneWidget);
    // The pair is as far along as its slower member.
    expect(
      find.bySemanticsLabel('2,468 sats, Pending. Show details'),
      findsOneWidget,
    );
    // Tapping the pair opens it as one exit.
    await tester.tap(find.text('2,468 sats'));
    await tester.pump();
    expect(find.byType(ArkExitSteps), findsOneWidget);
    expect(find.text('−2,468'), findsOneWidget);
  });

  testWidgets('a claimable exit is claimed by the app: nothing to press', (
    tester,
  ) async {
    final h = Harness(view());
    await tester.pumpWidget(app(h.screen));
    await openDetail(tester);
    expect(find.text('Review claim'), findsNothing);
    expect(find.text('DONE'), findsOneWidget);
    expect(find.textContaining('by itself while it’s open'), findsOneWidget);
  });

  testWidgets('a claim already sent reads Claiming before Bark catches up', (
    tester,
  ) async {
    final h = Harness(
      ArkSnapshot(
        account: account(),
        revision: 2,
        observedAt: DateTime.utc(2026, 11, 16),
        tipHeight: 100,
        exits: ArkExitStatus.claimable,
        exitDetails: [exitRow()],
        operations: [
          ArkOperation(
            id: 'claim',
            kind: ArkOperationKind.claim,
            status: ArkOperationStatus.pending,
            chainSource: Uri.parse('http://localhost:3000'),
            configGeneration: 1,
            actualIds: const ['shared'],
          ),
        ],
      ),
    );
    await tester.pumpWidget(app(h.screen));
    expect(find.text('Claiming'), findsOneWidget);
    expect(find.text('Ready to claim'), findsNothing);
    await openDetail(tester);
    expect(
      find.text('Claim transaction sent. Waiting for confirmation.'),
      findsOneWidget,
    );
  });

  testWidgets('offline shows the last observed exits with a grey note', (
    tester,
  ) async {
    // Last observed: no exits. Offline keeps showing that, never an error.
    await tester.pumpWidget(
      app(
        Harness(view(rows: [], stale: true, exits: ArkExitStatus.none)).screen,
      ),
    );
    expect(find.text('No emergency exits'), findsOneWidget);
    expect(find.textContaining('Last observed data'), findsOneWidget);
    expect(find.text('Couldn’t confirm your emergency exits'), findsNothing);
    expect(find.text('Try again'), findsNothing);
    // Last observed: an exit. Offline keeps listing it.
    await tester.pumpWidget(
      app(Harness(view(stale: true, exits: ArkExitStatus.pending)).screen),
    );
    expect(exitRows(), findsWidgets);
    expect(find.text('No emergency exits'), findsNothing);
    // A summary that saw an exit without its rows claims neither state.
    for (final partial in [
      view(rows: [], exits: ArkExitStatus.unknown),
      view(rows: [], exits: ArkExitStatus.pending),
    ]) {
      await tester.pumpWidget(app(Harness(partial).screen));
      expect(find.text('No emergency exits'), findsNothing);
      expect(find.text('Couldn’t confirm your emergency exits'), findsNothing);
    }
  });
  testWidgets(
    'missing height and txid remain unavailable without copy default',
    (tester) async {
      await tester.pumpWidget(
        app(Harness(view(rows: [exitRow(height: null, txid: null)])).screen),
      );
      await openDetail(tester);
      // Nothing to copy and no invented height.
      expect(
        items(tester).where((i) => i.label == 'Claim transaction'),
        isEmpty,
      );
      expect(find.textContaining('Ready to claim at block'), findsNothing);
    },
  );
  testWidgets('a long claim transaction id shows on one line, copies whole', (
    tester,
  ) async {
    const txid =
        '9f2c4b7a1e0d3c5b8a6f4e2d1c0b9a8f7e6d5c4b3a291807f6e5d4c3b2a19087';
    final clipboard = <String>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.arguments case {'text': final String value}
          when call.method == 'Clipboard.setData') {
        clipboard.add(value);
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    await tester.pumpWidget(
      app(
        Harness(
          view(
            rows: [exitRow(status: ArkExitStatus.claimed, txid: txid)],
          ),
        ).screen,
      ),
    );
    await openDetail(tester);
    final short = find.text(bullShortIdentifier(txid));
    expect(short, findsOneWidget);
    expect(find.text(txid), findsNothing);
    await tester.tap(short);
    await tester.pumpAndSettle();
    final sheet = tester.widget<BullIdentifierSheet>(
      find.byType(BullIdentifierSheet),
    );
    expect(sheet.value, txid);
    expect(sheet.splitTransactionId, isTrue);
    await tester.tap(
      find.byWidgetPredicate(
        (widget) => widget is BullButton && widget.label == 'Copy',
      ),
    );
    await tester.pump();
    expect(clipboard, [txid]);
    await tester.pump(const Duration(seconds: 4));
  });
  testWidgets('an unrolled exit waits out its delay, counting blocks', (
    tester,
  ) async {
    final h = Harness(
      view(
        exits: ArkExitStatus.pending,
        rows: [exitRow(status: ArkExitStatus.pending, height: 244)],
      ),
    );
    await tester.pumpWidget(app(h.screen));
    await openDetail(tester);
    expect(find.text('144 blocks left'), findsOneWidget);
    expect(find.textContaining('block 244'), findsNothing);
    final steps = tester.widget<ArkExitSteps>(find.byType(ArkExitSteps)).steps;
    expect(steps.map((s) => s.state), [
      ArkExitStepState.done,
      ArkExitStepState.done,
      ArkExitStepState.current,
      ArkExitStepState.upcoming,
    ]);
    expect(find.text('Exit transactions completed'), findsOneWidget);
    expect(find.text('Continue exit'), findsNothing);
  });
  testWidgets('an exit still unrolling says the app moves it forward', (
    tester,
  ) async {
    final h = Harness(
      view(
        exits: ArkExitStatus.pending,
        rows: [exitRow(status: ArkExitStatus.pending, height: null)],
      ),
    );
    await tester.pumpWidget(app(h.screen));
    await openDetail(tester);
    final steps = tester.widget<ArkExitSteps>(find.byType(ArkExitSteps)).steps;
    expect(steps.map((s) => s.state), [
      ArkExitStepState.done,
      ArkExitStepState.current,
      ArkExitStepState.upcoming,
      ArkExitStepState.upcoming,
    ]);
    // The app moves a started exit forward by itself: nothing to press.
    expect(find.text('Continue exit'), findsNothing);
    expect(
      find.textContaining('broadcasts the next transactions by itself'),
      findsOneWidget,
    );
  });
  testWidgets('stale pending exit does not count blocks from an old tip', (
    tester,
  ) async {
    await tester.pumpWidget(
      app(
        Harness(
          view(
            stale: true,
            exits: ArkExitStatus.pending,
            rows: [exitRow(status: ArkExitStatus.pending, height: 244)],
          ),
        ).screen,
      ),
    );
    await openDetail(tester);
    expect(find.textContaining('blocks left'), findsNothing);
    expect(find.text('Waiting for the exit delay to pass.'), findsOneWidget);
    expect(find.textContaining('block 244'), findsNothing);
  });
  testWidgets('failed and unknown exits get no invented stages', (
    tester,
  ) async {
    for (final status in [ArkExitStatus.failed, ArkExitStatus.unknown]) {
      await tester.pumpWidget(app(const SizedBox.shrink()));
      await tester.pumpWidget(
        app(Harness(view(rows: [exitRow(status: status)])).screen),
      );
      await openDetail(tester);
      expect(find.byType(ArkExitSteps), findsNothing);
      expect(
        find.text(
          status == ArkExitStatus.failed
              ? 'This exit needs attention. Refresh, and contact support if it stays this way.'
              : 'The state of this exit is unknown. Refresh to check again.',
        ),
        findsOneWidget,
      );
    }
  });
  group('payment animation view', () {
    Harness animated(ArkExitStatus status, {Future<bool> Function()? read}) =>
        Harness(
          view(rows: [exitRow(status: status)]),
          readAnimations: read,
        );

    for (final amountsKnown in [false, true]) {
      testWidgets(
        'a claimed VTXO group shows only an observed amount ($amountsKnown)',
        (tester) async {
          const ids = ['first', 'second'];
          final harness = Harness(
            ArkSnapshot(
              account: account(),
              revision: 2,
              observedAt: DateTime.utc(2026, 11, 16),
              exits: ArkExitStatus.none,
              vtxos: [
                if (amountsKnown)
                  for (final id in ids)
                    ArkVtxo(
                      id: id,
                      amount: Sats.fromInt(1000),
                      expiryHeight: 500,
                      state: ArkVtxoState.exited,
                    ),
              ],
              operations: [
                ArkOperation(
                  id: 'start',
                  kind: ArkOperationKind.emergencyExit,
                  status: ArkOperationStatus.pending,
                  chainSource: Uri.parse('http://localhost:3000'),
                  configGeneration: 1,
                  actualIds: ids,
                ),
                ArkOperation(
                  id: 'claim',
                  kind: ArkOperationKind.claim,
                  status: ArkOperationStatus.succeeded,
                  chainSource: Uri.parse('http://localhost:3000'),
                  configGeneration: 1,
                  actualIds: ids,
                  claimRecovery: ArkClaimRecovery(
                    txid: 'c' * 64,
                    destination: 'bcrt1qdestination',
                    net: Sats.fromInt(1900),
                    fee: Sats.fromInt(100),
                  ),
                ),
              ],
            ),
            readAnimations: () async => true,
          );
          await tester.pumpWidget(app(harness.screen));
          await tester.pumpAndSettle();
          expect(exitRows(), findsOneWidget);
          expect(find.text('2 VTXOs'), findsOneWidget);
          expect(find.text('Claimed'), findsOneWidget);
          await openDetail(tester);
          await tester.pumpAndSettle();
          final scene = find.byType(BullPaymentTransition);
          final transition = tester.widget<BullPaymentTransition>(scene);
          expect(transition.phase, BullPaymentPhase.success);
          expect(transition.fiat, isNull);
          expect(
            find.descendant(of: scene, matching: find.text('0')),
            findsNothing,
          );
          expect(
            find.descendant(of: scene, matching: find.text('1,900')),
            findsNothing,
          );
          expect(
            find.descendant(of: scene, matching: find.text('2,000')),
            amountsKnown ? findsOneWidget : findsNothing,
          );
          expect(
            find.descendant(of: scene, matching: find.text('SATS')),
            amountsKnown ? findsOneWidget : findsNothing,
          );
          expect(
            transition.amount,
            amountsKnown
                ? isA<BullAmount>().having(
                    (amount) => amount.magnitude,
                    'observed total',
                    Sats.fromInt(2000),
                  )
                : isNull,
          );
        },
      );
    }

    testWidgets('opens on the full-screen status, details one tap away', (
      tester,
    ) async {
      final h = animated(ArkExitStatus.pending);
      await tester.pumpWidget(app(h.screen));
      await tester.pump();
      await openDetail(tester);
      expect(find.byType(BullPaymentTransition), findsOneWidget);
      expect(
        tester
            .widget<BullPaymentTransition>(find.byType(BullPaymentTransition))
            .amount,
        isA<BullAmount>().having(
          (amount) => amount.magnitude,
          'exit amount',
          Sats.fromInt(1234),
        ),
      );
      expect(find.text('DETAILS'), findsOneWidget);
      expect(find.text('STATUS'), findsNothing);
      expect(find.byType(ArkExitSteps), findsNothing);
      expect(find.text('DONE'), findsNothing);

      await tester.tap(find.text('DETAILS'));
      await tester.pump();
      expect(find.byType(BullPaymentTransition), findsNothing);
      expect(find.byType(ArkExitSteps), findsNothing);
      expect(find.text('DONE'), findsOneWidget);
      expect(find.text('STATUS'), findsOneWidget);

      await tester.tap(find.text('STATUS'));
      await tester.pump();
      expect(find.byType(BullPaymentTransition), findsOneWidget);
      expect(find.byType(ArkExitSteps), findsNothing);
    });

    testWidgets('the counterpart action is pinned on both views', (
      tester,
    ) async {
      final h = animated(ArkExitStatus.pending);
      await tester.pumpWidget(app(h.screen));
      await tester.pump();
      await openDetail(tester);
      expect(find.byType(BullPaymentTransition), findsOneWidget);
      final details = find.text('DETAILS');
      final status = find.text('STATUS');
      final onStatus = tester.getRect(details);

      await tester.tap(details);
      await tester.pump();
      expect(tester.getRect(status).bottom, closeTo(onStatus.bottom, 8));

      await tester.tap(status);
      await tester.pump();
      expect(tester.getRect(details), onStatus);
    });

    testWidgets('a failed exit has an animation phase, so it has both views', (
      tester,
    ) async {
      final h = animated(ArkExitStatus.failed);
      await tester.pumpWidget(app(h.screen));
      await tester.pump();
      await openDetail(tester);
      expect(find.byType(BullPaymentTransition), findsOneWidget);
      expect(find.text('DETAILS'), findsOneWidget);
    });

    testWidgets('an unknown exit shows its details alone', (tester) async {
      final h = animated(ArkExitStatus.unknown);
      await tester.pumpWidget(app(h.screen));
      await tester.pump();
      await openDetail(tester);
      expect(find.byType(BullPaymentTransition), findsNothing);
      expect(find.text('STATUS'), findsNothing);
      expect(find.text('DONE'), findsOneWidget);
    });

    testWidgets('animations off shows the details alone', (tester) async {
      final h = animated(ArkExitStatus.pending, read: () async => false);
      await tester.pumpWidget(app(h.screen));
      await tester.pump();
      await openDetail(tester);
      expect(find.byType(BullPaymentTransition), findsNothing);
      expect(find.text('STATUS'), findsNothing);
      expect(find.byType(ArkExitSteps), findsOneWidget);
    });

    testWidgets('an unread preference shows details, then the status', (
      tester,
    ) async {
      final read = Completer<bool>();
      final h = animated(ArkExitStatus.pending, read: () => read.future);
      await tester.pumpWidget(app(h.screen));
      await openDetail(tester);
      expect(find.byType(BullPaymentTransition), findsNothing);
      expect(find.text('STATUS'), findsNothing);
      expect(find.byType(ArkExitSteps), findsOneWidget);

      read.complete(true);
      await tester.pump();
      await tester.pump();
      expect(find.byType(BullPaymentTransition), findsOneWidget);
      expect(find.text('DETAILS'), findsOneWidget);
    });

    testWidgets('a failing preference read keeps animations on', (
      tester,
    ) async {
      final h = animated(
        ArkExitStatus.pending,
        read: () async => throw StateError('unreadable'),
      );
      await tester.pumpWidget(app(h.screen));
      await tester.pump();
      await openDetail(tester);
      expect(find.byType(BullPaymentTransition), findsOneWidget);
    });

    testWidgets('back closes the detail once, from either view', (
      tester,
    ) async {
      final h = animated(ArkExitStatus.pending);
      await tester.pumpWidget(app(h.screen));
      await tester.pump();

      await openDetail(tester);
      expect(find.byType(BullPaymentTransition), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(find.byType(BullPaymentTransition), findsNothing);
      expect(find.bySemanticsLabel('Start emergency exit'), findsOneWidget);

      await openDetail(tester);
      await tester.tap(find.text('DETAILS'));
      await tester.pump();
      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(find.byType(ArkExitSteps), findsNothing);
      expect(find.bySemanticsLabel('Start emergency exit'), findsOneWidget);
      // Reopened, the exit opens on its status again.
      await openDetail(tester);
      expect(find.byType(BullPaymentTransition), findsOneWidget);
      expect(h.untouched, true);
    });
  });
  testWidgets('claimed exit offers Done back to the list', (tester) async {
    final h = Harness(view(rows: [exitRow(status: ArkExitStatus.claimed)]));
    await tester.pumpWidget(app(h.screen));
    await openDetail(tester);
    expect(find.text('Funds claimed on-chain.'), findsOneWidget);
    await tester.tap(find.text('DONE'));
    await tester.pump();
    expect(find.byType(ArkExitSteps), findsNothing);
    expect(h.untouched, true);
  });
  testWidgets('exit rows and steps are named in the semantics tree', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      app(
        Harness(
          view(rows: [exitRow(status: ArkExitStatus.pending, height: null)]),
        ).screen,
      ),
    );
    expect(
      find.bySemanticsLabel('1,234 sats, Pending. Show details'),
      findsOneWidget,
    );
    await openDetail(tester);
    expect(
      find.bySemanticsLabel(
        RegExp(r'^Unrolling exit transactions, In progress'),
      ),
      findsOneWidget,
    );
    semantics.dispose();
  });
  testWidgets('send on-chain link is named and only shown when wired', (
    tester,
  ) async {
    await tester.pumpWidget(app(Harness(view()).screen));
    expect(find.text('SEND ON-CHAIN'), findsNothing);
    final h = Harness(view(), withSend: true);
    await tester.pumpWidget(app(h.screen));
    await tester.tap(find.text('SEND ON-CHAIN'));
    expect(h.sends, 1);
    expect(h.untouched, true);
  });
  testWidgets('the server banner shows whether the server answers', (
    tester,
  ) async {
    final answers = Harness(view(online: true));
    await tester.pumpWidget(app(answers.screen));
    expect(find.text('Ark server is online'), findsOneWidget);
    expect(answers.refreshes, 0);
    await tester.pumpWidget(app(Harness(view(), unreached: true).screen));
    expect(find.text('Ark server is offline'), findsOneWidget);
  });
  testWidgets('out-of-date data is refreshed before the server is called '
      'offline', (tester) async {
    final h = Harness(view(online: true, stale: true));
    await tester.pumpWidget(app(h.screen));
    await tester.pump();
    expect(find.text('Loading Ark…'), findsOneWidget);
    expect(find.text('Ark server is offline'), findsNothing);
    expect(h.refreshes, 1);
  });
  testWidgets('hidden amounts stay hidden in rows and detail', (tester) async {
    await tester.pumpWidget(
      app(Harness(view()).screen, amountPreferences: null),
    );
    expect(find.text('1,234 sats'), findsNothing);
    await openDetail(tester);
    expect(find.text('1,234 sats'), findsNothing);
    expect(find.textContaining('1,234'), findsNothing);
  });
  testWidgets(
    'all typed statuses are explicitly localized in English and French',
    (tester) async {
      final rows = [
        for (final status in ArkExitStatus.values)
          exitRow(id: status.name, status: status),
      ];
      for (final language in ['en', 'fr']) {
        await tester.pumpWidget(
          app(Harness(view(rows: rows)).screen, language: language),
        );
        final statuses = language == 'en'
            ? {
                'Unknown',
                'No exit observed',
                'Pending',
                'Ready to claim',
                'Claiming',
                'Claimed',
                'Canceled',
                'Failed',
              }
            : {
                'Inconnu',
                'Aucune sortie observée',
                'En attente',
                'Prêt à récupérer',
                'Récupération',
                'Récupéré',
                'Annulée',
                'Échec',
              };
        for (final status in statuses) {
          expect(find.text(status), findsOneWidget);
        }
      }
    },
  );
  testWidgets('captured callbacks refuse after disposal', (tester) async {
    final h = Harness(view());
    await tester.pumpWidget(app(h.screen));
    final old = [for (final b in buttons(tester)) b.onPressed];
    await openDetail(tester);
    old.addAll([for (final b in buttons(tester)) b.onPressed]);
    await tester.pumpWidget(app(Harness(view()).screen, language: 'fr'));
    // Replace the whole screen type, rather than merely updating its account.
    await tester.pumpWidget(app(const SizedBox.shrink()));
    for (final callback in old) {
      callback();
    }
    expect(h.untouched, true);
  });
}
