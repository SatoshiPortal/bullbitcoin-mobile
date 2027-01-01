import 'package:bull_ui/bull_ui.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/gestures.dart' show kLongPressTimeout;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_app.dart';

void main() {
  testWidgets(
    'moving between owned and external controllers preserves the active editor',
    (tester) async {
      final a = TextEditingController(text: 'a');
      final b = TextEditingController(text: 'b');
      addTearDown(a.dispose);
      addTearDown(b.dispose);
      Future<TextEditingController> pump(
        String value, [
        TextEditingController? owner,
      ]) async {
        await tester.pumpWidget(
          wrapWithTheme(
            BullInputText(value: value, controller: owner, onChanged: (_) {}),
          ),
        );
        return tester
            .widget<EditableText>(find.byType(EditableText))
            .controller;
      }

      final first = await pump('first');
      expect(await pump('a', a), same(a));
      expect(await pump('b', b), same(b));
      a.text = 'still alive';
      final last = await pump('internal');
      expect(last, isNot(same(first)));
      expect(last, isNot(same(b)));
      expect(last.text, 'internal');
      b.text = 'still alive';
      expect(last.text, 'internal');
    },
  );

  testWidgets('boxed inputs honour fill and retain the shared unit style', (
    tester,
  ) async {
    const style = TextStyle(fontSize: 18);
    await tester.pumpWidget(
      wrapWithTheme(
        BullInputText(
          value: '2',
          filled: false,
          suffixText: 'sats',
          suffixStyle: style,
          onChanged: (_) {},
        ),
      ),
    );
    final decoration = tester
        .widget<TextField>(find.byType(TextField))
        .decoration;
    expect(decoration?.filled, isFalse);
    final unit = tester.widget<Text>(find.text('SATS'));
    final captionSize = testBullTypography.caption.fontSize;
    if (captionSize == null) fail('Expected a caption size');
    expect(unit.style?.fontSize, greaterThanOrEqualTo(captionSize));
    expect(unit.style?.fontFamily, testBullTypography.heroAmount.fontFamily);
  });

  Future<TextEditingController> pumpInput(
    WidgetTester tester, {
    bool onlyNumbers = false,
    bool digitsOnly = false,
    bool obscure = false,
    int? maxLines,
  }) async {
    final controller = TextEditingController();
    await tester.pumpWidget(
      wrapWithTheme(
        BullInputText(
          controller: controller,
          value: '',
          onlyNumbers: onlyNumbers,
          digitsOnly: digitsOnly,
          obscure: obscure,
          maxLines: maxLines,
          onChanged: (_) {},
        ),
      ),
    );
    return controller;
  }

  TextField findTextField(WidgetTester tester) =>
      tester.widget<TextField>(find.byType(TextField));

  testWidgets('default entered values use body at 15/21', (tester) async {
    await pumpInput(tester);
    final style = findTextField(tester).style;
    expect(style?.fontSize, 15);
    expect(style?.height, 21 / 15);
    expect(style?.fontWeight, FontWeight.w400);
    expect(style?.color, testBullTheme.onSurface);
  });

  testWidgets('an explicit style is preserved and prefix stays body medium', (
    tester,
  ) async {
    final custom = testBullTypography.title;
    await tester.pumpWidget(
      wrapWithTheme(
        BullInputText(
          value: '123',
          fixedPrefix: 'CAD',
          style: custom,
          onChanged: (_) {},
        ),
      ),
    );
    expect(findTextField(tester).style, custom);
    expect(
      tester.widget<Text>(find.text('CAD')).style,
      testBullTypography.body.copyWith(
        color: testBullTheme.onSurface,
        fontWeight: FontWeight.w500,
      ),
    );
  });

  group('BullInputText line behaviour', () {
    testWidgets('numeric fields are single-line', (tester) async {
      await pumpInput(tester, onlyNumbers: true);

      expect(findTextField(tester).maxLines, 1);
    });

    testWidgets('numeric fields submit instead of inserting a newline', (
      tester,
    ) async {
      await pumpInput(tester, onlyNumbers: true);

      expect(findTextField(tester).textInputAction, TextInputAction.done);
    });

    testWidgets('numeric fields reject newline characters', (tester) async {
      await pumpInput(tester, onlyNumbers: true);

      await tester.enterText(find.byType(TextField), '10\n\n20');
      await tester.pump();

      expect(find.text('1020'), findsOneWidget);
    });

    testWidgets('obscured fields stay single-line', (tester) async {
      await pumpInput(tester, obscure: true);

      expect(findTextField(tester).maxLines, 1);
    });

    testWidgets('free-text fields remain multiline', (tester) async {
      await pumpInput(tester);

      final textField = findTextField(tester);
      expect(textField.maxLines, isNull);
      expect(textField.textInputAction, TextInputAction.newline);
    });

    testWidgets('an explicit maxLines wins over the numeric default', (
      tester,
    ) async {
      await pumpInput(tester, onlyNumbers: true, maxLines: 3);

      expect(findTextField(tester).maxLines, 3);
    });
  });

  group('BullInputText numeric input', () {
    testWidgets('digitsOnly rejects a decimal point and letters', (
      tester,
    ) async {
      final controller = await pumpInput(tester, digitsOnly: true);

      await tester.enterText(find.byType(TextField), '1.5a2');

      expect(controller.text, '152');
    });

    testWidgets('digitsOnly uses an integer keyboard', (tester) async {
      await pumpInput(tester, digitsOnly: true);

      expect(findTextField(tester).keyboardType, TextInputType.number);
    });

    testWidgets('onlyNumbers still accepts a decimal point', (tester) async {
      final controller = await pumpInput(tester, onlyNumbers: true);

      await tester.enterText(find.byType(TextField), '1.5');

      expect(controller.text, '1.5');
      expect(
        findTextField(tester).keyboardType,
        const TextInputType.numberWithOptions(decimal: true),
      );
    });
  });

  group('BullInputText trailing icon', () {
    const iconKey = Key('trailing-icon');

    Future<void> pumpWithIcon(
      WidgetTester tester, {
      VoidCallback? onRightTap,
      String value = '500000',
    }) async {
      await tester.pumpWidget(
        wrapWithTheme(
          BullInputText(
            value: value,
            onlyNumbers: true,
            rightDecoration: onRightTap == null
                ? const Text('sats', key: iconKey)
                : null,
            suffixText: onRightTap == null ? null : 'sats',
            unitAction: onRightTap == null
                ? null
                : (label: 'Change unit', onPressed: onRightTap),
            onChanged: (_) {},
          ),
        ),
      );
    }

    testWidgets('a long press on the icon does not open the magnifier', (
      tester,
    ) async {
      await pumpWithIcon(tester);

      final gesture = await tester.startGesture(
        tester.getCenter(find.byKey(iconKey)),
      );
      await tester.pump(kLongPressTimeout * 2);
      await tester.pumpAndSettle();

      expect(find.byType(CupertinoTextMagnifier), findsNothing);

      await gesture.up();
      await tester.pumpAndSettle();
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

    testWidgets('a long press on the text still opens the magnifier', (
      tester,
    ) async {
      await pumpWithIcon(tester);

      final gesture = await tester.startGesture(
        tester.getTopLeft(find.byType(EditableText)) + const Offset(10, 10),
      );
      await tester.pump(kLongPressTimeout * 2);
      await tester.pumpAndSettle();

      expect(find.byType(CupertinoTextMagnifier), findsOneWidget);

      await gesture.up();
      await tester.pumpAndSettle();
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

    testWidgets('the unit toggle sits beside the number inside the field', (
      tester,
    ) async {
      var taps = 0;
      await pumpWithIcon(tester, onRightTap: () => taps++);

      final toggle = find.byTooltip('Change unit');
      final unit = find.text('SATS');
      final input = find.byType(EditableText);
      final surface = InputDecorator.containerOf(tester.element(input));
      if (surface == null) throw StateError('Expected the input surface');
      final frame = surface.localToGlobal(Offset.zero) & surface.size;
      expect(tester.getSize(toggle).shortestSide, greaterThanOrEqualTo(48));
      expect(frame.contains(tester.getCenter(toggle)), isTrue);
      final render = tester.state<EditableTextState>(input).renderEditable;
      final digits = render
          .getBoxesForSelection(
            const TextSelection(baseOffset: 0, extentOffset: 6),
          )
          .single;
      final numberEnd = render.localToGlobal(Offset(digits.right, 0)).dx;
      final numberStyle = tester.widget<EditableText>(input).style;
      final space = TextPainter(
        text: TextSpan(text: ' ', style: numberStyle),
        textDirection: TextDirection.ltr,
      )..layout();
      expect(tester.getTopLeft(unit).dx - numberEnd, closeTo(space.width, 1));
      space.dispose();
      expect(
        tester.widget<Text>(unit).style?.fontSize,
        inInclusiveRange(
          (numberStyle.fontSize ?? 0) * 0.80,
          (numberStyle.fontSize ?? 0) * 0.85,
        ),
      );
      await tester.tap(toggle);
      await tester.pump();

      expect(taps, 1);
      await pumpWithIcon(tester, value: '', onRightTap: () => taps++);
      await tester.pumpAndSettle();
      await tester.tap(toggle);
      expect(taps, 2);
    });
  });
}
