import 'package:bull_ui/bull_ui.dart' show BullShortcut;
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shortcuts_pages/shortcuts_pages.dart';

void main() {
  testWidgets('the Exchange row is fixed: Buy, Sell, Pay, Activity, no More', (
    tester,
  ) async {
    final opened = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: testBullExtensions),
        localizationsDelegates: const [ShortcutsLocalizations.delegate],
        home: Scaffold(
          body: ExchangeShortcutsCard(
            onBuy: () => opened.add('buy'),
            onSell: () => opened.add('sell'),
            onPay: () => opened.add('pay'),
            onActivity: () => opened.add('activity'),
          ),
        ),
      ),
    );

    final row = tester.widgetList<BullShortcut>(find.byType(BullShortcut));
    expect(row.map((action) => action.label), [
      'Buy',
      'Sell',
      'Pay',
      'Activity',
    ]);
    // Nothing to customize behind a long press.
    expect(row.map((action) => action.onLongPress), everyElement(isNull));

    for (final label in ['Buy', 'Sell', 'Pay', 'Activity']) {
      await tester.tap(find.text(label));
    }
    expect(opened, ['buy', 'sell', 'pay', 'activity']);
  });
}
