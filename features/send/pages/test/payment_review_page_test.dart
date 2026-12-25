import 'package:send_pages/send_pages.dart'
    show
        PaymentReviewAction,
        PaymentReviewData,
        PaymentReviewFeeKind,
        PaymentReviewPage,
        SendLocalizations;
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart' show Intl;
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart' show BitcoinUnit;

void main() {
  Widget app(Widget page, {Locale locale = const Locale('en')}) => MaterialApp(
    theme: ThemeData(
      extensions: testBullExtensions,
      textTheme: testBullTypography.toTextTheme(),
    ),
    locale: locale,
    supportedLocales: BullUiLocalizations.supportedLocales,
    localizationsDelegates: const [
      SendLocalizations.delegate,
      ...bullUiLocalizationsDelegates,
    ],
    home: BullAmountScope(
      snapshot: const BullAmountSnapshot(
        unit: BitcoinUnit.sats,
        hideAmounts: false,
        isReady: true,
      ),
      writeUnit: (_) async => false,
      child: page,
    ),
  );

  const data = PaymentReviewData(
    recipientSat: 50000,
    debitSat: 50200,
    feeSat: 200,
    recipients: [
      (value: 'External', amountSat: null, conversion: null, onOpen: null),
      (value: 'My wallet', amountSat: null, conversion: null, onOpen: null),
    ],
    estimated: false,
    feeComponents: [(kind: PaymentReviewFeeKind.network, sats: 200)],
    lightning: false,
    multipleRecipients: true,
    isSelfTransfer: false,
    note: 'Coffee',
    fiat: (currency: 'USD', rate: 2469000),
    awaitingAmounts: false,
    swapFeeSheet: false,
    lightningSwapExplanation: false,
  );

  testWidgets('review preserves the historical Intl locale for fiat', (
    tester,
  ) async {
    final previous = Intl.defaultLocale;
    addTearDown(() => Intl.defaultLocale = previous);
    Intl.defaultLocale = 'en_US';
    await tester.pumpWidget(
      app(
        PaymentReviewPage(
          data: data,
          unit: BitcoinUnit.btc,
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
        locale: const Locale('fr'),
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
        app(
          PaymentReviewPage(
            unit: BitcoinUnit.sats,
            data: data,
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
              kind: .confirm,
              onPressed: () => confirms++,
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
