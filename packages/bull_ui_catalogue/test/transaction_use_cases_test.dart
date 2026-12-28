import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui_catalogue/main.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:widgetbook/widgetbook.dart' show runWidgetbook;

void main() {
  final previews = <String, Type>{
    'bullamounthero/signed-with-status': BullAmountHero,
    'bulltextlink/themed-status-tones': BullTextLink,
    'bullcopyvalue/copy-on-tap': BullCopyValue,
    'bullfeesheet/invoice-fees': BullFeeSheet,
    'bullidentifiersheet/full-transaction-identifier': BullIdentifierSheet,
    'bullnoterow/copy-or-delete-a-note': BullNoteRow,
    'bullnotesheet/new-empty-note': BullNoteSheet,
    'bullactionstack/primary-and-alternatives': BullActionStack,
    'bullnotice/tinted-warning-and-error': BullNotice,
    'bulldetailsskeleton/waiting-for-details': BullDetailsSkeleton,
    'bullstatusskeleton/waiting-for-status': BullStatusSkeleton,
  };

  for (final MapEntry(key: path, value: type) in previews.entries) {
    testWidgets('transaction preview $path', (tester) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(const SizedBox());
      runWidgetbook(
        catalogueConfig(initialRoute: '/?path=transactions/$path&preview'),
      );
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));
      if (type == BullFeeSheet ||
          type == BullIdentifierSheet ||
          type == BullNoteSheet) {
        await tester.tap(find.byType(BullButton));
        await tester.pumpAndSettle();
      }
      expect(find.byType(type), findsWidgets);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }
}
