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
              isSweep: true,
              loading: false,
              recipient: SendAddressInput(
                showLabel: true,
                value: address,
                enabled: true,
                onInput: null,
                onPaste: () {},
                onScan: () {},
                validAddress: const Text(address),
                error: null,
                kind: SendDestinationKind.lightningInvoice,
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
        expect(
          find.bySemanticsLabel('1: ${copy.sendRecipient}'),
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

  testWidgets('a recipient without an input action cannot be edited', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.themeData(AppThemeType.light),
        localizationsDelegates: bullUiLocalizationsDelegates,
        home: const Scaffold(
          body: SendAddressInput(
            showLabel: true,
            value: '',
            enabled: true,
            onInput: null,
            onPaste: _noop,
            onScan: _noop,
            validAddress: null,
            error: SendDestinationError.invalid,
            kind: SendDestinationKind.bitcoin,
            amountSat: null,
          ),
        ),
      ),
    );
    expect(tester.widget<TextField>(find.byType(TextField)).readOnly, isTrue);
    final copy = BullUiLocalizations.of(
      tester.element(find.byType(SendAddressInput)),
    );
    expect(find.text(copy.sendErrorInvalidAddressOrInvoice), findsOneWidget);
  });
}

void _noop() {}
