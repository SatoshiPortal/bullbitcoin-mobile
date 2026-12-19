import 'dart:ui' show Tristate;

import 'package:bull_exchange/bull_exchange.dart' show ExchangeLocalizations;
import 'package:bull_exchange/src/dashboard/dca_list_tile.dart';
import 'package:bull_ui/bull_ui.dart' show BullSwitch;
import 'package:bull_ui/testing.dart';
import 'package:exchange/exchange.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart' show FormatAmount;
import 'package:material_ui/material_ui.dart';

Widget _app(Widget child) => MaterialApp(
  theme: ThemeData(extensions: testBullExtensions),
  localizationsDelegates: ExchangeLocalizations.localizationsDelegates,
  supportedLocales: ExchangeLocalizations.supportedLocales,
  home: Scaffold(body: child),
);

Widget _tile({required bool active, UserDca? dca}) => DcaListTile(
  hasDcaActive: active,
  dca: dca ?? UserDca(isActive: active),
  onActivate: () {},
  onDeactivate: () async {},
);

ExchangeLocalizations _labels(WidgetTester tester) =>
    ExchangeLocalizations.of(tester.element(find.byType(DcaListTile)));

void main() {
  testWidgets('the recurring-buy row is one switch named Recurring buy', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(_app(_tile(active: false)));

    final node = tester.getSemantics(find.byType(BullSwitch));
    expect(node.label, _labels(tester).exchangeRecurringBuyTitle);
    expect(node.getSemanticsData().flagsCollection.isToggled, Tristate.isFalse);

    handle.dispose();
  });

  testWidgets('a running recurring buy shows its amount and frequency', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      _app(
        _tile(
          active: true,
          dca: const UserDca(
            isActive: true,
            amount: 50,
            currency: FiatCurrency.cad,
            frequency: DcaBuyFrequency.weekly,
          ),
        ),
      ),
    );

    final labels = _labels(tester);
    final caption = labels.exchangeDcaHomeCaption(
      FormatAmount.fiat(50, 'CAD', simpleFormat: true),
      labels.exchangeEveryWeek,
    );
    expect(find.text(caption), findsOneWidget);
    final node = tester.getSemantics(find.byType(BullSwitch));
    expect(node.label, '${labels.exchangeRecurringBuyTitle}\n$caption');
    expect(node.getSemanticsData().flagsCollection.isToggled, Tristate.isTrue);

    handle.dispose();
  });
}
