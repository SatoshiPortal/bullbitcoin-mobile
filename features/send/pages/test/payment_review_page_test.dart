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
      (value: 'External', amountSat: null, conversion: null, actions: []),
      (value: 'My wallet', amountSat: null, conversion: null, actions: []),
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
        greaterThan(
          tester
              .getBottomLeft(find.text('−50,200 SATS', findRichText: true))
              .dy,
        ),
      );
      expect(
        tester.getSemantics(find.bySemanticsLabel('Send')),
        isSemantics(label: 'Send', isHeader: true),
      );
      expect(find.byTooltip('Back'), findsOneWidget);
      expect(find.text('Coffee'), findsOneWidget);
      expect(find.bySemanticsLabel('Edit: Note, Coffee'), findsNothing);
      await tester.tap(find.bySemanticsLabel('Confirm'));
      expect(confirms, 1);
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    } finally {
      handle.dispose();
    }
  });

  PaymentReviewData swapData({
    double? providerFeePercent,
    ({String currency, double rate})? fiat,
  }) => PaymentReviewData(
    recipientSat: 100000,
    debitSat: 100350,
    feeSat: 350,
    recipients: const [
      (value: 'lnbc1invoice', amountSat: null, conversion: null, actions: []),
    ],
    estimated: false,
    feeComponents: const [
      (kind: PaymentReviewFeeKind.lockup, sats: 100),
      (kind: PaymentReviewFeeKind.service, sats: 250),
    ],
    providerFeePercent: providerFeePercent,
    lightning: true,
    multipleRecipients: false,
    isSelfTransfer: false,
    fiat: fiat,
    awaitingAmounts: false,
    swapFeeSheet: true,
    lightningSwapExplanation: false,
  );

  Future<void> openFees(
    WidgetTester tester,
    PaymentReviewData data, {
    Locale locale = const Locale('en'),
  }) async {
    final previous = Intl.defaultLocale;
    addTearDown(() => Intl.defaultLocale = previous);
    Intl.defaultLocale = 'en_US';
    await tester.pumpWidget(
      app(
        PaymentReviewPage(
          data: data,
          unit: BitcoinUnit.sats,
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
        locale: locale,
      ),
    );
    await tester.ensureVisible(find.text('−350 SATS', findRichText: true));
    await tester.tap(find.text('−350 SATS', findRichText: true));
    await tester.pumpAndSettle();
  }

  testWidgets('the fee breakdown names the provider rate and the fiat value '
      'of every fee', (tester) async {
    final data = swapData(
      providerFeePercent: 0.25,
      fiat: (currency: 'USD', rate: 100000),
    );
    await tester.pumpWidget(
      app(
        PaymentReviewPage(
          data: data,
          unit: BitcoinUnit.sats,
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
    );
    expect(find.text('≈ 0.35 USD'), findsOneWidget);
    await openFees(tester, data);
    expect(find.text('Swap fee (0.25%)'), findsOneWidget);
    expect(find.text('Swap fee'), findsNothing);
    expect(find.text('−250 SATS', findRichText: true), findsOneWidget);
    expect(find.text('≈ 0.25 USD'), findsOneWidget);
    expect(find.text('−100 SATS', findRichText: true), findsOneWidget);
    expect(find.text('≈ 0.10 USD'), findsOneWidget);
    expect(find.text('≈ 0.35 USD'), findsNWidgets(2));
  });

  testWidgets('the provider rate follows the locale number format', (
    tester,
  ) async {
    await openFees(
      tester,
      swapData(providerFeePercent: 0.4),
      locale: const Locale('fr'),
    );
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is Text &&
            RegExp(r"^Frais d'échange \(0,4\s?%\)$")
                .hasMatch(widget.data ?? ''),
      ),
      findsOneWidget,
    );
  });

  testWidgets('the fee breakdown stays in sats without a rate or a price', (
    tester,
  ) async {
    await openFees(tester, swapData());
    expect(find.text('Swap fee'), findsOneWidget);
    expect(find.textContaining('%'), findsNothing);
    expect(find.text('−250 SATS', findRichText: true), findsOneWidget);
    expect(find.textContaining('USD'), findsNothing);
    expect(find.textContaining('≈'), findsNothing);
  });
}
