import 'package:fees_feature/fee_ui.dart';

import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Widget shell(Widget child, {double scale = 1}) => MaterialApp(
    theme: ThemeData(
      extensions: testBullExtensions,
      textTheme: testBullTypography.toTextTheme(),
    ),
    home: MediaQuery(
      data: MediaQueryData(textScaler: TextScaler.linear(scale)),
      child: Scaffold(body: child),
    ),
  );
  Widget editor({
    ValueChanged<String>? submit,
    FocusNode? focus,
    VoidCallback? back,
  }) => CustomFeeEditor(
    title: 'Custom fee',
    switchLabel: 'Total (sats)',
    value: '',
    unit: 'sat/vB',
    help: 'Enter a fee',
    doneLabel: 'Done',
    useLabel: 'Use this fee',
    onSwitchMode: () {},
    onChanged: (_) {},
    onBack: back ?? () {},
    onSubmit: submit,
    focusNode: focus,
  );

  testWidgets('fee unit uses the same size as its number', (tester) async {
    await tester.pumpWidget(shell(editor()));
    final field = tester.widget<BullInputText>(find.byType(BullInputText));
    expect(field.suffixStyle?.fontSize, field.style?.fontSize);
  });

  testWidgets('invalid keyboard completion retains focus and raw input', (
    tester,
  ) async {
    final focus = FocusNode();
    addTearDown(focus.dispose);
    await tester.pumpWidget(shell(editor(focus: focus)));
    await tester.enterText(find.byType(TextField), '-0.25');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(focus.hasFocus, isTrue);
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      '-0.25',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('valid completion submits actual text once and releases focus', (
    tester,
  ) async {
    final values = <String>[];
    final focus = FocusNode();
    addTearDown(focus.dispose);
    await tester.pumpWidget(shell(editor(focus: focus, submit: values.add)));
    await tester.enterText(find.byType(TextField), '0.333');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(values, ['0.333']);
    expect(focus.hasFocus, isFalse);
  });

  testWidgets('custom fee editor submits a comma decimal as the same rate', (
    tester,
  ) async {
    final values = <String>[];
    await tester.pumpWidget(shell(editor(submit: values.add)));
    await tester.enterText(find.byType(TextField), '2,50');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(values, ['2.50']);
  });

  testWidgets('Done on the iOS keyboard bar applies the value', (tester) async {
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    addTearDown(tester.view.resetViewInsets);
    final values = <String>[];
    final focus = FocusNode();
    addTearDown(focus.dispose);
    await tester.pumpWidget(shell(editor(focus: focus, submit: values.add)));
    await tester.showKeyboard(find.byType(TextField));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(values, ['']);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('Back on iOS cancels a typed fee instead of applying it', (
    tester,
  ) async {
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    addTearDown(tester.view.resetViewInsets);
    final values = <String>[];
    var backs = 0;
    await tester.pumpWidget(
      shell(editor(submit: values.add, back: () => backs++)),
    );
    await tester.showKeyboard(find.byType(TextField));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(backs, 1);
    expect(values, isEmpty);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('translated segments fit at large text scale', (tester) async {
    tester.view.physicalSize = const Size(320, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      shell(
        BullSegmented(
          items: const {'Économique', 'Personnalisés', 'Rapide'},
          initialValue: 'Économique',
          onSelected: (_) {},
          fitLabels: true,
          height: 48,
        ),
        scale: 3,
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final box = tester.getRect(find.byType(BullSegmented));
    for (final label in ['Économique', 'Personnalisés', 'Rapide']) {
      final text = tester.getRect(find.text(label));
      expect(text.top, greaterThanOrEqualTo(box.top));
      expect(text.bottom, lessThanOrEqualTo(box.bottom));
    }
  });

  testWidgets('Use this fee applies the value and is inert without submit', (
    tester,
  ) async {
    final values = <String>[];
    await tester.pumpWidget(shell(editor(submit: values.add)));
    final button = find.bySemanticsLabel('Use this fee');
    expect(button, findsOneWidget);
    await tester.tap(button);
    await tester.pump();
    expect(values, ['']);

    await tester.pumpWidget(shell(editor()));
    await tester.tap(find.bySemanticsLabel('Use this fee'));
    await tester.pump();
    expect(values, ['']);
  });

  testWidgets('outlined segments fit and keep their spoken names', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      shell(
        BullSegmented(
          outlined: true,
          items: const {'Économique', 'Personnalisés', 'Rapide'},
          initialValue: 'Économique',
          onSelected: (_) {},
          fitLabels: true,
          height: 48,
        ),
        scale: 3,
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final box = tester.getRect(find.byType(BullSegmented));
    for (final label in ['ÉCONOMIQUE', 'PERSONNALISÉS', 'RAPIDE']) {
      final text = tester.getRect(find.text(label));
      expect(text.top, greaterThanOrEqualTo(box.top));
      expect(text.bottom, lessThanOrEqualTo(box.bottom));
    }
    expect(find.bySemanticsLabel('Personnalisés'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('the page opens with the fee field focused', (tester) async {
    await tester.pumpWidget(shell(editor()));
    await tester.pump();
    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.focusNode?.hasFocus, isTrue);
    expect(
      tester.widget<BullTopBar>(find.byType(BullTopBar)).title,
      'Custom fee',
    );
  });

  testWidgets('the swap button switches the unit', (tester) async {
    var switches = 0;
    await tester.pumpWidget(
      shell(
        CustomFeeEditor(
          title: 'Custom fee',
          switchLabel: 'Total (sats)',
          value: '',
          unit: 'sat/vB',
          help: '',
          doneLabel: 'Done',
          useLabel: 'Use this fee',
          onSwitchMode: () => switches++,
          onChanged: (_) {},
          onBack: () {},
          onSubmit: null,
        ),
      ),
    );
    await tester.tap(find.bySemanticsLabel('Total (sats)'));
    expect(switches, 1);
  });
}
