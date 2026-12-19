import 'dart:ui' show Tristate;

import 'package:bull_exchange/bull_exchange.dart' show ExchangeLocalizations;
import 'package:bull_exchange/src/autobuy/presentation/autobuy_bloc.dart';
import 'package:bull_exchange/src/autobuy/autobuy_home_card.dart';
import 'package:bull_ui/bull_ui.dart' show BullSwitch;
import 'package:bull_ui/testing.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Widget _app({required bool active}) => BlocProvider(
  create: (_) => AutoBuySwitchBloc(
    calls: null,
    active: active,
    restricted: false,
    onAccountChanged: () async {},
  ),
  child: MaterialApp(
    theme: ThemeData(extensions: testBullExtensions),
    localizationsDelegates: ExchangeLocalizations.localizationsDelegates,
    supportedLocales: ExchangeLocalizations.supportedLocales,
    home: Scaffold(body: AutoBuyHomeCard(onActivate: () {})),
  ),
);

ExchangeLocalizations _labels(WidgetTester tester) =>
    ExchangeLocalizations.of(tester.element(find.byType(AutoBuyHomeCard)));

void main() {
  testWidgets('the Auto-Buy row is one switch named by what it does', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(_app(active: false));

    final node = tester.getSemantics(find.byType(BullSwitch));
    final labels = _labels(tester);
    expect(node.label, '${labels.autoBuyTitle}\n${labels.autoBuyHomeCaption}');
    expect(node.getSemanticsData().flagsCollection.isToggled, Tristate.isFalse);

    handle.dispose();
  });

  testWidgets('the active Auto-Buy switch is on', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(_app(active: true));

    final node = tester.getSemantics(find.byType(BullSwitch));
    expect(node.getSemanticsData().flagsCollection.isToggled, Tristate.isTrue);

    handle.dispose();
  });

  testWidgets('turning off asks Keep it or Turn off', (tester) async {
    await tester.pumpWidget(_app(active: true));
    await tester.tap(find.byType(BullSwitch));
    await tester.pumpAndSettle();
    final labels = _labels(tester);
    expect(find.text(labels.autoBuyCancelTitle), findsOneWidget);
    expect(find.text(labels.autoBuyCancelMessage), findsOneWidget);
    expect(
      find.bySemanticsLabel(
        RegExp('^${labels.autoBuyKeepIt}\$', caseSensitive: false),
      ),
      findsOneWidget,
    );
    expect(
      find.bySemanticsLabel(
        RegExp('^${labels.autoBuyDeactivateConfirm}\$', caseSensitive: false),
      ),
      findsOneWidget,
    );
  });
}
