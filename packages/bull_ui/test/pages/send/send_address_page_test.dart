import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/pages.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  for (final locale in BullUiLocalizations.supportedLocales) {
    for (final theme in AppThemeType.values) {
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
            theme: AppTheme.themeData(theme),
            locale: locale,
            supportedLocales: BullUiLocalizations.supportedLocales,
            localizationsDelegates: bullUiLocalizationsDelegates,
            home: SendAddressPage(
              title: copy.coinsSweepTitle,
              loading: false,
              recipient: SendAddressInput(
                label: copy.sendRecipientAddress,
                value: address,
                enabled: true,
                hint: copy.sendPasteAddressOrInvoice,
                pasteLabel: 'Paste',
                scanLabel: copy.silentScan,
                clearLabel: copy.silentClearButton,
                onInput: (_) {},
                onPaste: () {},
                onScan: () {},
                validAddress: const Text(address),
                error: null,
                kind: copy.sendLightningInvoiceAmount(amount),
              ),
              additionalRecipients: const SizedBox.shrink(),
              errors: const SizedBox.shrink(),
              onSettings: () {},
              settingsLabel: copy.sendAdvancedSettings,
              footer: SendAddressContinue(
                label: copy.sendContinue,
                onContinue: null,
              ),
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
        theme: AppTheme.themeData(AppThemeType.light),
        localizationsDelegates: bullUiLocalizationsDelegates,
        home: Scaffold(
          body: SendAddressInput(
            label: 'Recipient',
            value: '',
            enabled: true,
            hint: 'Paste a payment address or invoice',
            pasteLabel: 'Paste',
            scanLabel: 'Scan',
            clearLabel: 'Clear',
            onInput: values.add,
            onPaste: _noop,
            onScan: _noop,
            validAddress: null,
            error: 'Invalid Bitcoin Payment Address or Invoice',
            kind: 'Bitcoin address',
          ),
        ),
      ),
    );
    final field = find.byType(TextField);
    expect(tester.widget<TextField>(field).readOnly, isFalse);
    final copy = BullUiLocalizations.of(
      tester.element(find.byType(SendAddressInput)),
    );
    expect(find.text(copy.sendErrorInvalidAddressOrInvoice), findsOneWidget);
    await tester.enterText(field, 'replacement');
    expect(values, isEmpty);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(values, ['replacement']);
  });
}

void _noop() {}
