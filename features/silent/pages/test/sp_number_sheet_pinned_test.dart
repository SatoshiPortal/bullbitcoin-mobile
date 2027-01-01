import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:silent_pages/silent_pages.dart';

void main() {
  testWidgets('SpMinScanAmountSheet pins primary action at viewport bottom', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 260);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: [
          SilentLocalizations.delegate,
          ...bullUiLocalizationsDelegates,
        ],
        theme: testBullThemeData(Brightness.light),
        home: Material(
          child: SpMinScanAmountSheet(
            title: 'Lookahead',
            initialAmount: 100,
            unitLabel: 'blocks',
            notes: List.filled(10, 'Long explanatory note about lookahead.'),
            saveLabel: 'Save',
            isValid: (v) => v > 0,
            onSave: (_) {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final button = find.byType(BullButton);
    final bottom = tester.getBottomLeft(button).dy;
    expect(bottom, greaterThanOrEqualTo(260 - BullSpacing.lg - 8));
    expect(bottom, lessThanOrEqualTo(260));
  });
}
