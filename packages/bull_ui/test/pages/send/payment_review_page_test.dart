import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/pages.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart' show Intl;
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart' show BitcoinUnit;

void main() {
  testWidgets('review preserves the default Intl locale for fiat', (
    tester,
  ) async {
    final previous = Intl.defaultLocale;
    addTearDown(() => Intl.defaultLocale = previous);
    Intl.defaultLocale = 'en_US';
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(
          extensions: testBullExtensions,
          textTheme: testBullTypography.toTextTheme(),
        ),
        locale: const Locale('fr'),
        supportedLocales: BullUiLocalizations.supportedLocales,
        localizationsDelegates: bullUiLocalizationsDelegates,
        home: BullAmountScope(
          snapshot: const BullAmountSnapshot(
            unit: BitcoinUnit.sats,
            hideAmounts: false,
            isReady: true,
          ),
          writeUnit: (_) async => false,
          child: PaymentReviewPage(
            unit: BitcoinUnit.btc,
            data: const PaymentReviewData(
              recipientSat: 50000,
              feeSat: null,
              debitSat: null,
              recipients: [],
              estimated: false,
              awaitingAmounts: false,
              lightning: false,
              multipleRecipients: false,
              isSelfTransfer: false,
              fiat: (currency: 'USD', rate: 2469000),
            ),
            loading: false,
            working: false,
            warnings: const (
              feePercent: null,
              providerFeePercent: null,
              slow: false,
              unconfidential: false,
            ),
            onBack: () {},
            footer: const SizedBox.shrink(),
          ),
        ),
      ),
    );
    expect(find.text('−0,0005'), findsOneWidget);
    expect(find.text('≈ 1,234.50 USD'), findsOneWidget);
  });

  testWidgets('review keeps the facts ordered and names all actions', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    try {
      var notes = 0;
      var confirms = 0;
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(
            extensions: testBullExtensions,
            textTheme: testBullTypography.toTextTheme(),
          ),
          localizationsDelegates: bullUiLocalizationsDelegates,
          home: BullAmountScope(
            snapshot: const BullAmountSnapshot(
              unit: BitcoinUnit.sats,
              hideAmounts: false,
              isReady: true,
            ),
            writeUnit: (_) async => false,
            child: PaymentReviewPage(
              unit: BitcoinUnit.sats,
              data: const PaymentReviewData(
                recipientSat: 50000,
                feeSat: 200,
                debitSat: 50200,
                estimated: false,
                awaitingAmounts: false,
                lightning: false,
                isSelfTransfer: false,
                multipleRecipients: true,
                recipients: [
                  (
                    value: 'External',
                    amountSat: null,
                    conversion: null,
                    onOpen: null,
                  ),
                  (
                    value: 'My wallet',
                    amountSat: null,
                    conversion: null,
                    onOpen: null,
                  ),
                ],
                note: 'Coffee',
              ),
              warnings: const (
                feePercent: 12.25,
                providerFeePercent: null,
                slow: false,
                unconfidential: false,
              ),
              loading: false,
              working: false,
              onBack: () {},
              onNote: () => notes++,
              footer: PaymentReviewAction(
                kind: PaymentReviewActionKind.confirm,
                onPressed: () => confirms++,
              ),
            ),
          ),
        ),
      );
      expect(find.text('−50,000'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('External')).dy,
        lessThan(tester.getTopLeft(find.text('My wallet')).dy),
      );
      expect(
        tester.getTopLeft(find.text('High fee warning')).dy,
        greaterThan(tester.getBottomLeft(find.text('−50,200 sats')).dy),
      );
      expect(
        tester.getSemantics(find.bySemanticsLabel('Send')),
        isSemantics(label: 'Send', isHeader: true),
      );
      expect(find.byTooltip('Back'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('Edit: Note, Coffee'));
      await tester.tap(find.bySemanticsLabel('Confirm'));
      expect((notes, confirms), (1, 1));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    } finally {
      handle.dispose();
    }
  });
}
