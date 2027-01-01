import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:settings_pages/settings_pages.dart';

void main() {
  testWidgets('WalletDeletionSheet pins primary action at viewport bottom', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 280);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: [
          SettingsLocalizations.delegate,
          ...bullUiLocalizationsDelegates,
        ],
        theme: testBullThemeData(Brightness.light),
        home: Material(
          child: WalletDeletionSheet(
            title: 'Delete wallet',
            message: List.filled(20, 'This action cannot be undone.').join(' '),
            deleteLabel: 'Delete',
            cancelLabel: 'Cancel',
            onConfirm: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final cancelButton = find.byType(BullButton).last;
    final bottom = tester.getBottomLeft(cancelButton).dy;
    expect(bottom, greaterThanOrEqualTo(280 - BullSpacing.lg - 8));
    expect(bottom, lessThanOrEqualTo(280));
  });
}
