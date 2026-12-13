import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart'
    show
        BottomSheet,
        BoxDecoration,
        Builder,
        Clip,
        Container,
        DecoratedBox,
        ElevatedButton,
        RoundedRectangleBorder,
        Size;
import 'package:flutter_test/flutter_test.dart';

import 'test_app.dart';

void main() {
  testWidgets('opens on paper with rounded corners, a red rule and a handle', (
    tester,
  ) async {
    await tester.pumpWidget(
      wrapWithTheme(
        Builder(
          builder: (context) => ElevatedButton(
            onPressed: () => BullBottomSheet.show<void>(
              context: context,
              child: const Text('Sheet body'),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.text('Sheet body'), findsOneWidget);
    final sheet = tester.widget<BottomSheet>(find.byType(BottomSheet));
    expect(sheet.backgroundColor, testBullTheme.sheetBackground);
    final shape = sheet.shape! as RoundedRectangleBorder;
    expect(
      shape.borderRadius,
      BorderRadius.vertical(top: Radius.circular(BullShapes.standard.sheet)),
    );
    expect(shape.side, BorderSide.none);
    expect(sheet.clipBehavior, Clip.antiAlias);

    final chrome = find.byType(BullBottomSheet);
    final rule = tester.widget<DecoratedBox>(
      find.descendant(of: chrome, matching: find.byType(DecoratedBox)).first,
    );
    expect(
      rule.decoration,
      BoxDecoration(
        border: Border(top: BorderSide(color: testBullTheme.primary, width: 3)),
      ),
    );
    final handle = find.descendant(
      of: chrome,
      matching: find.byType(Container),
    );
    expect(tester.getSize(handle), const Size(40, 4));
    expect(
      tester.widget<Container>(handle).decoration,
      BoxDecoration(
        color: testBullTheme.outline,
        borderRadius: BorderRadius.circular(BullShapes.standard.dot),
      ),
    );
    expect(
      tester.getRect(handle).bottom,
      lessThan(tester.getRect(find.text('Sheet body')).top),
    );
  });
}
