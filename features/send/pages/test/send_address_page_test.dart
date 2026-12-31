import 'package:send_pages/send_pages.dart'
    show
        SendAddressContinue,
        SendAddressInput,
        SendAddressPage,
        SendIssueMessage,
        SendLocalizations,
        SendPaymentIssue;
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
          find.text(copy.sendLightningInvoiceAmount(amount)),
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
    expect(find.bySemanticsLabel("Recipient's address"), findsWidgets);
    final destination = find.byType(BullPaymentDestinationInput);
    final label = find.descendant(
      of: destination,
      matching: find.text("RECIPIENT'S ADDRESS"),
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
}

void _noop() {}
