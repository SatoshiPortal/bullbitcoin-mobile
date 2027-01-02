import 'dart:async';

import 'package:ark/ark.dart';
import 'package:bull_ark/src/domain/ark_failure.dart';
import 'package:bull_ark/src/domain/resolve_ark_movement_address_usecase.dart';
import 'package:bull_ark/src/presentation/ark_cubit.dart';
import 'package:bull_ark/src/views/ark_movement_details_view.dart';
import 'package:bull_ui/bull_ui.dart'
    show
        BullTextLink,
        BullAmountHero,
        BullAmountSign,
        BullAmount,
        BullButton,
        BullFeeSheet,
        BullIdentifierSheet,
        Column,
        Navigator,
        BullScaffold,
        bullShortIdentifier;
import 'package:bull_ark/src/ark_activity_list.dart';
import 'package:ark_pages/ark_pages.dart'
    show ArkActivityTile, ArkMovementDetailsPage;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show NavigatorState, Text;
import 'package:primitives/primitives.dart';
import 'package:sync/sync.dart';
import 'package:transactions_pages/transactions_pages.dart'
    show TransactionDetailsRowsList, TransactionDetailsViewRow;

import 'ark_account_view_test.dart'
    show Client, controller, screen, historical, button;
import 'ark_information_widget_test.dart' show app;
import 'ark_operations_test.dart' show account;

ArkSnapshot observed(
  List<ArkMovement> movements, {
  ArkAccountId? owner,
  bool stale = false,
  ArkSectionCompleteness completeness = ArkSectionCompleteness.unknown,
}) => ArkSnapshot(
  account: owner ?? account(),
  revision: 2,
  observedAt: DateTime.utc(2026, 11, 17),
  movements: movements,
  stale: stale,
  recovery: ArkRecoveryStatus.complete,
  vtxoCompleteness: completeness,
  renewal: ArkRenewalStatus.current,
);
ArkMovement movement({
  String id = 'record',
  String? txid,
  DateTime? time,
  ArkMovementKind kind = ArkMovementKind.payment,
  ArkMovementStatus status = ArkMovementStatus.unknown,
  Sats? amount,
  Sats? fee,
}) => ArkMovement(
  id: id,
  kind: kind,
  status: status,
  transactionId: txid,
  createdAt: time,
  amount: amount,
  fee: fee,
);
Future<void> frame(WidgetTester tester) async {
  await tester.pump();
  await tester.pump();
}

typedef Fact = ({String label, String? displayValue});

/// The facts of the open details page; none while no page is open.
List<List<Fact>> rows(WidgetTester tester) => [
  for (final list in find.byType(TransactionDetailsRowsList).evaluate())
    [
      for (final row in tester.widgetList<TransactionDetailsViewRow>(
        find.descendant(
          of: find.byWidget(list.widget),
          matching: find.byType(TransactionDetailsViewRow),
        ),
      ))
        (
          label: row.label,
          displayValue: switch (row.value) {
            Text(:final data) => data,
            BullTextLink(:final text) => text,
            _ => null,
          },
        ),
    ],
];
String? value(List<Fact> row, String label) =>
    row.singleWhere((i) => i.label == label).displayValue;

/// Opens each observed row's detail sheet in turn and returns its facts.
Future<List<List<Fact>>> details(
  WidgetTester tester, {
  Future<void> Function(int index)? inspect,
  int? skip,
}) async {
  final result = <List<Fact>>[];
  final count = find.byType(ArkActivityTile).evaluate().length;
  for (var i = 0; i < count; i++) {
    if (i == skip) continue;
    final tile = find.byType(ArkActivityTile).at(i);
    await tester.ensureVisible(tile);
    await tester.tap(tile);
    await tester.pumpAndSettle();
    result.addAll(rows(tester));
    await inspect?.call(i);
    tester.state<NavigatorState>(find.byType(Navigator).first).pop();
    await tester.pumpAndSettle();
  }
  return result;
}

