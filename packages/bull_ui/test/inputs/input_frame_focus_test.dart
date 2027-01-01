import 'dart:math' as math;

import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart';

void main() {
  for (final theme in [AppThemeType.light, AppThemeType.dark]) {
    for (final kind in [
      'text',
      'form',
      'secret',
      'amount',
      'compact amount',
      'destination',
    ]) {
      testWidgets('$kind matches the focused outline in $theme', (
        tester,
      ) async {
        final amount = TextEditingController(text: '42');
        addTearDown(amount.dispose);
        final child = switch (kind) {
          'text' => BullInputText(
            label: 'Value',
            value: 'abc',
            onChanged: (_) {},
          ),
          'form' => const BullTextFormField(
            labelText: 'Value',
            initialValue: 'abc',
          ),
          'secret' => BullSecretTextInput(
            label: 'Value',
            onChanged: (_) {},
            showLabel: 'Show',
            hideLabel: 'Hide',
          ),
          'amount' || 'compact amount' => BullAmountInput(
            canonicalUnit: BitcoinUnit.sats,
            amountController: amount,
            label: 'Value',
            framed: kind == 'amount',
            compact: kind == 'compact amount',
            showControls: false,
          ),
          _ => BullPaymentDestinationInput(
            value: 'abc',
            label: 'Value',
            hint: 'Address',
            scanLabel: 'Scan',
            onScan: () {},
            onChanged: (_) {},
          ),
        };
        await tester.pumpWidget(_app(theme, child));
        final editor = find.byType(EditableText);
        final label = find.text(kind == 'compact amount' ? 'AMOUNT' : 'VALUE');
        final colors = tester.element(label).bull;
        final before = (tester.getRect(label), tester.getRect(editor));
        expect(_ink(tester, label), colors.textMuted);
        if (theme == AppThemeType.light) {
          _expectContrast(_ink(tester, label), colors.cardBackground);
        }
        await tester.tap(editor);
        await tester.pumpAndSettle();
        expect(_ink(tester, label), _outline(tester, editor, focused: true));
        expect(_ink(tester, label), colors.text);
        expect((tester.getRect(label), tester.getRect(editor)), before);
        if (theme == AppThemeType.light) {
          _expectContrast(_ink(tester, label), colors.cardBackground);
        }
        tester.widget<EditableText>(editor).focusNode.unfocus();
        await tester.pumpAndSettle();
        expect(_ink(tester, label), colors.textMuted);
        expect((tester.getRect(label), tester.getRect(editor)), before);
      });
    }

    testWidgets(
      'a validator error follows the outline only at focus in $theme',
      (tester) async {
        await tester.pumpWidget(
          _app(
            theme,
            BullTextFormField(
              labelText: 'Port number',
              initialValue: '0',
              autovalidateMode: AutovalidateMode.always,
              validator: (_) => 'Enter a positive port.',
            ),
          ),
        );
        final label = find.text('PORT NUMBER');
        final editor = find.byType(EditableText);
        final colors = tester.element(label).bull;
        final before = (tester.getRect(label), tester.getRect(editor));
        expect(_ink(tester, label), colors.textMuted);
        await tester.tap(editor);
        await tester.pumpAndSettle();
        expect(
          _ink(tester, label),
          _outline(tester, editor, focused: true, error: true),
        );
        expect(_ink(tester, label), colors.error);
        expect((tester.getRect(label), tester.getRect(editor)), before);
        if (theme == AppThemeType.light) {
          _expectContrast(_ink(tester, label), colors.cardBackground);
        }
      },
    );

    testWidgets('disabled and read-only labels remain unchanged in $theme', (
      tester,
    ) async {
      await tester.pumpWidget(
        _app(
          theme,
          const Column(
            children: [
              BullTextFormField(
                labelText: 'Disabled',
                disabled: true,
                initialValue: 'abc',
              ),
              BullTextFormField(
                labelText: 'Read only',
                readOnly: true,
                initialValue: 'abc',
              ),
            ],
          ),
        ),
      );
      final disabled = find.text('DISABLED');
      final readOnly = find.text('READ ONLY');
      final disabledInk = _ink(tester, disabled);
      final readOnlyInk = _ink(tester, readOnly);
      final editors = find.byType(EditableText);
      await tester.tapAt(tester.getCenter(editors.first));
      await tester.pumpAndSettle();
      expect(
        tester.widget<EditableText>(editors.first).focusNode.hasFocus,
        isFalse,
      );
      expect(_ink(tester, disabled), disabledInk);
      await tester.tap(editors.last);
      await tester.pumpAndSettle();
      expect(
        tester.widget<EditableText>(editors.last).focusNode.hasFocus,
        isTrue,
      );
      expect(_ink(tester, readOnly), readOnlyInk);
      expect(
        _outline(tester, editors.last, focused: true),
        _outline(tester, editors.last, focused: false),
      );
    });

    testWidgets('keyboard focus keeps a selector label muted in $theme', (
      tester,
    ) async {
      await tester.pumpWidget(
        _app(
          theme,
          BullSelectorField(label: 'Choice', hint: 'Pick one', onTap: () {}),
        ),
      );
      final label = find.text('CHOICE');
      final colors = tester.element(label).bull;
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      final border = tester
          .widgetList<DecoratedBox>(
            find.ancestor(of: label, matching: find.byType(DecoratedBox)),
          )
          .map((box) => box.decoration)
          .whereType<BoxDecoration>()
          .map((decoration) => decoration.border)
          .whereType<Border>()
          .first;
      expect(border.top.color, colors.text);
      expect(_ink(tester, label), colors.textMuted);
    });
  }
}

Widget _app(AppThemeType theme, Widget child) => MaterialApp(
  theme: AppTheme.themeData(theme),
  localizationsDelegates: bullUiLocalizationsDelegates,
  home: Scaffold(body: child),
);

Color? _ink(WidgetTester tester, Finder label) =>
    tester.widget<Text>(label).style?.color;

Color? _outline(
  WidgetTester tester,
  Finder editor, {
  required bool focused,
  bool error = false,
}) {
  final decorator = find.ancestor(
    of: editor,
    matching: find.byType(InputDecorator),
  );
  if (decorator.evaluate().isNotEmpty) {
    final decoration = tester
        .widget<InputDecorator>(decorator.first)
        .decoration;
    final border = error
        ? focused
              ? decoration.focusedErrorBorder
              : decoration.errorBorder
        : focused
        ? decoration.focusedBorder
        : decoration.enabledBorder;
    if (border != null) return border.borderSide.color;
  }
  final boxes = find.ancestor(of: editor, matching: find.byType(DecoratedBox));
  return tester
      .widgetList<DecoratedBox>(boxes)
      .map((box) => box.decoration)
      .whereType<BoxDecoration>()
      .map((decoration) => decoration.border)
      .whereType<Border>()
      .first
      .top
      .color;
}

void _expectContrast(Color? ink, Color background) {
  if (ink == null) fail('Expected a resolved label colour');
  final a = ink.computeLuminance() + 0.05;
  final b = background.computeLuminance() + 0.05;
  expect(math.max(a, b) / math.min(a, b), greaterThanOrEqualTo(4.5));
}
