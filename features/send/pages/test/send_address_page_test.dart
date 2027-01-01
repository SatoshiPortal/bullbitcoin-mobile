import 'package:primitives/primitives.dart' show BitcoinUnit;
import 'package:send_pages/send_pages.dart'
    show
        SendAddressContinue,
        SendAddressInput,
        SendAddressPage,
        SendDestinationError,
        SendDestinationKind,
        SendIssueMessage,
        SendLocalizations,
        SendPaymentIssue,
        SendPaymentPage;
import 'package:bull_ui/testing.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test(
    'dust has its own localized payment issue, not a balance warning',
    () async {
      const dust = SendPaymentIssue.message(SendIssueMessage.amountBelowDust);
      const balance = SendPaymentIssue.message(
        SendIssueMessage.insufficientBalance,
      );
      for (final locale in SendLocalizations.supportedLocales) {
        final copy = await SendLocalizations.delegate.load(locale);
        final message = dust.localized(copy);
        expect(message, isNotEmpty, reason: '$locale');
        expect(message, isNot(balance.localized(copy)), reason: '$locale');
        if (locale.languageCode == 'en') {
          expect(
            message,
            'Amount is below the minimum allowed for this transaction.',
          );
        }
      }
    },
  );

  for (final locale in BullUiLocalizations.supportedLocales) {
    for (final theme in Brightness.values) {
      testWidgets('$locale $theme renders typed recipient state', (
        tester,
      ) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(tester.view.reset);
        final copy = await BullUiLocalizations.delegate.load(locale);
        final sendCopy = await SendLocalizations.delegate.load(locale);
        const address = 'fixture';
        const amount = 1000;
        await tester.pumpWidget(
          MaterialApp(
            theme: testBullThemeData(theme),
            locale: locale,
            supportedLocales: BullUiLocalizations.supportedLocales,
            localizationsDelegates: const [
              SendLocalizations.delegate,
              ...bullUiLocalizationsDelegates,
            ],
            home: SendAddressPage(
              isSweep: true,
              loading: false,
              recipient: SendAddressInput(
                value: address,
                enabled: true,
                onInput: (_) {},
                onScan: () {},
                recognised: true,
                error: null,
                kind: .lightningInvoice,
                amountSat: amount,
              ),
              additionalRecipients: const SizedBox.shrink(),
              errors: const SizedBox.shrink(),
              onSettings: () {},
              footer: const SendAddressContinue(onContinue: null),
              onBack: () {},
            ),
          ),
        );
        expect(find.text(copy.coinsSweepTitle.toUpperCase()), findsOneWidget);
        expect(
          find.text(
            sendCopy
                .sendAmountViaNetworkTo(
                  amount,
                  sendCopy.transactionNetworkLightning,
                )
                .toUpperCase(),
          ),
          findsOneWidget,
        );
        final rtl = {'ar', 'fa'}.contains(locale.languageCode);
        expect(
          Directionality.of(tester.element(find.byType(SendAddressPage))),
          rtl ? TextDirection.rtl : TextDirection.ltr,
        );
        final semantics = tester.ensureSemantics();
        try {
          await tester.pump();
          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
          await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        } finally {
          semantics.dispose();
        }
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('an invalid recipient stays editable and reports input', (
    tester,
  ) async {
    final values = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        theme: testBullThemeData(Brightness.light),
        localizationsDelegates: const [
          SendLocalizations.delegate,
          ...bullUiLocalizationsDelegates,
        ],
        home: SendAddressPage(
          isSweep: false,
          loading: false,
          recipient: SendAddressInput(
            value: '',
            enabled: true,
            onInput: values.add,
            onScan: _noop,
            recognised: false,
            error: .invalid,
            kind: .bitcoin,
            amountSat: null,
          ),
          additionalRecipients: const SizedBox.shrink(),
          errors: const SizedBox.shrink(),
          onSettings: null,
          footer: const SendAddressContinue(onContinue: null),
          onBack: _noop,
        ),
      ),
    );
    final field = find.byType(TextField);
    expect(tester.widget<TextField>(field).readOnly, isFalse);
    expect(find.bySemanticsLabel("To recipient's address"), findsWidgets);
    final destination = find.byType(BullPaymentDestinationInput);
    final label = find.descendant(
      of: destination,
      matching: find.text("TO RECIPIENT'S ADDRESS"),
    );
    final hint = find.descendant(
      of: destination,
      matching: find.text('Paste a payment address or invoice'),
    );
    expect(label, findsOneWidget);
    expect(hint, findsOneWidget);
    final section = tester.element(label).bullType.sectionLabel;
    final style = tester.widget<Text>(label).style;
    expect(style?.fontSize, section.fontSize);
    expect(style?.letterSpacing, section.letterSpacing);
    final surface = InputDecorator.containerOf(
      tester.element(find.byType(EditableText)),
    );
    if (surface == null) throw StateError('Expected the destination box');
    final bounds = surface.localToGlobal(Offset.zero) & surface.size;
    expect(bounds.contains(tester.getTopLeft(label)), isTrue);
    expect(bounds.contains(tester.getBottomRight(label)), isTrue);
    expect(bounds.contains(tester.getCenter(hint)), isTrue);
    expect(tester.getCenter(label).dy, lessThan(tester.getCenter(hint).dy));
    expect(find.byTooltip('Paste'), findsNothing);
    final scan = find.byTooltip('Scan');
    expect(scan, findsOneWidget);
    expect(tester.getSize(scan).width, greaterThanOrEqualTo(48));
    expect(tester.getSize(scan).height, greaterThanOrEqualTo(48));
    final copy = BullUiLocalizations.of(
      tester.element(find.byType(SendAddressInput)),
    );
    expect(find.text(copy.sendErrorInvalidAddressOrInvoice), findsOneWidget);
    const replacement = 'replacement';
    // Send one character per edit; a multi-character edit is a paste.
    for (var length = 1; length <= replacement.length; length++) {
      await tester.enterText(field, replacement.substring(0, length));
    }
    expect(values, isEmpty);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(values, ['replacement']);
  });

  testWidgets(
    'single-recipient step centres the input box without jumping on caption or error',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final amountController = TextEditingController();
      addTearDown(amountController.dispose);

      Widget buildPage({
        required String value,
        required bool recognised,
        SendDestinationError? error,
        SendDestinationKind kind = .bitcoin,
        int? amountSat,
      }) => MaterialApp(
        theme: testBullThemeData(Brightness.dark),
        localizationsDelegates: const [
          SendLocalizations.delegate,
          ...bullUiLocalizationsDelegates,
        ],
        home: SendPaymentPage(
          recipient: SendAddressInput(
            value: value,
            enabled: true,
            onInput: (_) {},
            onScan: _noop,
            recognised: recognised,
            error: error,
            kind: kind,
            amountSat: amountSat,
          ),
          amount: (
            canonicalUnit: BitcoinUnit.sats,
            controller: amountController,
            currencyCode: 'sats',
            currencies: const [],
            isLiquid: false,
            fixedByRequest: false,
            focusNode: null,
            onEntryChanged: null,
            isMax: false,
            maxLoading: false,
            maxAmountSat: null,
            issue: null,
          ),
          unit: BitcoinUnit.sats,
          onUnitChanged: (_) {},
          balanceSat: null,
          walletId: null,
          wallets: const [],
          onWalletChanged: null,
          onBack: _noop,
          onSettings: _noop,
          onMax: null,
          onContinue: null,
          recipientReady: false,
          isBusy: false,
          showMax: false,
          showSettings: true,
        ),
      );

      double boxTopY() =>
          tester.getTopLeft(find.byType(BullPaymentDestinationInput)).dy;

      Rect freeArea() => tester.getRect(find.byType(SingleChildScrollView));

      await tester.pumpWidget(buildPage(value: '', recognised: false));
      expect(find.text("TO RECIPIENT'S ADDRESS"), findsOneWidget);
      final free = freeArea();
      final expectedTop = free.top + (free.height - BullSizes.input) / 2;
      final emptyTop = boxTopY();
      expect(emptyTop, closeTo(expectedTop, 0.5));

      await tester.pumpWidget(
        buildPage(
          value:
              'lnbc10u1p59tufa000000000000000000000000000000000kxn2l60qpn65s0q',
          recognised: true,
          kind: .lightningInvoice,
          amountSat: 1000,
        ),
      );
      final recognisedTop = boxTopY();
      expect(recognisedTop, closeTo(expectedTop, 0.5));
      expect(recognisedTop, closeTo(emptyTop, 0.5));

      await tester.pumpWidget(
        buildPage(value: 'not-an-address', recognised: false, error: .invalid),
      );
      final invalidTop = boxTopY();
      expect(invalidTop, closeTo(expectedTop, 0.5));
      expect(invalidTop, closeTo(emptyTop, 0.5));

      // On a wider surface where the label fits on one line, the box is
      // BullSizes.input tall and centred in the free area.
      tester.view.physicalSize = const Size(600, 844);
      await tester.pumpWidget(buildPage(value: '', recognised: false));
      final boxRect = tester.getRect(find.byType(BullPaymentDestinationInput));
      expect(boxRect.height, closeTo(BullSizes.input, 1));
      expect(boxRect.center.dy, closeTo(freeArea().center.dy, 1));
    },
  );

  for (final (size, inset) in const [
    (Size(390, 844), 300.0),
    (Size(320, 480), 200.0),
    (Size(320, 480), 300.0),
  ]) {
    testWidgets(
      'single-recipient step keeps input visible at ${size.width.toInt()}x${size.height.toInt()} with ${inset.toInt()}dp keyboard',
      (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        tester.view.viewInsets = FakeViewPadding(bottom: inset);
        addTearDown(tester.view.reset);

        final amountController = TextEditingController();
        addTearDown(amountController.dispose);

        await tester.pumpWidget(
          MaterialApp(
            theme: testBullThemeData(Brightness.dark),
            localizationsDelegates: const [
              SendLocalizations.delegate,
              ...bullUiLocalizationsDelegates,
            ],
            home: SendPaymentPage(
              recipient: SendAddressInput(
                value: '',
                enabled: true,
                onInput: (_) {},
                onScan: _noop,
                recognised: false,
                error: null,
                kind: .bitcoin,
                amountSat: null,
              ),
              amount: (
                canonicalUnit: BitcoinUnit.sats,
                controller: amountController,
                currencyCode: 'sats',
                currencies: const [],
                isLiquid: false,
                fixedByRequest: false,
                focusNode: null,
                onEntryChanged: null,
                isMax: false,
                maxLoading: false,
                maxAmountSat: null,
                issue: null,
              ),
              unit: BitcoinUnit.sats,
              onUnitChanged: (_) {},
              balanceSat: null,
              walletId: null,
              wallets: const [],
              onWalletChanged: null,
              onBack: _noop,
              onSettings: _noop,
              onMax: null,
              onContinue: null,
              recipientReady: false,
              isBusy: false,
              showMax: false,
              showSettings: true,
            ),
          ),
        );
        expect(tester.takeException(), isNull);
        final freeRect = tester.getRect(find.byType(SingleChildScrollView));
        final fieldRect = tester.getRect(
          find.byType(BullPaymentDestinationInput),
        );
        final topBarRect = tester.getRect(find.byType(BullTopBar));
        final buttonRect = tester.getRect(find.byType(BullButton));
        expect(buttonRect.bottom, lessThanOrEqualTo(size.height - inset));
        if (freeRect.height <= BullSizes.input) {
          expect(fieldRect.top, closeTo(freeRect.top + BullSpacing.xs, 0.5));
        } else {
          expect(fieldRect.top, greaterThanOrEqualTo(topBarRect.bottom));
          expect(fieldRect.bottom, lessThanOrEqualTo(buttonRect.top));
        }
      },
    );
  }

  testWidgets(
    'Send From row shows network name in caption, picker subtitles, and semantics without badge',
    (tester) async {
      final semantics = tester.ensureSemantics();
      final amountController = TextEditingController(text: '10000');
      addTearDown(amountController.dispose);

      Widget buildPage(String walletId) => MaterialApp(
        theme: testBullThemeData(Brightness.dark),
        localizationsDelegates: const [
          SendLocalizations.delegate,
          ...bullUiLocalizationsDelegates,
        ],
        home: SendPaymentPage(
          recipient: const SizedBox.shrink(),
          recipientAddress: 'bc1qw508d6qejxtdg4y5r3zarvary0c5xw7kv8f3tq',
          amount: (
            canonicalUnit: BitcoinUnit.sats,
            controller: amountController,
            currencyCode: 'sats',
            currencies: const [],
            isLiquid: walletId == 'lbtc',
            fixedByRequest: false,
            focusNode: null,
            onEntryChanged: null,
            isMax: false,
            maxLoading: false,
            maxAmountSat: null,
            issue: null,
          ),
          unit: BitcoinUnit.sats,
          onUnitChanged: (_) {},
          balanceSat: 100000,
          walletId: walletId,
          wallets: const [
            (id: 'btc', label: 'Secure Bitcoin', liquid: false),
            (id: 'lbtc', label: 'Instant payments', liquid: true),
          ],
          onWalletChanged: (_) {},
          onBack: _noop,
          onSettings: _noop,
          onMax: _noop,
          onContinue: _noop,
          recipientReady: true,
          isBusy: false,
          showMax: true,
          showSettings: false,
        ),
      );

      await tester.pumpWidget(buildPage('btc'));
      expect(find.text('From · Bitcoin'), findsOneWidget);
      expect(
        tester.getSemantics(find.byType(BullDropdown<String>)).label,
        contains('Bitcoin'),
      );

      await tester.tap(find.text('Secure Bitcoin'));
      await tester.pumpAndSettle();
      expect(find.text('Bitcoin'), findsOneWidget);
      expect(find.text('Liquid'), findsOneWidget);
      Navigator.of(tester.element(find.text('Liquid'))).pop();
      await tester.pumpAndSettle();

      await tester.pumpWidget(buildPage('lbtc'));
      expect(find.text('From · Liquid'), findsOneWidget);
      expect(
        tester.getSemantics(find.byType(BullDropdown<String>)).label,
        contains('Liquid'),
      );
      semantics.dispose();
    },
  );

  testWidgets(
    'recognised destination puts network and amount in the box label and hides duplicate caption',
    (tester) async {
      final semantics = tester.ensureSemantics();

      Future<void> pumpInput({
        required bool recognised,
        required SendDestinationKind kind,
        int? amountSat,
        String? uriLabel,
        SendDestinationError? error,
        String value = 'lnbc10u1p0testinvoice',
        double width = 390,
        double textScale = 1.0,
      }) async {
        tester.view
          ..physicalSize = Size(width, 844)
          ..devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          MaterialApp(
            locale: const Locale('en'),
            supportedLocales: BullUiLocalizations.supportedLocales,
            localizationsDelegates: const [
              SendLocalizations.delegate,
              ...bullUiLocalizationsDelegates,
            ],
            theme: testBullThemeData(Brightness.dark),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(textScale)),
              child: child ?? const SizedBox.shrink(),
            ),
            home: Scaffold(
              body: Padding(
                padding: const EdgeInsets.all(BullSpacing.page),
                child: SendAddressInput(
                  value: value,
                  enabled: true,
                  onInput: (_) {},
                  onScan: _noop,
                  recognised: recognised,
                  error: error,
                  kind: kind,
                  amountSat: amountSat,
                  uriLabel: uriLabel,
                ),
              ),
            ),
          ),
        );
      }

      // Empty / typing / invalid keep the default label.
      await pumpInput(recognised: false, kind: .bitcoin, value: '');
      expect(find.text("TO RECIPIENT'S ADDRESS"), findsOneWidget);
      await pumpInput(
        recognised: false,
        kind: .bitcoin,
        value: 'not-valid',
        error: .invalid,
      );
      expect(find.text("TO RECIPIENT'S ADDRESS"), findsOneWidget);

      // Every recognised kind without amount -> "Via <Network> to", no caption.
      final withoutAmount = <SendDestinationKind, String>{
        .bitcoin: 'Via Bitcoin to',
        .liquid: 'Via Liquid to',
        .lightningAddress: 'Via Lightning to',
        .lightningInvoice: 'Via Lightning to',
        .silentPayment: 'Via Silent Payments to',
        .ark: 'Via Ark to',
        .psbt: 'PSBT',
      };
      for (final entry in withoutAmount.entries) {
        await pumpInput(recognised: true, kind: entry.key);
        expect(find.text(entry.value.toUpperCase()), findsOneWidget);
        expect(find.text("TO RECIPIENT'S ADDRESS"), findsNothing);
        expect(
          tester.getSemantics(find.byType(BullValueLink)).label,
          contains(entry.value),
        );
      }

      // Recognised with amount -> "<amount> sats via <Network> to", no duplicate caption.
      final withAmount = <SendDestinationKind, String>{
        .lightningInvoice: '1,000 sats via Lightning to',
        .bitcoin: '1,000 sats via Bitcoin to',
        .liquid: '1,000 sats via Liquid to',
        .ark: '1,000 sats via Ark to',
        .psbt: 'PSBT',
      };
      for (final entry in withAmount.entries) {
        await pumpInput(recognised: true, kind: entry.key, amountSat: 1000);
        expect(find.text(entry.value.toUpperCase()), findsOneWidget);
        expect(find.text('Lightning invoice · 1,000 sats'), findsNothing);
        expect(
          tester.getSemantics(find.byType(BullValueLink)).label,
          contains(entry.value),
        );
      }

      // Extra URI label is still shown as caption without duplicating amount/kind.
      await pumpInput(
        recognised: true,
        kind: .bitcoin,
        amountSat: 50000,
        uriLabel: 'Coffee shop',
      );
      expect(find.text('50,000 SATS VIA BITCOIN TO'), findsOneWidget);
      expect(find.text('Coffee shop'), findsOneWidget);

      // Longest label at 320 dp width and text scale 1.3: no overflow, no ellipsis.
      await pumpInput(
        recognised: true,
        kind: .silentPayment,
        amountSat: 21000000,
        width: 320,
        textScale: 1.3,
      );
      expect(
        find.text('21,000,000 SATS VIA SILENT PAYMENTS TO'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      semantics.dispose();
    },
  );
}

void _noop() {}
