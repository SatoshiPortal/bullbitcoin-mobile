import 'package:receive_pages/receive_pages.dart'
    show
        ReceiveAddressNumberRow,
        ReceiveAdvancedSettingsSheet,
        ReceiveAmountRequestRow,
        ReceiveFeeKind,
        ReceiveFeeReferenceKind,
        ReceiveFeeWarningKind,
        ReceiveFeesSection,
        ReceiveInvoiceData,
        ReceiveLabelsField,
        ReceiveLocalizations,
        ReceiveNetworkMethod,
        ReceiveNetworkPage,
        ReceiveNewAddressTile,
        ReceiveNoteTooLong,
        ReceivePayjoinSubtitle,
        ReceivePayjoinTile,
        ReceiveQrPage,
        ReceiveScaffoldPage;
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:primitives/primitives.dart';
import 'package:material_ui/material_ui.dart';

const _address = 'bc1qar0srrr7xfkvy5l643lydnw9re59gtzzwf5mdq';
const _uri = 'bitcoin:$_address?amount=0.001';

Future<void> _pump(
  WidgetTester tester,
  Widget child, {
  bool showAmounts = false,
  double width = 390,
  double scale = 1,
}) async {
  tester.view.physicalSize = Size(width, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(
        extensions: testBullExtensions,
        textTheme: testBullTypography.toTextTheme(),
      ),
      localizationsDelegates: const [
        ReceiveLocalizations.delegate,
        ...bullUiLocalizationsDelegates,
      ],
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(scale)),
        child: child ?? const SizedBox.shrink(),
      ),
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

void _noop() {}

