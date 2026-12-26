import 'package:ark_pages/ark_pages.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'ark_test_app.dart';

ArkVtxoDetailsPage _page({
  int sats = 125000,
  bool hidden = false,
  DateTime? createdAt,
  VoidCallback? onRenew,
  bool refreshMissed = false,
  ArkVtxoCosigners? cosigners,
}) => ArkVtxoDetailsPage(
  data: ArkVtxoDetailsData(
    id: 'atlas-vtxo',
    anchor: 'atlas-anchor',
    sats: BigInt.from(sats),
    hidden: hidden,
    tone: ArkVtxoDetailTone.expiring,
    state: ArkVtxoStateKind.spendable,
    renewing: false,
    expiryHeight: 720,
    blocksLeft: 288,
    renewalThresholdBlocks: 1008,
    createdAt: createdAt,
    warning: null,
    canRenew: true,
    refreshMissed: refreshMissed,
    cosigners: cosigners,
  ),
  onBack: () {},
  onRenew: onRenew,
);

void main() {
  testWidgets('co-signers read as a warning until they are confirmed', (
    tester,
  ) async {
    final note = find.textContaining('rely on the Ark server alone');
    for (final (cosigners, text) in [
      (ArkVtxoCosigners.awaiting, 'Not confirmed yet'),
      (ArkVtxoCosigners.unmet, 'Too few signed'),
      (ArkVtxoCosigners.invalid, 'Invalid proof'),
    ]) {
      await mountArk(tester, BullScaffold(body: _page(cosigners: cosigners)));
      expect(find.text(text), findsOneWidget);
      expect(note, findsOneWidget);
    }
    await mountArk(
      tester,
      BullScaffold(body: _page(cosigners: ArkVtxoCosigners.met)),
    );
    expect(find.text('Confirmed'), findsOneWidget);
    expect(note, findsNothing);
    await mountArk(tester, BullScaffold(body: _page()));
    expect(find.text('Co-signers'), findsNothing);
  });

  testWidgets('a missed renewal is a warning', (tester) async {
    await mountArk(tester, BullScaffold(body: _page(refreshMissed: true)));
    expect(find.textContaining('missed a scheduled renewal'), findsOneWidget);
  });

  testWidgets('hidden VTXO amounts show the placeholder', (tester) async {
    await mountArk(tester, BullScaffold(body: _page(hidden: true)));
    expect(find.text('••••'), findsWidgets);
    expect(find.textContaining('125'), findsNothing);
  });

  testWidgets('the creation date follows the app language', (tester) async {
    await mountArk(
      tester,
      BullScaffold(body: _page(createdAt: DateTime(2026, 7, 14, 9, 30))),
      locale: const Locale('it'),
    );
    expect(find.textContaining('luglio 2026'), findsOneWidget);
  });

  for (final locale in arkAmountLocales) {
    testWidgets('the amount keeps ASCII digits in $locale', (tester) async {
      await mountArk(
        tester,
        BullScaffold(body: _page(sats: 1234567)),
        locale: locale,
      );
      expect(
        find.textContaining(arkExpectedGrouping(locale, 1234567)),
        findsOneWidget,
      );
    });
  }

  testWidgets('the VTXO detail exposes its resolved warning and renew action', (
    tester,
  ) async {
    var requests = 0;
    await mountArk(
      tester,
      BullScaffold(body: _page(onRenew: () => requests++)),
    );

    expect(find.text('125,000 sats'), findsOneWidget);
    expect(
      find.text(
        'Less than 1008 blocks left. Renew now so this VTXO does not expire.',
      ),
      findsOneWidget,
    );
    final renew = find.bySemanticsLabel('Renew');
    expect(renew, findsOneWidget);
    await tester.tap(renew);
    expect(requests, 1);
  });

  testWidgets('a VTXO identifier opens its sheet and copies the full value', (
    tester,
  ) async {
    const id =
        '9f52dc08b371f4336f78a772bcf470ace23ae13404617ddcc0ade751a4074ef1:0';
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
    await mountArk(
      tester,
      BullScaffold(
        body: ArkVtxoDetailsPage(
          data: ArkVtxoDetailsData(
            id: id,
            anchor: null,
            sats: BigInt.from(125000),
            hidden: false,
            tone: ArkVtxoDetailTone.active,
            state: ArkVtxoStateKind.spendable,
            renewing: false,
            expiryHeight: 720,
            blocksLeft: 288,
            renewalThresholdBlocks: 1008,
            createdAt: null,
            warning: null,
            canRenew: false,
          ),
          onBack: () {},
          onRenew: null,
        ),
      ),
    );

    await tester.tap(find.bySemanticsLabel('VTXO ID: 9f52dc08…4ef1:0'));
    await tester.pumpAndSettle();
    expect(find.byType(BullIdentifierSheet), findsOneWidget);
    expect(find.text(id), findsOneWidget);
    await tester.tap(
      find.byWidgetPredicate(
        (widget) => widget is BullButton && widget.label == 'Copy',
      ),
    );
    expect(clipboard, [id]);
    await tester.pump();
    expect(find.text('VTXO ID copied'), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
  });
}
