import 'package:bull_ui/pages.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _address = 'bc1qar0srrr7xfkvy5l643lydnw9re59gtzzwf5mdq';
const _uri = 'bitcoin:$_address?amount=0.001';

Future<void> _pump(
  WidgetTester tester,
  Widget child, {
  bool showAmounts = false,
}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(
        extensions: testBullExtensions,
        textTheme: testBullTypography.toTextTheme(),
      ),
      localizationsDelegates: bullUiLocalizationsDelegates,
      home: showAmounts
          ? BullAmountScope(
              snapshot: const BullAmountSnapshot(
                unit: .sats,
                hideAmounts: false,
                isReady: true,
              ),
              writeUnit: (_) async => true,
              child: child,
            )
          : child,
    ),
  );
  await tester.pump();
}

void _testSemantics(
  String description,
  Future<void> Function(WidgetTester) body,
) {
  testWidgets(description, (tester) async {
    final semantics = tester.ensureSemantics();
    try {
      await body(tester);
    } finally {
      semantics.dispose();
    }
  });
}

void main() {
  _testSemantics('receive actions announce their names, values and state', (
    tester,
  ) async {
    final amount = TextEditingController(text: '100000');
    addTearDown(amount.dispose);
    var enlarged = 0;
    var opened = 0;
    var copied = 0;
    var advanced = 0;
    var back = 0;
    String? selected;
    await _pump(
      tester,
      ReceiveScaffoldPage(
        title: 'Receive',
        onBack: () => back++,
        loading: false,
        networkSelection: ReceiveNetworkPage(
          labels: const {'Bitcoin', 'Lightning'},
          selectedLabel: 'Bitcoin',
          onSelected: (label) => selected = label,
        ),
        child: ReceiveQrPage(
          isLightning: false,
          qrPayload: _uri,
          enlargeLabel: 'Enlarge the QR code',
          addressLabel: 'Address',
          addressText: _address,
          copyAddressLabel: 'Copy',
          address: const Text('bc1qar0s…mdq'),
          onEnlarge: () => enlarged++,
          onOpenAddress: () => opened++,
          onCopyAddress: () => copied++,
          amountLabel: 'Amount',
          amountInput: BullAmountInput(
            canonicalUnit: .sats,
            amountController: amount,
            emptyEquivalent: 'Optional',
            framed: true,
          ),
          advancedSettings: BullSettingsEntryTile(
            label: 'Advanced settings',
            summary: 'Bitcoin wallet',
            onPressed: () => advanced++,
          ),
        ),
      ),
    );

    final primary = find.bySemanticsLabel('Enlarge the QR code');
    expect(primary, findsOneWidget);
    expect(
      tester.getSemantics(primary),
      matchesSemantics(
        label: 'Enlarge the QR code',
        isButton: true,
        hasEnabledState: true,
        isEnabled: true,
        hasTapAction: true,
      ),
    );
    expect(tester.widget<BullQrCode>(find.byType(BullQrCode)).data, _uri);
    expect(
      tester.getSemantics(find.bySemanticsLabel('Receive')),
      isSemantics(label: 'Receive', isHeader: true),
    );
    final bitcoin = tester.getSemantics(find.bySemanticsLabel('Bitcoin'));
    expect(
      bitcoin.getSemanticsData().flagsCollection.isSelected.toBoolOrNull(),
      isTrue,
    );
    expect(
      tester.getSemantics(find.byType(EditableText)).label,
      contains('Amount sats'),
    );
    await tester.tap(primary);
    await tester.tap(find.bySemanticsLabel('Lightning'));
    await tester.tap(find.byTooltip('Back'));
    await tester.tap(find.bySemanticsLabel('Advanced settings'));
    expect((enlarged, selected, back, advanced), (1, 'Lightning', 1, 1));

    final address = find.bySemanticsLabel('Address');
    expect(address, findsOneWidget);
    final node = tester.getSemantics(address);
    expect(
      node,
      matchesSemantics(
        label: 'Address',
        value: _address,
        isButton: true,
        isFocusable: true,
        hasTapAction: true,
        hasLongPressAction: true,
        customActions: const [CustomSemanticsAction(label: 'Copy')],
        children: [],
      ),
    );
    final actions = node.getSemanticsData().customSemanticsActionIds;
    final copy = actions
        ?.map(CustomSemanticsAction.getAction)
        .singleWhere((action) => action?.label == 'Copy');
    expect(copy, isNotNull);
    if (copy != null) {
      final owner = node.owner;
      owner?.performAction(
        node.id,
        SemanticsAction.customAction,
        CustomSemanticsAction.getIdentifier(copy),
      );
    }
    await tester.tap(address);
    expect((opened, copied), (1, 1));

    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
  });

  _testSemantics('a pending request announces that enlarging is unavailable', (
    tester,
  ) async {
    await _pump(
      tester,
      Scaffold(
        body: ReceiveQrPage(
          isLightning: false,
          qrPayload: '',
          enlargeLabel: 'Enlarge the QR code',
          addressLabel: 'Address',
          addressText: '',
          copyAddressLabel: 'Copy',
          address: const SizedBox.shrink(),
          onOpenAddress: () {},
          onCopyAddress: () {},
        ),
      ),
    );
    expect(find.byType(BullShimmerBox), findsOneWidget);
    expect(
      tester.getSemantics(find.bySemanticsLabel('Enlarge the QR code')),
      matchesSemantics(
        label: 'Enlarge the QR code',
        isButton: true,
        hasEnabledState: true,
      ),
    );
  });

  _testSemantics('Lightning QR shows invoice totals and named actions', (
    tester,
  ) async {
    var edited = 0;
    var feeDetails = 0;
    await _pump(
      tester,
      ReceiveScaffoldPage(
        title: 'Receive',
        onBack: () {},
        loading: false,
        networkSelection: const SizedBox.shrink(),
        child: ReceiveQrPage(
          isLightning: true,
          qrPayload: 'lnbc-demo-invoice-not-payable',
          enlargeLabel: 'Enlarge the QR code',
          addressLabel: 'Invoice',
          addressText: 'lnbc-demo-invoice-not-payable',
          copyAddressLabel: 'Copy',
          address: const Text('lnbc-demo…not-payable'),
          onOpenAddress: () {},
          onCopyAddress: () {},
          onEnlarge: () {},
          invoice: const ReceiveInvoiceData(
            amount: (sats: 25000, fiat: '25.00 USD'),
            amountLabel: 'Amount',
            fees: (sats: 225, fiat: '0.22 USD'),
            feesLabel: 'Fees',
            net: (sats: 24775, fiat: '24.78 USD'),
            netLabel: 'You receive',
            editLabel: 'Edit amount',
            feeDetailsLabel: 'Fee details',
            noteLabel: 'Message',
            note: 'Lunch',
          ),
          onEditAmount: () => edited++,
          onShowFees: () => feeDetails++,
        ),
      ),
      showAmounts: true,
    );
    expect(find.text('RECEIVE'), findsOneWidget);
    expect(find.bySemanticsLabel('Invoice'), findsOneWidget);
    expect(find.text('You receive'), findsOneWidget);
    expect(find.text('~24.78 USD'), findsOneWidget);
    expect(find.text('Lunch'), findsOneWidget);
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await tester.tap(find.bySemanticsLabel('Edit amount'));
    await tester.tap(find.bySemanticsLabel('Fee details'));
    expect((edited, feeDetails), (1, 1));
  });

  _testSemantics('Liquid QR has an optional amount and no invoice actions', (
    tester,
  ) async {
    const address = 'lq1-demo-liquid-address-not-payable';
    final amount = TextEditingController();
    addTearDown(amount.dispose);
    await _pump(
      tester,
      ReceiveScaffoldPage(
        title: 'Receive',
        onBack: () {},
        loading: false,
        networkSelection: ReceiveNetworkPage(
          labels: const {'Lightning', 'Liquid'},
          selectedLabel: 'Liquid',
          onSelected: (_) {},
        ),
        child: ReceiveQrPage(
          isLightning: false,
          qrPayload: address,
          enlargeLabel: 'Enlarge the QR code',
          addressLabel: 'Address',
          addressText: address,
          copyAddressLabel: 'Copy',
          address: const Text(address),
          onOpenAddress: () {},
          onCopyAddress: () {},
          onEnlarge: () {},
          amountLabel: 'Amount',
          amountInput: BullAmountInput(
            canonicalUnit: .sats,
            amountController: amount,
            emptyEquivalent: 'Optional',
            isLiquid: true,
            framed: true,
          ),
          advancedSettings: BullSettingsEntryTile(
            label: 'Advanced settings',
            summary: 'Instant Payments Wallet',
            onPressed: () {},
          ),
        ),
      ),
    );
    expect(find.text('RECEIVE'), findsOneWidget);
    expect(
      tester
          .getSemantics(find.bySemanticsLabel('Liquid'))
          .getSemanticsData()
          .flagsCollection
          .isSelected
          .toBoolOrNull(),
      isTrue,
    );
    expect(
      tester.getSemantics(find.bySemanticsLabel('Address')).value,
      address,
    );
    expect(find.text('Optional'), findsOneWidget);
    expect(find.bySemanticsLabel('Advanced settings'), findsOneWidget);
    expect(find.bySemanticsLabel('Edit amount'), findsNothing);
    expect(find.bySemanticsLabel('Fee details'), findsNothing);
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
  });

  _testSemantics('the enlarged QR has a named close action', (tester) async {
    var closed = 0;
    await _pump(
      tester,
      Scaffold(
        body: ReceiveEnlargedQrPage(
          data: _uri,
          caption: 'Bitcoin wallet · bc1qar0s…mdq',
          closeLabel: 'Close',
          onClose: () => closed++,
        ),
      ),
    );

    final close = find.byTooltip('Close');
    expect(close, findsOneWidget);
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await tester.tap(close);
    expect(closed, 1);
  });

  testWidgets('each high-fee invoice requires its own acknowledgment', (
    tester,
  ) async {
    final requestId = ValueNotifier('first');
    addTearDown(requestId.dispose);
    await _pump(
      tester,
      Scaffold(
        body: ValueListenableBuilder(
          valueListenable: requestId,
          builder: (_, id, _) => ReceiveQrPage(
            isLightning: true,
            qrPayload: 'lightning fixture',
            enlargeLabel: 'Enlarge the QR code',
            addressLabel: 'Invoice',
            addressText: 'lightning fixture',
            copyAddressLabel: 'Copy',
            address: const Text('lightning fixture'),
            onOpenAddress: () {},
            onCopyAddress: () {},
            warningId: id,
            warnings: const [
              (title: 'High fee', description: 'The fee exceeds 10%.'),
            ],
            showInvoiceAnywayLabel: 'Show invoice anyway',
          ),
        ),
      ),
    );
    expect(find.byType(BullQrCode), findsNothing);
    await tester.tap(find.text('Show invoice anyway'));
    await tester.pump();
    expect(find.byType(BullQrCode), findsOneWidget);
    expect(find.text('High fee'), findsOneWidget);

    requestId.value = 'second';
    await tester.pump();
    expect(find.byType(BullQrCode), findsNothing);
    expect(find.text('Show invoice anyway'), findsOneWidget);
  });
}
