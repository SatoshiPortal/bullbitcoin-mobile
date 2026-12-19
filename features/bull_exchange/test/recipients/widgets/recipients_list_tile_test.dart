import 'package:bull_ui/testing.dart';
import 'package:exchange/exchange.dart';
import 'package:bull_exchange/src/recipients/public/recipient_view_model.dart';
import 'package:bull_exchange/src/recipients/widgets/recipients_list_tile.dart';
import 'package:bull_exchange/bull_exchange.dart' show ExchangeLocalizations;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

const _iban = 'FR7616958000016918327146718';
final _recipient = RecipientViewModel(
  Recipient.create(
    recipientId: 'saved-sepa',
    userId: 'user',
    userNbr: 1,
    isArchived: false,
    createdAt: DateTime.utc(2026),
    updatedAt: DateTime.utc(2026),
    details: SepaEurDetails.create(
      iban: _iban,
      isCorporate: false,
      firstname: 'Satoshi',
      lastname: 'Nakamoto',
    ),
  ),
);

void main() {
  testWidgets('names the pick action and the details button apart', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    var picks = 0;
    var details = 0;

    Future<ExchangeLocalizations> pumpTile({bool enabled = true}) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(extensions: testBullExtensions),
          localizationsDelegates: ExchangeLocalizations.localizationsDelegates,
          supportedLocales: ExchangeLocalizations.supportedLocales,
          home: Scaffold(
            body: RecipientsListTile(
              recipient: _recipient,
              onTap: enabled ? () => picks++ : null,
              onDetails: () => details++,
            ),
          ),
        ),
      );
      return ExchangeLocalizations.of(
        tester.element(find.byType(RecipientsListTile)),
      );
    }

    final loc = await pumpTile();
    final pick = find.bySemanticsLabel(RegExp('^Satoshi Nakamoto'));
    expect(tester.getSemantics(pick).getSemanticsData().label, contains(_iban));
    expect(
      tester.getSemantics(pick),
      isSemantics(isButton: true, isEnabled: true, hasTapAction: true),
    );
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));

    await tester.tap(find.text('Satoshi Nakamoto'));
    expect(picks, 1);
    await tester.tap(find.byTooltip(loc.recipientsShowDetails));
    expect(details, 1);
    expect(picks, 1);

    await pumpTile(enabled: false);
    await tester.tap(find.text('Satoshi Nakamoto'), warnIfMissed: false);
    expect(picks, 1);
    await tester.tap(find.byTooltip(loc.recipientsShowDetails));
    expect(details, 2);
    semantics.dispose();
  });
}
