import 'package:bull_exchange/bull_exchange.dart' show ExchangeLocalizations;
import 'package:bull_exchange/src/recipients/widgets/recipient_owner_choice.dart';
import 'package:bull_ui/bull_ui.dart' show BullScrollableColumn, BullSegmented;
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Future<ExchangeLocalizations> _pump(
  WidgetTester tester, {
  required bool onlyMine,
  required ValueChanged<bool> onChanged,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(extensions: testBullExtensions),
      localizationsDelegates: ExchangeLocalizations.localizationsDelegates,
      supportedLocales: ExchangeLocalizations.supportedLocales,
      // As in the new recipient form, whose column measures its children's
      // intrinsic height.
      home: Scaffold(
        body: BullScrollableColumn(
          children: [
            RecipientOwnerChoice(
              isMine: true,
              onlyMine: onlyMine,
              onChanged: onChanged,
            ),
          ],
        ),
      ),
    ),
  );
  expect(tester.takeException(), isNull);
  return ExchangeLocalizations.of(
    tester.element(find.byType(RecipientOwnerChoice)),
  );
}

void main() {
  testWidgets('whose account is one outlined segmented control', (
    tester,
  ) async {
    final picks = <bool>[];
    final loc = await _pump(tester, onlyMine: false, onChanged: picks.add);

    final control = tester.widget<BullSegmented>(find.byType(BullSegmented));
    expect(control.outlined, isTrue);
    await tester.tap(
      find.text(loc.recipientsAccountOwnerSomeoneElse.toUpperCase()),
    );
    await tester.pumpAndSettle();
    expect(picks, [false]);
  });

  testWidgets('someone else is disabled when only the own account is allowed', (
    tester,
  ) async {
    final loc = await _pump(tester, onlyMine: true, onChanged: (_) {});

    final control = tester.widget<BullSegmented>(find.byType(BullSegmented));
    expect(control.disabledItems, hasLength(1));
    expect(
      find.text(loc.recipientsAccountOwnerMine.toUpperCase()),
      findsOneWidget,
    );
  });
}