void main() {
  for (final (locale, sign) in [('en', '-'), ('fi', '−')]) {
    testWidgets('an inferred Ark debit matches the wallet $locale sign', (
      tester,
    ) async {
      await tester.pumpWidget(
        app(
          BullScaffold(
            body: Column(
              children: [
                BullAmount.signedSats(-250, interactive: false),
                ArkActivityList(
                  movements: [
                    ArkMovement(
                      id: 'inferred-outgoing',
                      kind: ArkMovementKind.payment,
                      status: ArkMovementStatus.successful,
                      amount: Sats.fromInt(250),
                      sentTo: ['destination'],
                    ),
                  ],
                ),
              ],
            ),
          ),
          language: locale,
        ),
      );
      final tile = find.byType(ArkActivityTile);
      expect(find.text('${sign}250 sats'), findsNWidgets(2));
      await tester.tap(tile);
      await tester.pumpAndSettle();
      final hero = tester.widget<BullAmountHero>(find.byType(BullAmountHero));
      expect(hero.sign, BullAmountSign.debit);
    });
  }

  testWidgets('an unknown dated movement shows its status, not its time', (
    tester,
  ) async {
    await tester.pumpWidget(
      app(
        BullScaffold(
          body: ArkActivityList(
            movements: [movement(time: DateTime(2026, 12, 17, 19, 8))],
          ),
        ),
      ),
    );
    expect(find.text('Unknown'), findsOneWidget);
    expect(find.text('7:08 PM'), findsNothing);
  });

  testWidgets(
    'on-chain send history keeps debit, fee and address in both states',
    (tester) async {
      const address = 'bcrt1qExampleRecipient';
      for (final status in [
        ArkMovementStatus.pending,
        ArkMovementStatus.successful,
      ]) {
        await tester.pumpWidget(
          app(
            ArkMovementDetailsView(
              movement: ArkMovement(
                id: 'send',
                kind: ArkMovementKind.payment,
                direction: ArkMovementDirection.outgoing,
                status: status,
                amount: Sats.fromInt(7000),
                isOnchainSend: true,
                fee: Sats.fromInt(521),
                sentTo: [address],
              ),
            ),
          ),
        );
        final hero = tester.widget<BullAmountHero>(find.byType(BullAmountHero));
        expect(hero.amount, '7,000');
        expect(hero.sign, BullAmountSign.debit);
        expect(find.text(bullShortIdentifier(address)), findsOneWidget);
        expect(find.text('Fees'), findsOneWidget);
        await tester.tap(find.text('−521 sats'));
        await tester.pumpAndSettle();
        final sheet = tester.widget<BullFeeSheet>(find.byType(BullFeeSheet));
        expect(sheet.rows.single.value, '−521 sats');
        expect(sheet.total.label, 'Total fees');
        expect(sheet.total.value, '−521 sats');
        tester.state<NavigatorState>(find.byType(Navigator).first).pop();
        await tester.pumpAndSettle();
      }
    },
  );

  testWidgets('a sent payment names the invoice or the address it paid', (
    tester,
  ) async {
    for (final (paid, label) in [
      ('lnbcrt33u1p4n0p0jsp5p3n2p7vwmqjch2c9', 'Lightning invoice'),
      ('tark1pwh9vsmezqqpjy9akejayl2vvcse6he97rn', 'Address'),
    ]) {
      await tester.pumpWidget(
        app(
          ArkMovementDetailsView(
            movement: ArkMovement(
              id: 'send',
              kind: ArkMovementKind.payment,
              direction: ArkMovementDirection.outgoing,
              status: ArkMovementStatus.successful,
              amount: Sats.fromInt(3317),
              fee: Sats.fromInt(17),
              sentTo: [paid],
            ),
          ),
        ),
      );
      expect(find.text(label), findsOneWidget);
      expect(find.text(bullShortIdentifier(paid)), findsOneWidget);
    }
  });

  ArkMovement lightningReceive() => ArkMovement(
    id: 'receive',
    kind: ArkMovementKind.lightningReceive,
    direction: ArkMovementDirection.incoming,
    status: ArkMovementStatus.successful,
    amount: Sats.fromInt(2000),
    fee: Sats.zero,
    receivedOn: const ['lnbcrt20u1p4n066dsp5zs4v9gtcx5zp5nu0j3pnag4hgqqeduaua'],
    paymentHash: 'd3${'ab' * 31}',
    paymentPreimage: '02${'cd' * 31}',
    outputVtxoIds: ['${'f6' * 32}:0'],
    completedAt: DateTime.utc(2027, 1, 1, 18, 8),
  );

  testWidgets('a Lightning receive names its invoice, hash, preimage and '
      'VTXO', (tester) async {
    final received = lightningReceive();
    await tester.pumpWidget(app(ArkMovementDetailsView(movement: received)));
    for (final (label, value) in [
      ('Lightning invoice', received.receivedOn.single),
      ('Payment hash', received.paymentHash!),
      ('Preimage', received.paymentPreimage!),
      ('VTXO', received.outputVtxoIds.single),
    ]) {
      expect(find.text(label), findsOneWidget);
      expect(find.text(bullShortIdentifier(value)), findsOneWidget);
    }
    // Opened from history, it has no status view to return to.
    expect(find.text('PAYMENT RECEIVED'), findsNothing);
    expect(find.text('STATUS'), findsNothing);

    // The whole value opens from its row.
    await tester.tap(find.text(bullShortIdentifier(received.paymentHash!)));
    await tester.pumpAndSettle();
    expect(find.byType(BullIdentifierSheet), findsOneWidget);
  });

  testWidgets('an expiry payout names its transaction, wallets, block and '
      'VTXO', (tester) async {
    final txid = '53${'b8' * 31}', vtxo = '${'f6' * 32}:0';
    await tester.pumpWidget(
      app(
        ArkMovementDetailsView(
          movement: ArkMovement(
            id: 'payout',
            kind: ArkMovementKind.expiryPayout,
            direction: ArkMovementDirection.outgoing,
            status: ArkMovementStatus.successful,
            amount: Sats.fromInt(12992),
            completedAt: DateTime.utc(2027, 1, 2, 0, 42),
            transactionId: txid,
            expiryHeight: 33461,
            inputVtxoIds: [vtxo],
          ),
        ),
      ),
    );
    for (final text in [
      'Date',
      'Transaction ID',
      bullShortIdentifier(txid),
      'From wallet',
      'Ark',
      'To wallet',
      'Secure Bitcoin',
      'Expired',
      'Block 33461',
      'VTXO',
      bullShortIdentifier(vtxo),
    ]) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
  });

  testWidgets('a payment that just arrived opens on its status, details one '
      'tap away', (tester) async {
    var closed = 0;
    await tester.pumpWidget(
      app(
        ArkMovementDetailsView(
          movement: lightningReceive(),
          statusFirst: true,
          readPaymentAnimations: () async => true,
          onClose: () => closed++,
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('PAYMENT RECEIVED'), findsOneWidget);
    expect(find.text('LIGHTNING'), findsOneWidget);
    expect(find.text('Payment hash'), findsNothing);

    await tester.tap(find.text('DETAILS'));
    await tester.pump();
    expect(find.text('Payment hash'), findsOneWidget);

    await tester.tap(find.text('STATUS'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Payment hash'), findsNothing);
    expect(closed, 0);
  });

  testWidgets('with payment animations off, a payment that just arrived '
      'shows its details', (tester) async {
    await tester.pumpWidget(
      app(
        ArkMovementDetailsView(
          movement: lightningReceive(),
          statusFirst: true,
          readPaymentAnimations: () async => false,
          onClose: () {},
        ),
      ),
    );
    await tester.pump();
    expect(find.text('PAYMENT RECEIVED'), findsNothing);
    expect(find.text('Payment hash'), findsOneWidget);
    expect(find.text('STATUS'), findsNothing);
  });

  testWidgets('a Board shows its transaction, source, address and both fees', (
    tester,
  ) async {
    const txid =
        'f14516bf27a8f63b25d704eb32197af99f5ef7ee89de815654bdea80e0e643d8';
    const address = 'bcrt1pksuhdsqqmy2eejwndvg8eugyxfakvp53ne29alr5';
    for (final status in [
      ArkMovementStatus.pending,
      ArkMovementStatus.successful,
    ]) {
      await tester.pumpWidget(
        app(
          ArkMovementDetailsView(
            movement: ArkMovement(
              id: 'board',
              kind: ArkMovementKind.board,
              status: status,
              amount: Sats.fromInt(59880),
              fee: Sats.fromInt(120),
              networkFee: Sats.fromInt(17),
              transactionId: txid,
              receivedOn: [address],
            ),
          ),
        ),
      );
      final hero = tester.widget<BullAmountHero>(find.byType(BullAmountHero));
      expect(hero.amount, '59,880');
      expect(hero.sign, BullAmountSign.credit);
      expect(find.text(bullShortIdentifier(txid)), findsOneWidget);
      expect(find.text('To wallet'), findsOneWidget);
      expect(find.text('From Secure Bitcoin'), findsOneWidget);
      expect(find.text('−60,017 sats'), findsOneWidget);
      expect(find.text(bullShortIdentifier(address)), findsOneWidget);
      await tester.tap(find.text('−137 sats'));
      await tester.pumpAndSettle();
      final sheet = tester.widget<BullFeeSheet>(find.byType(BullFeeSheet));
      expect(
        [for (final row in sheet.rows) row.value],
        ['−17 sats', '−120 sats'],
      );
      expect(sheet.total.value, '−137 sats');
      expect(
        [for (final row in sheet.afterTotal) row.value],
        ['−60,017 sats', '59,880 sats'],
      );
      tester.state<NavigatorState>(find.byType(Navigator).first).pop();
      await tester.pumpAndSettle();
    }
  });

  testWidgets('a Board that was never funded shows no transaction or fee', (
    tester,
  ) async {
    await tester.pumpWidget(
      app(
        ArkMovementDetailsView(
          movement: ArkMovement(
            id: 'board',
            kind: ArkMovementKind.board,
            status: ArkMovementStatus.failed,
            amount: Sats.fromInt(0),
            fee: Sats.fromInt(120),
            networkFee: Sats.fromInt(17),
            transactionId: 'unsent-transaction',
          ),
        ),
      ),
    );
    expect(find.text('Fees'), findsNothing);
    expect(find.textContaining('Secure Bitcoin'), findsNothing);
    expect(find.text('Transaction ID'), findsNothing);
  });

  testWidgets('Ark txids share the full value from their sheet', (
    tester,
  ) async {
    const txid =
        '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef';
    final shared = <String>[];
    await tester.pumpWidget(
      app(
        ArkMovementDetailsView(
          movement: movement(txid: txid),
          shareIdentifier: (_, value) async {
            shared.add(value);
            return const Ok(null);
          },
        ),
      ),
    );
    await tester.tap(find.text(bullShortIdentifier(txid)));
    await tester.pumpAndSettle();
    expect(find.byType(BullIdentifierSheet), findsOneWidget);
    await tester.tap(find.widgetWithText(BullButton, 'SHARE'));
    expect(shared, [txid]);
  });

  testWidgets('Ark destinations open sheets only for on-chain addresses', (
    tester,
  ) async {
    const mainnet = '1BoatSLRHtKNngkdXEeobR76b53LETtpyT';
    const local = 'bcrt1qLocalAddressFixture';
    const invoice = 'lnbc1234567890exampleInvoice';
    const reference = 'tark1q000exampleReference';
    final copied = <String>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.arguments case {'text': final String text}
          when call.method == 'Clipboard.setData') {
        copied.add(text);
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    final resolve = ResolveArkMovementAddressUsecase(
      (value, network) async => switch ((value, network)) {
        (mainnet, BitcoinNetwork.mainnet) ||
        (local, BitcoinNetwork.regtest) => const Ok(null),
        _ => const Err(SyncInvalidAddressFailure()),
      },
    );
    for (final value in [mainnet, local, invoice, reference]) {
      await tester.pumpWidget(
        app(
          ArkMovementDetailsView(
            movement: ArkMovement(
              id: 'movement',
              kind: ArkMovementKind.exit,
              status: ArkMovementStatus.successful,
              sentTo: [value],
            ),
            resolveAddress: resolve,
          ),
        ),
      );
      await tester.tap(find.text(bullShortIdentifier(value)));
      await tester.pumpAndSettle();
      final sheet = find.byType(BullIdentifierSheet);
      if (value == mainnet || value == local) {
        final opened = tester.widget<BullIdentifierSheet>(sheet);
        expect(opened.value, value);
        expect(opened.onShare, isNotNull);
        expect(opened.onExplorer != null, value == mainnet);
        Navigator.of(tester.element(sheet)).pop();
        await tester.pumpAndSettle();
      } else {
        expect(sheet, findsNothing);
        await tester.pump(const Duration(seconds: 4));
      }
    }
    expect(copied, [invoice, reference]);
  });

  testWidgets('rows group by local day and expose kind, status and amount', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final client = Client()
      ..snapshot = Ok(
        observed([
          movement(
            id: 'boarded',
            kind: ArkMovementKind.board,
            status: ArkMovementStatus.successful,
            amount: Sats.fromInt(50000),
            time: DateTime(2025, 11, 4, 12),
          ),
          movement(id: 'undated', amount: Sats.fromInt(5000)),
        ]),
      );
    await tester.pumpWidget(app(screen(controller(client), [])));
    await frame(tester);
    expect(find.byType(ArkActivityTile), findsNWidgets(2));
    expect(find.text('NOVEMBER 4, 2025'), findsOneWidget);
    expect(find.text('DATE UNAVAILABLE'), findsOneWidget);
    expect(find.text('+50,000 sats'), findsOneWidget);
    expect(find.text('Board'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp(r'\bCompleted\b')), findsOneWidget);
    expect(rows(tester), isEmpty);
    handle.dispose();
  });
  testWidgets(
    'all kinds and statuses remain ordered observations with exact sats and no row actions',
    (tester) async {
      final data = [
        for (var i = 0; i < ArkMovementKind.values.length; i++)
          movement(
            id: i < 2 ? 'duplicate' : 'id-$i',
            kind: ArkMovementKind.values[i],
            status: ArkMovementStatus.values[i % 4],
            amount: Sats.fromInt(1000 + i),
            fee: Sats.fromInt(10 + i),
            txid: i == 0 ? 'supplied-public-txid' : null,
            time: i == 0
                ? DateTime.parse('2025-11-16T16:00:00+02:00')
                : i == 1
                ? DateTime.utc(2020)
                : null,
          ),
      ];
      final client = Client()..snapshot = Ok(observed(data));
      final calls = <String>[];
      await tester.pumpWidget(app(screen(controller(client), calls)));
      await frame(tester);
      expect(rows(tester), isEmpty);
      // A plain payment is named without inventing a direction.
      for (final label in [
        'Payment',
        'Board',
        'Renewal',
        'Exit',
        'Lightning',
        'Expiry payout',
        'Unknown',
      ]) {
        expect(find.text(label), findsWidgets);
      }
      // Unsettled movements stay on their day; only the row says Pending.
      expect(find.text('NOVEMBER 16, 2025'), findsOneWidget);
      expect(find.text('DATE UNAVAILABLE'), findsOneWidget);
      // An exit opens its own page instead.
      const exit = 3;
      expect(data[exit].kind, ArkMovementKind.exit);
      final actual = await details(
        tester,
        skip: exit,
        inspect: (i) async {
          final hero = tester.widget<BullAmountHero>(
            find.byType(BullAmountHero),
          );
          expect(hero.amount, '1,00$i');
          expect(
            hero.status,
            ['Pending', 'Completed', 'Failed', 'Unknown'][i % 4],
          );
          if (i == 0) {
            await tester.tap(
              find.text(bullShortIdentifier('supplied-public-txid')),
            );
            await tester.pumpAndSettle();
            expect(
              tester
                  .widget<BullIdentifierSheet>(find.byType(BullIdentifierSheet))
                  .value,
              'supplied-public-txid',
            );
            tester.state<NavigatorState>(find.byType(Navigator).first).pop();
            await tester.pumpAndSettle();
          }
        },
      );
      data.removeAt(exit);
      expect(actual, hasLength(data.length));
      for (var i = 0; i < data.length; i++) {
        final row = actual[i];
        final incoming = switch (data[i].kind) {
          ArkMovementKind.board || ArkMovementKind.lightningReceive => true,
          _ => false,
        };
        expect(row.any((item) => item.label.startsWith('Amount ')), isFalse);
        // Exits pay on-chain, which Bark does not record as a movement fee.
        // A Board arrives in Ark, but the user paid its fees.
        final board = data[i].kind == ArkMovementKind.board;
        final feeShown =
            board || (!incoming && data[i].kind != ArkMovementKind.exit);
        expect(row.any((item) => item.label == 'Fees'), feeShown);
        if (feeShown) {
          expect(
            value(row, 'Fees'),
            '${board ? '−' : ''}${data[i].fee!.value} sats',
          );
        }
        if (board) expect(value(row, 'From wallet'), 'Secure Bitcoin');
        expect(value(row, incoming ? 'To wallet' : 'From wallet'), 'Ark');
        final txid = row.where((item) => item.label == 'Transaction ID');
        expect(txid, i == 0 ? hasLength(1) : isEmpty);
        // Only a settled movement's own time is shown; none is invented.
        expect(row.any((item) => item.label == 'Date'), false);
        expect(row.any((item) => item.label == 'Confirmation time'), false);
      }
      expect(client.calls, ['read']);
      expect(calls, isEmpty);
      expect(
        tester.widgetList<BullButton>(find.byType(BullButton)),
        hasLength(2),
      );
      expect(find.text('No transactions yet.'), findsNothing);
    },
  );
  testWidgets(
    'missing fields are unavailable, not zero or snapshot observation time',
    (tester) async {
      final client = Client()
        ..snapshot = Ok(
          observed([
            movement(id: '', txid: ''),
            movement(id: '   ', txid: '   ', fee: Sats.fromInt(0)),
          ]),
        );
      await tester.pumpWidget(app(screen(controller(client), [])));
      await frame(tester);
      final actual = await details(
        tester,
        inspect: (_) async {
          expect(find.byType(ArkMovementDetailsPage), findsOneWidget);
          expect(find.byType(BullAmountHero), findsNothing);
        },
      );
      expect(actual, hasLength(2));
      for (final row in actual) {
        // Blank IDs, unavailable amounts and zero fees are omitted.
        for (final label in [
          'Transaction ID',
          'Amount received',
          'Date',
          'Fees',
        ]) {
          expect(row.any((item) => item.label == label), false);
        }
      }
      expect(find.text('2026-11-17T00:00:00.000Z'), findsNothing);
    },
  );
  for (final stale in [false, true]) {
    for (final complete in [false, true]) {
      testWidgets(
        'empty history is unavailable stale=$stale completeVtxos=$complete even after complete recovery',
        (tester) async {
          final client = Client()
            ..snapshot = Ok(
              observed(
                [],
                stale: stale,
                completeness: complete
                    ? ArkSectionCompleteness.complete
                    : ArkSectionCompleteness.unknown,
              ),
            );
          await tester.pumpWidget(app(screen(controller(client), [])));
          await frame(tester);
          expect(find.text('No transactions yet.'), findsOneWidget);
          expect(
            find.text('No items in this observed inventory.'),
            findsNothing,
          );
          expect(rows(tester), isEmpty);
          expect(client.calls, ['read']);
        },
      );
    }
  }
  testWidgets(
    'failed refresh keeps stale=false activity explicitly historical and funded-off protective',
    (tester) async {
      final client = Client()
        ..snapshot = Ok(observed([movement()]))
        ..pass = const Err(ArkUnavailableFailure());
      final cubit = controller(client);
      final calls = <String>[];
      await tester.pumpWidget(app(screen(cubit, calls, enabled: false)));
      await frame(tester);
      await cubit.refresh();
      await frame(tester);
      expect((cubit.state as ArkViewFailed).lastObserved?.stale, false);
      expect(find.text(historical), findsOneWidget);
      expect(find.byType(ArkActivityTile), findsOneWidget);
      for (final label in ['SEND', 'RECEIVE']) {
        expect(button(tester, label).disabled, true);
        button(tester, label).onPressed();
      }
      expect(calls, isEmpty);
      expect(client.calls, ['read', 'sync']);
    },
  );
  for (final failed in [false, true]) {
    testWidgets(
      'foreign activity is suppressed in failed=$failed observations',
      (tester) async {
        final client = Client()..snapshot = Ok(observed([movement()]));
        final cubit = controller(client);
        await tester.pumpWidget(app(screen(cubit, [])));
        await frame(tester);
        final original = account();
        final foreign = observed(
          [movement(id: 'foreign')],
          owner: ArkAccountId(
            parent: original.parent,
            network: original.network,
            serverIdentity: 'foreign',
          ),
        );
        cubit.emit(
          failed
              ? ArkViewFailed(
                  const ArkServiceUnavailableFailure(),
                  lastObserved: foreign,
                )
              : ArkObserved(foreign),
        );
        await frame(tester);
        expect(find.byType(ArkActivityTile), findsNothing);
        expect(find.text('foreign'), findsNothing);
        expect(find.text('No transactions yet.'), findsNothing);
      },
    );
  }
  testWidgets(
    'rebound owner never displays late old account rows while new read is pending',
    (tester) async {
      final oldReply = Completer<Result<ArkSnapshot, ArkWalletFailure>>();
      final newReply = Completer<Result<ArkSnapshot, ArkWalletFailure>>();
      final a = controller(Client()..readReply = oldReply);
      final b = controller(Client()..readReply = newReply);
      await tester.pumpWidget(app(screen(a, [])));
      await frame(tester);
      await tester.pumpWidget(app(screen(b, [])));
      await frame(tester);
      oldReply.complete(
        Ok(
          observed([movement(id: 'old-private-row', amount: Sats.fromInt(66))]),
        ),
      );
      await frame(tester);
      expect(find.byType(ArkActivityTile), findsNothing);
      newReply.complete(
        Ok(observed([movement(id: 'current-row', amount: Sats.fromInt(77))])),
      );
      await frame(tester);
      final current = await details(
        tester,
        inspect: (_) async {
          expect(
            tester.widget<BullAmountHero>(find.byType(BullAmountHero)).amount,
            '77',
          );
        },
      );
      expect(current, hasLength(1));
      expect(find.text('66 sats'), findsNothing);
      expect(a.isClosed, false);
      expect(b.isClosed, false);
    },
  );

  testWidgets('pulling down on open details shows the settled payment', (
    tester,
  ) async {
    ArkMovement payment(ArkMovementStatus status) => ArkMovement(
      id: 'payment',
      kind: ArkMovementKind.payment,
      direction: ArkMovementDirection.outgoing,
      status: status,
      amount: Sats.fromInt(700),
    );
    final client = Client()
      ..snapshot = Ok(observed([payment(ArkMovementStatus.pending)]))
      ..pass = Ok(
        ArkPassOutcome(
          snapshot: observed([payment(ArkMovementStatus.successful)]),
        ),
      );
    await tester.pumpWidget(app(screen(controller(client), [])));
    await frame(tester);
    await tester.tap(find.byType(ArkActivityTile));
    await tester.pumpAndSettle();
    BullAmountHero hero() => tester.widget(find.byType(BullAmountHero));
    expect(hero().status, 'Pending');
    await tester.fling(find.byType(BullAmountHero), const Offset(0, 400), 1000);
    await tester.pumpAndSettle();
    expect(hero().status, 'Completed');
  });

  testWidgets('a pending renewal reads like a pending app transaction', (
    tester,
  ) async {
    final client = Client()
      ..snapshot = Ok(
        observed([
          ArkMovement(
            id: 'renewal',
            kind: ArkMovementKind.renewal,
            status: ArkMovementStatus.pending,
            amount: Sats.fromInt(80000),
            fee: Sats.fromInt(1048),
            sentTo: ['tark1qpendingdestinationaddress00'],
          ),
        ]),
      );
    await tester.pumpWidget(app(screen(controller(client), [])));
    await frame(tester);
    final row = (await details(
      tester,
      inspect: (_) async {
        expect(
          tester.widget<BullAmountHero>(find.byType(BullAmountHero)).amount,
          '80,000',
        );
        await tester.tap(find.text('1,048 sats'));
        await tester.pumpAndSettle();
        final sheet = tester.widget<BullFeeSheet>(find.byType(BullFeeSheet));
        expect(sheet.afterTotal.single.value, '78,952 sats');
        tester.state<NavigatorState>(find.byType(Navigator).first).pop();
        await tester.pumpAndSettle();
      },
    )).single;
    expect(row.map((item) => item.label), ['From wallet', 'Address', 'Fees']);
    expect(
      row.singleWhere((item) => item.label == 'Address').displayValue,
      bullShortIdentifier('tark1qpendingdestinationaddress00'),
    );
  });

  testWidgets('a completed board reads like a received app transaction', (
    tester,
  ) async {
    final client = Client()
      ..snapshot = Ok(
        observed([
          ArkMovement(
            id: 'board',
            kind: ArkMovementKind.board,
            status: ArkMovementStatus.successful,
            amount: Sats.fromInt(50000),
            fee: Sats.zero,
            transactionId: 'board-funding-txid',
            receivedOn: ['tark1qboardreceivedonaddress0000'],
            createdAt: DateTime.utc(2026, 11, 20, 9),
            completedAt: DateTime.utc(2026, 11, 20, 10),
          ),
        ]),
      );
    await tester.pumpWidget(app(screen(controller(client), [])));
    await frame(tester);
    final row = (await details(
      tester,
      inspect: (_) async {
        final hero = tester.widget<BullAmountHero>(find.byType(BullAmountHero));
        expect(hero.amount, '50,000');
        expect(hero.sign, BullAmountSign.credit);
      },
    )).single;
    expect(row.map((item) => item.label), [
      'Date',
      'Transaction ID',
      'To wallet',
      'From wallet',
      'Address',
    ]);
  });

  testWidgets('days read Today and Yesterday, then dates', (tester) async {
    final now = DateTime.now();
    final client = Client()
      ..snapshot = Ok(
        observed([
          movement(
            id: 'today',
            status: ArkMovementStatus.pending,
            amount: Sats.fromInt(1),
            time: now,
          ),
          movement(
            id: 'yesterday',
            status: ArkMovementStatus.successful,
            amount: Sats.fromInt(2),
            time: DateTime(now.year, now.month, now.day - 1, 12),
          ),
          movement(
            id: 'earlier',
            status: ArkMovementStatus.successful,
            amount: Sats.fromInt(3),
            time: DateTime(now.year - 1, 3, 5, 12),
          ),
        ]),
      );
    await tester.pumpWidget(app(screen(controller(client), [])));
    await frame(tester);
    expect(find.text('TODAY'), findsOneWidget);
    expect(find.text('YESTERDAY'), findsOneWidget);
    expect(find.text('MARCH 5, ${now.year - 1}'), findsOneWidget);
    // The pending movement is listed under Today, its row saying Pending.
    expect(find.text('Pending'), findsOneWidget);
  });

  testWidgets('an expired VTXO the server paid out is listed and explained', (
    tester,
  ) async {
    final client = Client()
      ..snapshot = Ok(
        ArkSnapshot(
          account: account(),
          revision: 2,
          observedAt: DateTime.now(),
          tipHeight: 300,
          vtxos: [
            ArkVtxo(
              id: 'expired',
              amount: Sats.fromInt(29940),
              expiryHeight: 299,
              state: ArkVtxoState.spent,
              payout: ArkExpiryPayout.pending,
              payoutAt: DateTime.now(),
            ),
          ],
          recovery: ArkRecoveryStatus.complete,
          renewal: ArkRenewalStatus.current,
        ),
      );
    await tester.pumpWidget(app(screen(controller(client), [])));
    await frame(tester);
    expect(find.text('Expiry payout'), findsOneWidget);
    expect(find.text('Pending'), findsOneWidget);
    final row = (await details(
      tester,
      inspect: (_) async {
        expect(
          tester.widget<BullAmountHero>(find.byType(BullAmountHero)).amount,
          '29,940',
        );
        expect(
          tester.widget<BullAmountHero>(find.byType(BullAmountHero)).status,
          'Pending',
        );
        expect(
          find.text('Expired, being paid out to your Bitcoin wallet'),
          findsOneWidget,
        );
      },
    )).single;
    expect(row.map((item) => item.label), [
      'From wallet',
      'To wallet',
      'Expired',
      'VTXO',
    ]);
  });

  testWidgets('a Board left before funding is not listed', (tester) async {
    final client = Client()
      ..snapshot = Ok(
        observed([
          movement(
            id: 'abandoned',
            kind: ArkMovementKind.board,
            status: ArkMovementStatus.failed,
            amount: Sats.zero,
            time: DateTime(2026, 11, 4, 12),
          ),
          movement(
            id: 'boarded',
            kind: ArkMovementKind.board,
            status: ArkMovementStatus.successful,
            amount: Sats.fromInt(29670),
            time: DateTime(2026, 11, 4, 13),
          ),
          movement(
            id: 'failed-with-funds',
            kind: ArkMovementKind.board,
            status: ArkMovementStatus.failed,
            amount: Sats.fromInt(19670),
            time: DateTime(2026, 11, 4, 14),
          ),
        ]),
      );
    await tester.pumpWidget(app(screen(controller(client), [])));
    await frame(tester);
    expect(find.byType(ArkActivityTile), findsNWidgets(2));
    expect(find.text('0 sats'), findsNothing);
    expect(find.text('+29,670 sats'), findsOneWidget);
    // A failed Board that moved funds stays visible.
    expect(find.text('19,670 sats'), findsOneWidget);
  });
}
