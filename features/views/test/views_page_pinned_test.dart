import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:views_pages/views_pages.dart';

void main() {
  testWidgets('ViewsPage pins Add View at viewport bottom with long list', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 320);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: const [
          ViewsLocalizations.delegate,
          ...bullUiLocalizationsDelegates,
        ],
        theme: testBullThemeData(Brightness.light),
        home: ViewsPage(
          views: [
            for (var i = 0; i < 12; i++)
              (
                id: 'v$i',
                name: 'View $i',
                protected: false,
                active: i == 0,
                onActivate: () {},
                onRename: () {},
                onDelete: null,
              ),
          ],
          onBack: () {},
          onAdd: () {},
          failureMessage: null,
          background: null,
        ),
      ),
    );
    await tester.pumpAndSettle();

    final addButton = find.byType(BullButton);
    final bottom = tester.getBottomLeft(addButton).dy;
    expect(bottom, greaterThanOrEqualTo(320 - BullSpacing.lg - 8));
    expect(bottom, lessThanOrEqualTo(320));
  });
}
