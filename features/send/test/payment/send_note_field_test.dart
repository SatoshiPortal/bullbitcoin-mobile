import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:label_editor/label_editor.dart';
import 'package:material_ui/material_ui.dart';
import 'package:send/src/payment/widgets/send_note_input.dart';
import 'package:send_pages/send_pages.dart';

final class _RouteObserver extends NavigatorObserver {
  int pushes = 0;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    pushes++;
  }
}

void main() {
  const outside = Key('outside note field');
  final editor = find.descendant(
    of: find.byType(SendNoteInput),
    matching: find.byType(TextField),
  );

  Future<void> host(WidgetTester tester, {NavigatorObserver? observer}) async {
    var draft = '';
    await tester.pumpWidget(
      MaterialApp(
        theme: testBullThemeData(Brightness.light),
        localizationsDelegates: const [
          SendLocalizations.delegate,
          LabelEditorLocalizations.delegate,
          ...bullUiLocalizationsDelegates,
        ],
        navigatorObservers: [?observer],
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(16),
            child: StatefulBuilder(
              builder: (context, setState) {
                final error = LabelEditor.validateNote(context, draft);
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text('Amount'),
                    SendNoteInput(
                      value: draft,
                      error: error,
                      onChanged: (value) => setState(() => draft = value),
                      onFinished: () {
                        if (error == null) {
                          setState(() => draft = draft.trim());
                        }
                      },
                      loadSuggestions: () async => {'Savings', 'Invoices'},
                    ),
                    TextButton(
                      key: outside,
                      onPressed: () {},
                      child: const Text('Outside the note'),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('note is named, stays inline and survives blur and Done', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    try {
      final observer = _RouteObserver();
      await host(tester, observer: observer);
      expect(find.text('Note'), findsNothing);
      expect(find.text('Add note'), findsNothing);
      expect(find.bySemanticsLabel(RegExp('Add note')), findsWidgets);
      final field = tester.getRect(find.byType(BullInputText));
      final label = tester.getRect(find.text('ADD NOTE'));
      expect(field.contains(label.center), isTrue);
      expect(
        label.bottom,
        lessThan(tester.getTopLeft(find.byType(EditableText)).dy),
      );
      expect(
        tester.getSize(find.byType(BullInputText)).height,
        greaterThanOrEqualTo(64),
      );

      await tester.enterText(editor, '  For tomorrow  ');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(outside));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(editor).controller?.text, 'For tomorrow');
      expect(tester.widget<TextField>(editor).focusNode?.hasFocus, isFalse);

      await tester.enterText(editor, 'On my way');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(editor).controller?.text, 'On my way');
      expect(tester.widget<TextField>(editor).focusNode?.hasFocus, isFalse);
      expect(observer.pushes, 1);
      expect(find.byType(BottomSheet), findsNothing);
      expect(find.text('Save'), findsNothing);
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('focus shows filtered chips that fill the note without blur', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    try {
      await host(tester);
      expect(find.byType(BullSuggestionChip), findsNothing);
      await tester.tap(editor);
      await tester.pumpAndSettle();
      expect(find.byType(BullSuggestionChip), findsNWidgets(2));

      await tester.enterText(editor, 'sav');
      await tester.pumpAndSettle();
      final chip = find.bySemanticsLabel('Savings');
      expect(chip, findsOneWidget);
      expect(find.bySemanticsLabel('Invoices'), findsNothing);
      final size = tester.getSize(chip);
      expect(size.width, greaterThanOrEqualTo(48));
      expect(size.height, greaterThanOrEqualTo(48));
      await tester.tap(chip);
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(editor).controller?.text, 'Savings');
      expect(tester.widget<TextField>(editor).focusNode?.hasFocus, isTrue);
      expect(find.byType(BullSuggestionChip), findsNothing);
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('invalid draft displays the localized note rule as helper', (
    tester,
  ) async {
    await host(tester);
    await tester.enterText(editor, 'Invalid: note');
    await tester.pumpAndSettle();
    expect(find.text('Note cannot contain the character :'), findsOneWidget);
    await tester.tap(find.byKey(outside));
    await tester.pumpAndSettle();
    expect(find.text('Note cannot contain the character :'), findsOneWidget);

    await tester.enterText(editor, 'Valid note');
    await tester.pumpAndSettle();
    expect(find.text('Note cannot contain the character :'), findsNothing);
  });
}
