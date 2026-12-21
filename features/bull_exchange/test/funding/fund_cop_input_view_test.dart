import 'package:bull_exchange/bull_exchange.dart' show ExchangeLocalizations;
import 'package:bull_exchange/src/funding/views/fund_cop_input_view.dart';
import 'package:bull_ui/bull_ui.dart'
    show BullNotice, BullNoticeTone, bullUiLocalizationsDelegate;
import 'package:bull_ui/testing.dart';
import 'package:exchange/exchange.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('COP daily limit notice uses warning tone, not error', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: testBullExtensions),
        localizationsDelegates: const [
          ...ExchangeLocalizations.localizationsDelegates,
          bullUiLocalizationsDelegate,
        ],
        supportedLocales: ExchangeLocalizations.supportedLocales,
        home: FundCopInputView(
          institutions: [
            FundingInstitution.create(code: '001', name: 'Test Bank'),
          ],
          senderName: 'Alice Example',
          busy: false,
          onEvent: (_) {},
        ),
      ),
    );
    await tester.pump();

    final notice = tester.widget<BullNotice>(find.byType(BullNotice));
    expect(notice.tone, BullNoticeTone.warning);
  });

  testWidgets('COP amount field has an accessible name from its caption', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: testBullExtensions),
        localizationsDelegates: const [
          ...ExchangeLocalizations.localizationsDelegates,
          bullUiLocalizationsDelegate,
        ],
        supportedLocales: ExchangeLocalizations.supportedLocales,
        home: FundCopInputView(
          institutions: [
            FundingInstitution.create(code: '001', name: 'Test Bank'),
          ],
          senderName: 'Alice Example',
          busy: false,
          onEvent: (_) {},
        ),
      ),
    );
    await tester.pump();

    final l10n = ExchangeLocalizations.of(
      tester.element(find.byType(FundCopInputView)),
    );
    final named = find.bySemanticsLabel(l10n.fundExchangeCopAmount);
    expect(named, findsOneWidget);
    final data = tester.getSemantics(named).getSemanticsData();
    expect(data.flagsCollection.isTextField, isTrue);
    semantics.dispose();
  });
}
