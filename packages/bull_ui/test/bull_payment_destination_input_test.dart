import 'dart:ui' show SemanticsAction, Tristate;

import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';

import 'test_app.dart';

void main() {
  Widget field({
    String value = '',
    String? label = 'Destination',
    bool recognised = false,
    bool enabled = true,
    String? error,
    TextInputType keyboardType = TextInputType.text,
    ValueChanged<String>? onChanged,
    VoidCallback? onScan,
    ValueChanged<String>? onCommitted,
    ValueChanged<String>? onDraftChanged,
  }) => wrapWithTheme(
    BullPaymentDestinationInput(
      value: value,
      onChanged: onChanged ?? (_) {},
      onCommitted: onCommitted,
      onDraftChanged: onDraftChanged,
      label: label,
      hint: 'Address',
      scanLabel: 'Scan',
      clearLabel: recognised ? 'Clear' : null,
      onScan: onScan ?? () {},
      recognised: recognised,
      enabled: enabled,
      kind: 'Bitcoin address',
      error: error,
      keyboardType: keyboardType,
    ),
  );

  testWidgets('commit mode reports the text only when the field is left', (
    tester,
  ) async {
    final changed = <String>[];
    final committed = <String>[];
    await tester.pumpWidget(
      field(onChanged: changed.add, onCommitted: committed.add),
    );
    await tester.tap(find.byType(EditableText));
    await tester.pump();
    await typeText(tester, 'ishi@walletofsatoshi.com');
    await tester.pump();
    expect(changed, isEmpty);
    expect(committed, isEmpty);

    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(committed, ['ishi@walletofsatoshi.com']);
    expect(changed, isEmpty);
  });

  testWidgets('commit mode reports a keyboard paste at once', (tester) async {
    final committed = <String>[];
    await tester.pumpWidget(field(onCommitted: committed.add));
    await tester.tap(find.byType(EditableText));
    await tester.pump();
    await typeText(tester, 'is');
    expect(committed, isEmpty);

    // Ctrl+V or the system Paste menu: the address lands in one edit.
    await tester.enterText(
      find.byType(EditableText),
      'ishi@walletofsatoshi.com',
    );
    await tester.pump();
    expect(committed, ['ishi@walletofsatoshi.com']);
    expect(
      FocusManager.instance.primaryFocus?.context?.widget,
      isNot(isA<EditableText>()),
    );
  });

  testWidgets('echoing each draft cannot consume its eventual commit', (
    tester,
  ) async {
    var draft = '';
    final commits = <String>[];
    await tester.pumpWidget(
      StatefulBuilder(
        builder: (_, setState) => field(
          value: draft,
          onDraftChanged: (text) => setState(() => draft = text),
          onCommitted: commits.add,
        ),
      ),
    );
    await tester.tap(find.byType(EditableText));
    await tester.pump();
    await typeText(tester, 'fixture');
    await tester.pump();
    expect(draft, 'fixture');
    expect(commits, isEmpty);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(commits, ['fixture']);
  });

  testWidgets('commit mode keeps typed text when the host rebuilds', (
    tester,
  ) async {
    await tester.pumpWidget(field(onCommitted: (_) {}));
    await tester.tap(find.byType(EditableText));
    await tester.pump();
    await typeText(tester, 'ishi@wal');
    await tester.pumpWidget(field(onCommitted: (_) {}));
    expect(find.text('ishi@wal'), findsOneWidget);
  });

  testWidgets('commit mode hides an old error while typing', (tester) async {
    await tester.pumpWidget(
      field(value: 'nope', error: 'Invalid', onCommitted: (_) {}),
    );
    expect(find.text('Invalid'), findsOneWidget);
    await tester.tap(find.byType(EditableText));
    await tester.pump();
    expect(find.text('Invalid'), findsNothing);
  });

  testWidgets('scan while typing does not commit the typed text', (
    tester,
  ) async {
    final committed = <String>[];
    var scans = 0;
    await tester.pumpWidget(
      field(onCommitted: committed.add, onScan: () => scans++),
    );
    await tester.tap(find.byType(EditableText));
    await tester.pump();
    await typeText(tester, 'ishi@w');
    await tester.tap(find.byTooltip('Scan'));
    await tester.pump();
    expect(scans, 1);
    expect(committed, isEmpty);
  });

  testWidgets('a recognised prefix does not lock the field while typing', (
    tester,
  ) async {
    await tester.pumpWidget(field());
    await tester.tap(find.byType(EditableText));
    await tester.pump();
    await tester.enterText(find.byType(EditableText), 'ishi@w');
    await tester.pumpWidget(field(value: 'ishi@w', recognised: true));
    expect(find.byType(EditableText), findsOneWidget);

    await tester.enterText(
      find.byType(EditableText),
      'ishi@walletofsatoshi.com',
    );
    await tester.pumpWidget(
      field(value: 'ishi@walletofsatoshi.com', recognised: true),
    );
    expect(find.byType(EditableText), findsOneWidget);

    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump();
    expect(find.byType(EditableText), findsNothing);
    expect(find.text('ishi@walletofsatoshi.com'), findsOneWidget);
  });

  testWidgets('a pasted destination shows as recognised at once', (
    tester,
  ) async {
    await tester.pumpWidget(field(value: 'bc1example', recognised: true));
    expect(find.byType(EditableText), findsNothing);
    expect(find.text('bc1example'), findsOneWidget);
  });

  testWidgets('the destination name stays on the editable node', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    for (final value in ['', 'bc1example']) {
      await tester.pumpWidget(field(value: value));
      final fieldFinder = find.byType(EditableText);
      expect(
        tester.getSemantics(fieldFinder).getSemanticsData().label,
        'Destination',
      );
      await tester.tap(fieldFinder);
      await tester.pump();
      final editor = tester.getSemantics(fieldFinder);
      final data = editor.getSemanticsData();
      expect(data.label, 'Destination');
      expect(data.value, value);
      expect(data.flagsCollection.isTextField, isTrue);
      expect(data.hasAction(SemanticsAction.setText), isTrue);
      expect(find.bySemanticsLabel('Paste'), findsNothing);
      expect(find.bySemanticsLabel('Scan'), findsOneWidget);
      expect(tester, meetsGuideline(labeledTapTargetGuideline));
    }

    await tester.pumpWidget(field(label: null, value: 'bc1example'));
    final editor = tester.getSemantics(find.byType(EditableText));
    expect(editor.getSemanticsData().label, 'Address');
    semantics.dispose();
  });

  testWidgets('invalid input stays editable with native keyboard and actions', (
    tester,
  ) async {
    var typed = '';
    var scanned = false;
    await tester.pumpWidget(
      field(
        value: 'bad',
        error: 'Invalid address',
        keyboardType: TextInputType.emailAddress,
        onChanged: (value) => typed = value,
        onScan: () => scanned = true,
      ),
    );
    final input = tester.widget<TextField>(find.byType(TextField));
    expect(input.keyboardType, TextInputType.emailAddress);
    expect(input.autocorrect, isFalse);
    expect(input.enableSuggestions, isFalse);
    expect(input.smartQuotesType, SmartQuotesType.disabled);
    expect(input.smartDashesType, SmartDashesType.disabled);
    expect(input.textCapitalization, TextCapitalization.none);
    expect(find.text('Invalid address'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'new value');
    expect(typed, 'new value');
    await tester.tap(find.byTooltip('Scan'));
    expect(scanned, isTrue);
  });

  testWidgets('valid value opens its actions in a sheet and keeps scan', (
    tester,
  ) async {
    var cleared = false;
    await tester.pumpWidget(
      field(
        value: 'bc1example',
        recognised: true,
        onChanged: (value) => cleared = value.isEmpty,
      ),
    );
    expect(find.text('bc1example'), findsOneWidget);
    expect(find.text('Bitcoin address'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    expect(find.byTooltip('Paste'), findsNothing);
    expect(find.byTooltip('Scan'), findsOneWidget);
    await tester.tap(find.byType(BullValueLink));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Clear'));
    await tester.pumpAndSettle();
    expect(cleared, isTrue);
  });

  testWidgets(
    'external updates synchronize without resetting typed selection',
    (tester) async {
      await tester.pumpWidget(field(value: 'abc'));
      final controller = tester
          .widget<TextField>(find.byType(TextField))
          .controller;
      controller?.selection = const TextSelection.collapsed(offset: 1);
      await tester.pumpWidget(field(value: 'abc'));
      expect(controller?.selection.baseOffset, 1);
      await tester.pumpWidget(field(value: 'replacement'));
      expect(controller?.text, 'replacement');
      expect(controller?.selection.baseOffset, 'replacement'.length);
    },
  );

  testWidgets(
    'unlabelled disabled field starts at its input and ignores actions',
    (tester) async {
      var tapped = false;
      await tester.pumpWidget(
        wrapWithTheme(
          BullPaymentDestinationInput(
            value: '',
            onChanged: (_) {},
            hint: 'Address',
            scanLabel: 'Scan',
            onScan: () => tapped = true,
            enabled: false,
          ),
        ),
      );
      expect(tester.widget<TextField>(find.byType(TextField)).enabled, isFalse);
      await tester.tap(find.byTooltip('Scan'), warnIfMissed: false);
      expect(tapped, isFalse);
    },
  );

  testWidgets(
    'an invalid address stays directly editable without a clear cross',
    (tester) async {
      await tester.pumpWidget(field(error: 'Invalid address'));
      expect(find.bySemanticsLabel('Clear'), findsNothing);
      await tester.enterText(find.byType(EditableText), 'not-an-address');
      await tester.pump();

      final clear = find.bySemanticsLabel('Clear');
      expect(clear, findsNothing);
      await tester.enterText(find.byType(EditableText), '');
      await tester.pump();
      expect(
        tester.widget<EditableText>(find.byType(EditableText)).controller.text,
        isEmpty,
      );
      expect(find.bySemanticsLabel('Clear'), findsNothing);
    },
  );

  testWidgets('recognised destinations have Clear and Copy, never Edit', (
    tester,
  ) async {
    const address = 'bc1qexample';
    var value = address;
    final committed = <String>[];
    final copied = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          final text = (call.arguments as Map<Object?, Object?>)['text'];
          if (text is String) copied.add(text);
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await tester.pumpWidget(
      StatefulBuilder(
        builder: (_, setState) => field(
          value: value,
          recognised: value.isNotEmpty,
          onCommitted: (text) {
            committed.add(text);
            setState(() => value = text);
          },
        ),
      ),
    );
    final link = find.byType(BullValueLink);
    await tester.longPress(link);
    await tester.pumpAndSettle();
    expect(copied, [address]);
    expect(find.byType(BullValueSheet), findsNothing);
    expect(find.byType(EditableText), findsNothing);
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    await tester.tap(link);
    await tester.pumpAndSettle();
    final sheet = find.byType(BullValueSheet);
    expect(sheet, findsOneWidget);
    expect(
      find.descendant(of: sheet, matching: find.text('Copy')),
      findsOneWidget,
    );
    expect(find.text('Edit'), findsNothing);
    expect(
      tester
          .widget<EditableText>(
            find.descendant(of: sheet, matching: find.byType(EditableText)),
          )
          .readOnly,
      isTrue,
    );
    await tester.tap(find.text('Clear'));
    await tester.pumpAndSettle();
    expect(committed, ['']);
    expect(link, findsNothing);
    final editor = find.byType(EditableText);
    expect(tester.widget<EditableText>(editor).controller.text, isEmpty);
    await tester.enterText(editor, 'b');
    expect(tester.widget<EditableText>(editor).controller.text, 'b');
    expect(committed, ['']);
  });
  testWidgets(
    'disabled recognised values announce their value without actions',
    (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        await tester.pumpWidget(
          field(value: 'bc1qexample', recognised: true, enabled: false),
        );
        final data = tester
            .getSemantics(find.bySemanticsLabel('Destination'))
            .getSemanticsData();
        expect(data.value, 'bc1qexample');
        expect(data.flagsCollection.isEnabled, Tristate.isFalse);
        expect(data.hasAction(SemanticsAction.tap), isFalse);
        expect(data.hasAction(SemanticsAction.longPress), isFalse);
        expect(find.byType(BullValueLink), findsNothing);
      } finally {
        semantics.dispose();
      }
    },
  );
}

/// Types [text] into the field one keystroke at a time, as a person would.
Future<void> typeText(WidgetTester tester, String text) async {
  for (var i = 1; i <= text.length; i++) {
    await tester.enterText(find.byType(EditableText), text.substring(0, i));
  }
}