void main() {
  for (final (inline, amount, payjoin, address, replaceLabel) in [
    (true, true, true, true, false),
    (false, true, true, true, false),
    (true, true, false, true, false),
    (true, true, true, false, false),
    (true, false, false, false, false),
    (true, true, false, false, true),
  ]) {
    testWidgets(
      'options share one card ($inline, $amount, $payjoin, $address, $replaceLabel)',
      (tester) async {
        final controller = TextEditingController();
        final focus = FocusNode();
        addTearDown(controller.dispose);
        addTearDown(focus.dispose);
        await _pump(
          tester,
          Scaffold(
            body: ReceiveAdvancedSettingsSheet(
              inline: inline,
              onClose: _noop,
              message: controller,
              messageFocus: focus,
              messageReadOnly: false,
              onMessageChanged: (_) {},
              suggestions: const [],
              amount: amount
                  ? const ReceiveAmountRequestRow(sats: null, onTap: _noop)
                  : null,
              labels: replaceLabel
                  ? const ReceiveLabelsField(labels: ['Lunch'], onTap: _noop)
                  : null,
              payjoin: payjoin
                  ? ReceivePayjoinTile(
                      topGap: 0,
                      subtitle: ReceivePayjoinSubtitle.global,
                      enabled: false,
                      onChanged: (_) {},
                    )
                  : null,
              newAddress: address
                  ? const ReceiveAddressNumberRow(
                      addressIndex: 1,
                      path: "m/84'/0'/0'/0/1",
                      onNewAddress: _noop,
                    )
                  : null,
            ),
          ),
        );
        final card = find.byType(BullFieldGroup);
        expect(card, findsOneWidget);
        final group = tester.widget<BullFieldGroup>(card);
        final rows = [
          for (final row in group.rows) tester.getRect(find.byWidget(row)),
        ];
        expect(
          rows.length,
          1 + (amount ? 1 : 0) + (payjoin ? 1 : 0) + (address ? 1 : 0),
        );
        expect(
          tester.getRect(card).left,
          rows.first.left - BullSizes.borderHairline,
        );
        final dividers = find.descendant(
          of: card,
          matching: find.byType(Divider),
        );
        expect(dividers, findsNWidgets(rows.length - 1));
        for (var i = 0; i < rows.length; i++) {
          expect(rows[i].left, rows.first.left);
          expect(rows[i].right, rows.first.right);
          expect(rows[i].height, greaterThanOrEqualTo(BullSizes.input));
          if (i == 0) continue;
          final divider = tester.getRect(dividers.at(i - 1));
          expect(divider.top, rows[i - 1].bottom);
          expect(divider.height, BullSizes.borderHairline);
          expect(divider.bottom, rows[i].top);
        }
        expect(find.text('PRIVATE LABEL'), findsOneWidget);
        expect(
          find.byType(EditableText),
          replaceLabel ? findsNothing : findsOneWidget,
        );
        expect(
          find.text('Lunch'),
          replaceLabel ? findsOneWidget : findsNothing,
        );
      },
    );
  }

  for (final (publicDescription, label, hint) in [
    (true, 'Description', 'Optional, shown to the payer'),
    (false, 'Private label', 'Optional'),
  ]) {
    testWidgets('a ${publicDescription ? 'Lightning' : 'address'} note reads '
        '$label', (tester) async {
      final controller = TextEditingController();
      final focus = FocusNode();
      addTearDown(controller.dispose);
      addTearDown(focus.dispose);
      await _pump(
        tester,
        Scaffold(
          body: ReceiveAdvancedSettingsSheet(
            onClose: _noop,
            message: controller,
            messageFocus: focus,
            messageReadOnly: false,
            publicDescription: publicDescription,
            onMessageChanged: (_) {},
            suggestions: const [],
          ),
        ),
      );

      expect(find.text(label.toUpperCase()), findsOneWidget);
      expect(find.text(hint), findsOneWidget);
      if (publicDescription) {
        expect(find.textContaining('PRIVATE LABEL'), findsNothing);
      }
    });
  }

  _testSemantics(
    'grouped note error remains accessible at 320 dp and 1.3 scale',
    (tester) async {
      final controller = TextEditingController(text: 'Lunch');
      final focus = FocusNode();
      addTearDown(controller.dispose);
      addTearDown(focus.dispose);
      await _pump(
        tester,
        Scaffold(
          body: ReceiveAdvancedSettingsSheet(
            inline: true,
            onClose: _noop,
            message: controller,
            messageFocus: focus,
            messageReadOnly: false,
            messageError: const ReceiveNoteTooLong(maxLength: 50),
            onMessageChanged: (_) {},
            suggestions: const [],
            amount: const ReceiveAmountRequestRow(sats: null, onTap: _noop),
            payjoin: ReceivePayjoinTile(
              topGap: 0,
              subtitle: ReceivePayjoinSubtitle.global,
              enabled: false,
              onChanged: (_) {},
            ),
            newAddress: const ReceiveAddressNumberRow(
              addressIndex: 1,
              path: "m/84'/0'/0'/0/1",
              onNewAddress: _noop,
            ),
          ),
        ),
        width: 320,
        scale: 1.3,
      );
      final caption = find.text('PRIVATE LABEL');
      final error = find.text('Note must be 50 characters or fewer');
      final card = find.byType(BullFieldGroup);
      expect(
        tester.getRect(card).contains(tester.getRect(error).center),
        isTrue,
      );
      expect(
        find.bySemanticsLabel(RegExp('Note must be 50 characters or fewer')),
        findsWidgets,
      );
      expect(
        tester.widget<Text>(caption).style?.color,
        testBullTheme.textMuted,
      );
      await tester.tap(find.byType(EditableText));
      await tester.pumpAndSettle();
      expect(tester.widget<Text>(caption).style?.color, testBullTheme.error);
      expect(tester.takeException(), isNull);
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    },
  );

  testWidgets('the receive amount request uses a neutral caption when set', (
    tester,
  ) async {
    for (final sats in [null, 1000]) {
      await _pump(
        tester,
        Scaffold(
          body: ReceiveAmountRequestRow(sats: sats, onTap: () {}),
        ),
        showAmounts: true,
      );
      expect(
        find.text('ADD AN AMOUNT'),
        sats == null ? findsOneWidget : findsNothing,
      );
      expect(find.text('AMOUNT'), sats == null ? findsNothing : findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(BullAmountRequestField),
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is Semantics &&
                widget.properties.button == true &&
                widget.properties.label ==
                    (sats == null ? 'Add an amount' : 'Edit'),
          ),
        ),
        findsOneWidget,
      );
    }
  });

  testWidgets(
    'the empty inline private label uses the regular body hint style',
    (tester) async {
      final controller = TextEditingController();
      final focus = FocusNode();
      addTearDown(controller.dispose);
      addTearDown(focus.dispose);
      await _pump(
        tester,
        Scaffold(
          body: ReceiveAdvancedSettingsSheet(
            onClose: () {},
            message: controller,
            messageFocus: focus,
            messageReadOnly: false,
            onMessageChanged: (_) {},
            suggestions: const [],
            inline: true,
          ),
        ),
      );
      final field = tester.widget<TextField>(find.byType(TextField));
      final context = tester.element(find.byType(TextField));
      final hint = field.decoration?.hintStyle;
      expect(hint?.fontWeight, context.bullType.body.fontWeight);
      expect(hint?.fontSize, context.bullType.body.fontSize);
      expect(hint?.color, context.bull.textMuted);
      expect(hint?.fontStyle, FontStyle.italic);
      expect(find.text('Optional'), findsOneWidget);
      expect(find.text('PRIVATE LABEL'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'Lunch');
      await tester.pumpAndSettle();
      expect(find.text('Lunch'), findsOneWidget);
      expect(find.text('PRIVATE LABEL'), findsOneWidget);
      expect(
        tester.widget<Text>(find.text('PRIVATE LABEL')).style?.color,
        context.bull.text,
      );
    },
  );

  _testSemantics('receive actions announce their names, values and state', (
    tester,
  ) async {
    final amount = TextEditingController(text: '100000');
    addTearDown(amount.dispose);
    var opened = 0;
    var copied = 0;
    var advanced = 0;
    var back = 0;
    ReceiveNetworkMethod? selected;
    await _pump(
      tester,
      ReceiveScaffoldPage(
        onBack: () => back++,
        loading: false,
        networkSelection: ReceiveNetworkPage(
          methods: const {
            ReceiveNetworkMethod.bitcoin,
            ReceiveNetworkMethod.lightning,
          },
          selected: ReceiveNetworkMethod.bitcoin,
          onSelected: (method) => selected = method,
        ),
        child: ReceiveQrPage(
          isLightning: false,
          qrPayload: _uri,
          addressText: _address,
          onOpenAddress: () => opened++,
          onCopyAddress: () => copied++,
          optionsInitiallyExpanded: true,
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

    // The QR is a named image and takes no tap.
    final qr = find.bySemanticsLabel('QR code');
    expect(qr, findsOneWidget);
    expect(
      tester.getSemantics(qr),
      matchesSemantics(label: 'QR code', isImage: true),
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
    await tester.tap(find.bySemanticsLabel('Lightning'));
    await tester.tap(find.byTooltip('Back'));
    await tester.tap(find.bySemanticsLabel('Advanced settings'));
    expect((selected, back, advanced), (ReceiveNetworkMethod.lightning, 1, 1));

    // As in transaction details, a tap on the address opens its sheet; a
    // long press copies it. There are no copy buttons on the page.
    final address = find.bySemanticsLabel('Address: $_address');
    expect(address, findsOneWidget);
    expect(
      tester.getSemantics(address),
      isSemantics(
        isButton: true,
        hasTapAction: true,
        hasLongPressAction: true,
        onLongPressHint: 'Copy',
        customActions: const [CustomSemanticsAction(label: 'Copy')],
      ),
    );
    expect(find.bySemanticsLabel('Copy address'), findsNothing);
    expect(find.bySemanticsLabel('Copy link'), findsNothing);
    await tester.tap(address);
    expect((opened, copied), (1, 0));
    await tester.longPress(address);
    expect((opened, copied), (1, 1));
    await tester.pump(const Duration(seconds: 2));

    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
  });

  _testSemantics('a pending request keeps the QR named while it waits', (
    tester,
  ) async {
    await _pump(
      tester,
      Scaffold(
        body: ReceiveQrPage(
          isLightning: false,
          qrPayload: '',
          addressText: '',
          onOpenAddress: () {},
          onCopyAddress: () {},
        ),
      ),
    );
    // The QR and the address both wait for the request.
    expect(find.byType(BullShimmerBox), findsNWidgets(2));
    expect(
      tester.getSemantics(find.bySemanticsLabel('QR code')),
      matchesSemantics(label: 'QR code', isImage: true),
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
        onBack: () {},
        loading: false,
        networkSelection: const SizedBox.shrink(),
        child: ReceiveQrPage(
          isLightning: true,
          qrPayload: 'lnbc-demo-invoice-not-payable',
          addressText: 'lnbc-demo-invoice-not-payable',
          onOpenAddress: () {},
          onCopyAddress: () {},
          invoice: const ReceiveInvoiceData(
            amount: (sats: 25000, fiat: 25.0, fiatCurrencyCode: 'USD'),
            fees: (sats: 225, fiat: 0.22, fiatCurrencyCode: 'USD'),
            net: (sats: 24775, fiat: 24.78, fiatCurrencyCode: 'USD'),
            note: 'Lunch',
          ),
          onEditAmount: () => edited++,
          onShowFees: () => feeDetails++,
        ),
      ),
      showAmounts: true,
    );
    expect(find.text('RECEIVE'), findsOneWidget);
    expect(find.bySemanticsLabel('Copy invoice'), findsOneWidget);
    expect(find.text('You receive'), findsOneWidget);
    expect(find.text('~24.78 USD'), findsOneWidget);
    expect(find.text('~0.22 USD'), findsOneWidget);
    expect(find.text('Lunch'), findsOneWidget);
    final rightEdge = tester.getTopRight(find.text('Lunch')).dx;
    expect(tester.getTopRight(find.text('~0.22 USD')).dx, rightEdge);
    expect(tester.getTopRight(find.text('~24.78 USD')).dx, rightEdge);
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await tester.tap(find.bySemanticsLabel(RegExp(r'^Edit amount\b')));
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
        onBack: () {},
        loading: false,
        networkSelection: ReceiveNetworkPage(
          methods: const {
            ReceiveNetworkMethod.lightning,
            ReceiveNetworkMethod.liquid,
          },
          selected: ReceiveNetworkMethod.liquid,
          onSelected: (_) {},
        ),
        child: ReceiveQrPage(
          isLightning: false,
          qrPayload: address,
          addressText: address,
          onOpenAddress: () {},
          onCopyAddress: () {},
          optionsInitiallyExpanded: true,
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
    expect(find.bySemanticsLabel('Address: $address'), findsOneWidget);
    expect(find.text('Optional'), findsOneWidget);
    expect(find.bySemanticsLabel('Advanced settings'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp(r'^Edit amount\b')), findsNothing);
    expect(find.bySemanticsLabel('Fee details'), findsNothing);
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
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
            addressText: 'lightning fixture',
            onOpenAddress: () {},
            onCopyAddress: () {},
            warningId: id,
            warnings: const [
              (kind: ReceiveFeeWarningKind.highTotalFee, percent: 10),
            ],
          ),
        ),
      ),
    );
    expect(find.byType(BullQrCode), findsNothing);
    await tester.tap(find.bySemanticsLabel('Show invoice anyway'));
    await tester.pump();
    expect(find.byType(BullQrCode), findsOneWidget);
    expect(find.text('High fee warning'), findsOneWidget);

    requestId.value = 'second';
    await tester.pump();
    expect(find.byType(BullQrCode), findsNothing);
    expect(find.bySemanticsLabel('Show invoice anyway'), findsOneWidget);
  });

  testWidgets('More options folds the amount and the advanced settings', (
    tester,
  ) async {
    final amount = TextEditingController();
    addTearDown(amount.dispose);
    await _pump(
      tester,
      Scaffold(
        body: ReceiveQrPage(
          isLightning: false,
          qrPayload: _uri,
          addressText: _address,
          onOpenAddress: () {},
          onCopyAddress: () {},
          amountInput: BullAmountInput(
            canonicalUnit: .sats,
            amountController: amount,
            emptyEquivalent: 'Optional',
            framed: true,
          ),
          advancedSettings: BullSettingsEntryTile(
            label: 'Advanced settings',
            onPressed: () {},
          ),
        ),
      ),
    );
    expect(find.text('Optional'), findsNothing);
    await tester.tap(find.text('MORE OPTIONS'));
    await tester.pump();
    expect(find.text('Optional'), findsOneWidget);
    expect(find.bySemanticsLabel('Advanced settings'), findsOneWidget);
    // Open, the disclosure offers to fold them again.
    expect(find.text('FEWER OPTIONS'), findsOneWidget);
    await tester.tap(find.text('FEWER OPTIONS'));
    await tester.pump();
    expect(find.text('Optional'), findsNothing);
    expect(find.text('MORE OPTIONS'), findsOneWidget);
  });

  testWidgets('the new address tile truncates the raw address itself', (
    tester,
  ) async {
    await _pump(
      tester,
      const Material(
        child: ReceiveNewAddressTile(address: _address, onTap: _noop),
      ),
    );
    expect(
      find.text(StringFormatting.truncateMiddle(_address)),
      findsOneWidget,
    );
    expect(find.text(_address), findsNothing);
  });

  _testSemantics('a new address is announced by the tile and the row alike', (
    tester,
  ) async {
    var requested = 0;
    await _pump(
      tester,
      Scaffold(
        body: Column(
          children: [
            ReceiveNewAddressTile(address: _address, onTap: () => requested++),
            ReceiveAddressNumberRow(
              addressIndex: 3,
              path: "m/84'/0'/0'/0/3",
              onNewAddress: () => requested++,
            ),
          ],
        ),
      ),
    );
    // The row's button already carries that name; the message adds one more.
    final named = find.bySemanticsLabel(RegExp(r'^New address$'));
    final resting = named.evaluate().length;
    await tester.tap(find.text('New address').first);
    await tester.pump();
    expect(requested, 1);
    expect(find.text('New address'), findsNWidgets(2));
    // The message reaches the semantics tree, which is what assistive
    // technology reads.
    // Once it has faded in.
    await tester.pump(const Duration(milliseconds: 400));
    expect(named.evaluate().length, resting + 1);
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    expect(named.evaluate().length, resting);
    await tester.tap(find.byTooltip('New address'));
    await tester.pump();
    expect(requested, 2);
    expect(find.text('New address'), findsNWidgets(2));
    await tester.pump(const Duration(milliseconds: 400));
    expect(named.evaluate().length, resting + 1);
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
  });

  _testSemantics('address number row places renew action in end compartment', (
    tester,
  ) async {
    var requested = 0;
    await _pump(
      tester,
      Scaffold(
        body: ReceiveAddressNumberRow(
          addressIndex: 1,
          path: "m/84'/0'/0'/0/1",
          onNewAddress: () => requested++,
        ),
      ),
    );

    expect(find.text('Address #1'), findsOneWidget);
    expect(find.text("m/84'/0'/0'/0/1"), findsOneWidget);
    expect(find.text('NEW ADDRESS'), findsNothing);

    final action = find.byTooltip('New address');
    expect(action, findsOneWidget);

    await tester.tap(action);
    await tester.pump();
    expect(requested, 1);

    final tileRect = tester.getRect(find.byType(BullBorderedTile));
    final actionRect = tester.getRect(find.byType(BullInputAction));
    expect(actionRect.right, closeTo(tileRect.right, 0.5));
    expect(actionRect.width, greaterThanOrEqualTo(BullSizes.touchTarget));
    expect(actionRect.height, greaterThanOrEqualTo(BullSizes.touchTarget));

    final divider = find.byWidgetPredicate(
      (w) =>
          w is Container &&
          w.constraints?.maxWidth == BullSizes.borderHairline &&
          w.color != null,
    );
    expect(divider, findsOneWidget);
    final dividerRect = tester.getRect(divider);
    expect(dividerRect.right, closeTo(actionRect.left, 0.5));

    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
  });

  _testSemantics('address number row disables renew action without callback', (
    tester,
  ) async {
    await _pump(
      tester,
      const Scaffold(
        body: ReceiveAddressNumberRow(
          addressIndex: 1,
          path: "m/84'/0'/0'/0/1",
          onNewAddress: null,
        ),
      ),
    );

    final action = find.byTooltip('New address');
    expect(action, findsOneWidget);
    final button = tester.widget<BullInputAction>(find.byType(BullInputAction));
    expect(button.onPressed, isNull);
    expect(
      tester.getSemantics(find.byType(BullInputAction)),
      matchesSemantics(
        label: 'New address',
        isButton: true,
        hasEnabledState: true,
        isEnabled: false,
      ),
    );
  });

  group('the fee breakdown', () {
    ReceiveFeesSection section({double? percent, bool fiat = true}) {
      ({int sats, double? fiat, String fiatCurrencyCode}) amount(
        int sats,
        double value,
      ) => (sats: sats, fiat: fiat ? value : null, fiatCurrencyCode: 'USD');
      return ReceiveFeesSection(
        onClose: () {},
        pending: false,
        total: amount(400, 0.4),
        transferFeePercent: percent,
        fees: [
          (kind: ReceiveFeeKind.transfer, amount: amount(250, 0.25)),
          (kind: ReceiveFeeKind.network, amount: amount(150, 0.15)),
        ],
        referenceKind: ReceiveFeeReferenceKind.swapId,
        reference: null,
      );
    }

    Future<void> pump(
      WidgetTester tester,
      Widget child, {
      String locale = 'en_US',
    }) async {
      final previous = Intl.defaultLocale;
      addTearDown(() => Intl.defaultLocale = previous);
      Intl.defaultLocale = locale;
      await _pump(tester, Material(child: child), showAmounts: true);
    }

    testWidgets('names the provider rate and the fiat value of every fee', (
      tester,
    ) async {
      await pump(tester, section(percent: 0.25));
      expect(find.text('Swap fee (0.25%)'), findsOneWidget);
      expect(find.text('Swap fee'), findsNothing);
      expect(find.text('~0.25 USD'), findsOneWidget);
      expect(find.text('~0.15 USD'), findsOneWidget);
      expect(find.text('~0.40 USD'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('~0.40 USD')).dy,
        greaterThan(tester.getTopLeft(find.text('Total fee')).dy - 1),
      );
    });

    testWidgets('drops trailing zeros from the rate', (tester) async {
      await pump(tester, section(percent: 1));
      expect(find.text('Swap fee (1%)'), findsOneWidget);
      await pump(tester, section(percent: 0.4));
      expect(find.text('Swap fee (0.4%)'), findsOneWidget);
    });

    testWidgets('stays in sats without a rate or a price', (tester) async {
      await pump(tester, section(fiat: false));
      expect(find.text('Swap fee'), findsOneWidget);
      expect(find.textContaining('%'), findsNothing);
      expect(find.textContaining('USD'), findsNothing);
      expect(find.text('Network fee'), findsOneWidget);
    });
  });

  for (final locale in ['en', 'bn', 'ar', 'hi_Latn']) {
    testWidgets('the invoice formats a large fiat value in $locale', (
      tester,
    ) async {
      final previous = Intl.defaultLocale;
      addTearDown(() => Intl.defaultLocale = previous);
      Intl.defaultLocale = locale;
      await _pump(
        tester,
        ReceiveScaffoldPage(
          onBack: () {},
          loading: false,
          networkSelection: const SizedBox.shrink(),
          child: ReceiveQrPage(
            isLightning: true,
            qrPayload: 'lnbc-demo-invoice-not-payable',
            addressText: 'lnbc-demo-invoice-not-payable',
            onOpenAddress: () {},
            onCopyAddress: () {},
            invoice: const ReceiveInvoiceData(
              amount: (
                sats: 250000,
                fiat: 1234567.891,
                fiatCurrencyCode: 'USD',
              ),
              fees: null,
              net: (sats: 250000, fiat: 1234567.891, fiatCurrencyCode: 'USD'),
              note: '',
            ),
            onEditAmount: () {},
            onShowFees: () {},
          ),
        ),
        showAmounts: true,
      );
      expect(find.text('~${_largeFiat[locale]}'), findsOneWidget);
    });
  }
}

const _largeFiat = {
  'en': '1,234,567.89 USD',
  'bn': '১,২৩৪,৫৬৭.৮৯ USD',
  'ar': '1,234,567.89 USD',
  'hi_Latn': '1,234,567.89 USD',
};
