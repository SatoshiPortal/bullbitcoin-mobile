import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  for (final routeAvoidsKeyboard in [true, false]) {
    for (final scale in [1.0, 2.0]) {
      testWidgets('note editor fits above the keyboard '
          '(route avoidance: $routeAvoidsKeyboard, text scale: $scale)', (
        tester,
      ) async {
        const height = 915.0;
        const keyboardInset = 341.0;
        const keyboardTop = height - keyboardInset;
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(412, height);
        tester.view.padding = const FakeViewPadding(top: 50);
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        var saved = '';
        await tester.pumpWidget(
          wrapWithTheme(
            Builder(
              builder: (context) => BullButton.primary(
                label: 'Add note',
                onPressed: () => BullBottomSheet.show<void>(
                  context: context,
                  avoidKeyboard: routeAvoidsKeyboard,
                  child: BullNoteSheet(
                    title: 'Add note',
                    inputLabel: 'Write a note',
                    saveLabel: 'Save',
                    onSave: (value) => saved = value,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Add note'));
        await tester.pumpAndSettle();
        final editor = find.byType(EditableText);
        final field = find.byType(BullInputText);
        final viewport = find.descendant(
          of: find.byType(BullNoteSheet),
          matching: find.byType(SingleChildScrollView),
        );
        final save = find.bySemanticsLabel('Save');
        await tester.enterText(editor, 'Sample note');
        tester.view.viewInsets = const FakeViewPadding(bottom: keyboardInset);
        await tester.pumpAndSettle();

        final renderEditor = tester
            .state<EditableTextState>(editor)
            .renderEditable;
        final editBounds =
            renderEditor.localToGlobal(Offset.zero) & renderEditor.size;
        final fieldBounds = tester.getRect(field);
        final viewportBounds = tester.getRect(viewport);
        final saveBounds = tester.getRect(save);
        expect(fieldBounds.bottom, lessThan(saveBounds.top));
        expect(editBounds.top, greaterThanOrEqualTo(viewportBounds.top));
        expect(editBounds.bottom, lessThanOrEqualTo(viewportBounds.bottom));
        expect(
          editBounds.height,
          greaterThanOrEqualTo(renderEditor.preferredLineHeight),
        );
        expect(saveBounds.bottom, closeTo(keyboardTop - BullSpacing.lg, 0.1));
        expect(
          viewportBounds.height,
          closeTo(fieldBounds.height + BullSpacing.sm * 2, 0.1),
        );
        expect(tester.takeException(), isNull);

        await tester.tap(save);
        expect(saved, 'Sample note');
      });
    }
  }

  testWidgets('note editor removes pasted line breaks and saves with Done', (
    tester,
  ) async {
    final saved = <String>[];
    await tester.pumpWidget(
      wrapWithTheme(
        Builder(
          builder: (context) => BullButton.primary(
            label: 'Open note',
            onPressed: () => BullBottomSheet.show<void>(
              context: context,
              child: BullNoteSheet(
                title: 'Add note',
                inputLabel: 'Write a note',
                saveLabel: 'Save',
                onSave: saved.add,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open note'));
    await tester.pumpAndSettle();
    final editor = find.byType(EditableText);
    expect(find.text('Write a note'), findsOneWidget);
    await tester.enterText(editor, '  ');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    expect(saved, isEmpty);

    await tester.enterText(editor, '  Bank\ntransfer\r\ninvoice\r42  ');
    await tester.pump();
    final input = tester.widget<EditableText>(editor);
    expect(input.maxLines, 1);
    expect(input.textInputAction, TextInputAction.done);
    expect(input.controller.text, '  Banktransferinvoice42  ');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    expect(saved, ['Banktransferinvoice42']);
  });
}
