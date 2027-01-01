import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:settings_pages/settings_pages.dart';

void main() {
  testWidgets(
    'showErrorReportingConsent pins primary action at viewport bottom',
    (tester) async {
      tester.view.physicalSize = const Size(390, 280);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: const [...bullUiLocalizationsDelegates],
          theme: testBullThemeData(Brightness.light),
          home: Builder(
            builder: (context) => BullButton.primary(
              label: 'Open',
              onPressed: () => showErrorReportingConsent(
                context,
                title: 'Error reporting',
                paragraphs: List.filled(10, (
                  text: 'Long consent paragraph explaining error reporting.',
                  emphasized: false,
                )),
                cancelLabel: 'Cancel',
                acceptLabel: 'Accept',
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('OPEN'));
      await tester.pumpAndSettle();

      final acceptButton = find.byType(BullButton).last;
      final bottom = tester.getBottomLeft(acceptButton).dy;
      expect(bottom, greaterThanOrEqualTo(280 - BullSpacing.lg - 8));
      expect(bottom, lessThanOrEqualTo(280));
    },
  );
}
