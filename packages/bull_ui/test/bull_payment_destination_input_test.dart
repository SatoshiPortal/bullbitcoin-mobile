import 'dart:ui' show SemanticsAction;

import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/pages.dart' show ReceiveAddressText;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_app.dart';

void main() {
  Widget field({
    String value = '',
    String? label = 'Destination',
    Widget? validAddress,
    String? error,
    TextInputType keyboardType = TextInputType.text,
    ValueChanged<String>? onChanged,
    VoidCallback? onPaste,
    VoidCallback? onScan,
    VoidCallback? onClear,
    ValueChanged<String>? onCommitted,
    bool wrapValidAddress = false,
  }) => wrapWithTheme(
    BullPaymentDestinationInput(
      value: value,
      onChanged: onChanged ?? (_) {},
      onCommitted: onCommitted,
      label: label,
      hint: 'Address',
      pasteLabel: 'Paste',
      scanLabel: 'Scan',
      clearLabel: 'Clear',
      onPaste: onPaste ?? () {},
      onScan: onScan ?? () {},
      onClear: onClear ?? () {},
      validAddress: validAddress,
      kind: 'Bitcoin address',
      error: error,
      keyboardType: keyboardType,
      wrapValidAddress: wrapValidAddress,
    ),
  );

  testWidgets('a recognised address shows whole when the field wraps it', (
    tester,
  ) async {
    const address =
        'lq1qqvxk052kf3qtkxmrakx50a9gc3smqad2ync54hzntjt980kfej9kkfe0247rp5h4yz'
        'mdftsahhw64uy8pzfe7cpg4fgykm7cv';
    Widget shown({required bool wrap}) => field(
      value: address,
      wrapValidAddress: wrap,
      validAddress: ReceiveAddressText(
        address,
        wrap: wrap,
        onOpen: () {},
        onCopy: () {},
      ),
    );
    double fieldHeight() => tester
        .getSize(
          find
              .ancestor(
                of: find.byType(ReceiveAddressText),
                matching: find.byType(Container),
              )
              .first,
        )
        .height;

    await tester.pumpWidget(shown(wrap: false));
    expect(find.text(address), findsNothing);
    expect(fieldHeight(), 56);

    await tester.pumpWidget(shown(wrap: true));
    expect(find.text(address), findsOneWidget);
    expect(fieldHeight(), greaterThan(56));
    expect(tester.takeException(), isNull);
  });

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

  testWidgets('paste while typing does not commit the typed text', (
    tester,
  ) async {
    final committed = <String>[];
    var pastes = 0;
    await tester.pumpWidget(
      field(onCommitted: committed.add, onPaste: () => pastes++),
    );
    await tester.tap(find.byType(EditableText));
    await tester.pump();
    await typeText(tester, 'ishi@w');
    await tester.tap(find.bySemanticsLabel('Paste'));
    await tester.pump();
    expect(pastes, 1);
    expect(committed, isEmpty);
  });

  testWidgets('a recognised prefix does not lock the field while typing', (
    tester,
  ) async {
    await tester.pumpWidget(field());
    await tester.tap(find.byType(EditableText));
    await tester.pump();
    await tester.enterText(find.byType(EditableText), 'ishi@w');
    await tester.pumpWidget(
      field(value: 'ishi@w', validAddress: const Text('ishi@w')),
    );
    expect(find.byType(EditableText), findsOneWidget);

    await tester.enterText(
      find.byType(EditableText),
      'ishi@walletofsatoshi.com',
    );
    await tester.pumpWidget(
      field(
        value: 'ishi@walletofsatoshi.com',
        validAddress: const Text('ishi@walletofsatoshi.com'),
      ),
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
    await tester.pumpWidget(
      field(value: 'bc1example', validAddress: const Text('bc1example')),
    );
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
      expect(find.bySemanticsLabel('Paste'), findsOneWidget);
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
    var pasted = false;
    var scanned = false;
    await tester.pumpWidget(
      field(
        value: 'bad',
        error: 'Invalid address',
        keyboardType: TextInputType.emailAddress,
        onChanged: (value) => typed = value,
        onPaste: () => pasted = true,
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
    await tester.tap(find.bySemanticsLabel('Paste'));
    await tester.tap(find.bySemanticsLabel('Scan'));
    expect(pasted, isTrue);
    expect(scanned, isTrue);
  });

  testWidgets('valid value shows supplied viewer, clear, paste and scan', (
    tester,
  ) async {
    var cleared = false;
    await tester.pumpWidget(
      field(
        value: 'bc1example',
        validAddress: const Text('Address viewer'),
        onClear: () => cleared = true,
      ),
    );
    expect(find.text('Address viewer'), findsOneWidget);
    expect(find.text('Bitcoin address'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    // Paste and Scan stay under the address line (prototype `#s-manual`).
    expect(find.bySemanticsLabel('Paste'), findsOneWidget);
    expect(find.bySemanticsLabel('Scan'), findsOneWidget);
    await tester.tap(find.byTooltip('Clear'));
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
            pasteLabel: 'Paste',
            scanLabel: 'Scan',
            clearLabel: 'Clear',
            onPaste: () => tapped = true,
            onScan: () => tapped = true,
            onClear: () => tapped = true,
            enabled: false,
          ),
        ),
      );
      expect(tester.getTopLeft(find.byType(TextField)).dy, 1);
      expect(tester.widget<TextField>(find.byType(TextField)).enabled, isFalse);
      await tester.tap(find.bySemanticsLabel('Paste'), warnIfMissed: false);
      expect(tapped, isFalse);
    },
  );

  testWidgets('an invalid address can be cleared with the x', (tester) async {
    var clears = 0;
    await tester.pumpWidget(
      field(error: 'Invalid address', onClear: () => clears++),
    );
    expect(find.bySemanticsLabel('Clear'), findsNothing);
    await tester.enterText(find.byType(EditableText), 'not-an-address');
    await tester.pump();

    final clear = find.bySemanticsLabel('Clear');
    expect(clear, findsOneWidget);
    // A plain icon, not a filled action (prototype `s-manual`).
    expect(
      find.ancestor(of: clear, matching: find.byType(BullFieldAction)),
      findsNothing,
    );
    await tester.tap(clear);
    await tester.pump();
    expect(clears, 1);
    expect(
      tester.widget<EditableText>(find.byType(EditableText)).controller.text,
      isEmpty,
    );
    expect(find.bySemanticsLabel('Clear'), findsNothing);
  });

  testWidgets('a recognised address keeps the x', (tester) async {
    var clears = 0;
    await tester.pumpWidget(
      field(
        value: 'bc1qexample',
        validAddress: const Text('bc1qexample'),
        onClear: () => clears++,
      ),
    );
    await tester.tap(find.bySemanticsLabel('Clear'));
    expect(clears, 1);
  });
}

/// Types [text] into the field one keystroke at a time, as a person would.
Future<void> typeText(WidgetTester tester, String text) async {
  for (var i = 1; i <= text.length; i++) {
    await tester.enterText(find.byType(EditableText), text.substring(0, i));
  }
}
