import 'package:bull_ui/pages/coins/coins_selection_bar.dart';
import 'package:bull_ui/app_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('shows Send and Sweep only for fully spendable coins', (
    tester,
  ) async {
    var sends = 0;
    var sweeps = 0;
    Widget buildApp({required bool anyFrozen}) => MaterialApp(
      theme: AppTheme.themeData(AppThemeType.light),
      home: Scaffold(
        bottomNavigationBar: CoinsSelectionBar(
          data: (
            summary: '2 selected · 75,000 sats',
            send: 'Send',
            sweep: 'Sweep',
            freeze: 'Freeze',
            unfreeze: 'Unfreeze',
            canSpend: !anyFrozen,
            canFreeze: true,
            canUnfreeze: anyFrozen,
          ),
          onSend: () => sends++,
          onSweep: () => sweeps++,
          onFreeze: () {},
          onUnfreeze: () {},
        ),
      ),
    );

    await tester.pumpWidget(buildApp(anyFrozen: false));

    expect(find.text('Send'), findsOneWidget);
    expect(find.text('Sweep'), findsOneWidget);
    expect(find.textContaining('75,000'), findsOneWidget);

    await tester.tap(find.text('Send'));
    await tester.tap(find.text('Sweep'));

    expect(sends, 1);
    expect(sweeps, 1);

    await tester.pumpWidget(buildApp(anyFrozen: true));

    expect(find.text('Send'), findsNothing);
    expect(find.text('Sweep'), findsNothing);
  });
}
