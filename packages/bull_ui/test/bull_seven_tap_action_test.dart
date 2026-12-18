import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart' show BullSevenTapAction;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('requires seven taps and exposes a stable identifier', (
    tester,
  ) async {
    var unlocked = 0;
    final countdown = <int>[];
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.themeData(AppThemeType.light),
        home: Scaffold(
          body: BullSevenTapAction(
            semanticsIdentifier: 'wizard.superuser.unlock',
            label: 'Bull Bitcoin',
            onActivated: () => unlocked++,
            onRemainingTaps: countdown.add,
            child: const Text('Logo'),
          ),
        ),
      ),
    );
    final semantics = tester.ensureSemantics();
    expect(
      tester.getSemantics(find.byType(BullSevenTapAction)).identifier,
      'wizard.superuser.unlock',
    );
    for (var tap = 0; tap < 6; tap++) {
      await tester.tap(find.text('Logo'));
      await tester.pump();
    }
    expect(unlocked, 0);
    expect(countdown, [3, 2, 1]);
    await tester.tap(find.text('Logo'));
    await tester.pump();
    expect(unlocked, 1);
    expect(countdown, [3, 2, 1]);
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    semantics.dispose();
  });
}
