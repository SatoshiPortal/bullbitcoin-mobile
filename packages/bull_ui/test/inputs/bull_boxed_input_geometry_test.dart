import 'dart:io';

import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart';

const _value =
    'bc1q-abcdefghijklmnopqrstuvwxyz-0123456789-abcdefghijklmnopqrstuvwxyz';
const _number = '1234567890123456789012345678901234567890';
void _ignore() {}
void _ignoreText(String _) {}

Widget _preview(Widget field) => MaterialApp(
  theme: AppTheme.themeData(AppThemeType.light),
  localizationsDelegates: bullUiLocalizationsDelegates,
  supportedLocales: BullUiLocalizations.supportedLocales,
  home: Scaffold(
    body: Center(child: SizedBox(width: 350, child: field)),
  ),
);

void _expectGeometry(
  WidgetTester tester, {
  required String label,
  required Finder value,
  Finder? action,
}) {
  final caption = tester.getRect(find.text(label.toUpperCase()));
  final body = tester.getRect(value);
  expect(caption.bottom, lessThanOrEqualTo(body.top + 0.1));
  expect(body.left, closeTo(caption.left, 0.1));
  if (action != null) {
    expect(
      tester.getTopLeft(action).dx - body.right,
      greaterThanOrEqualTo(BullSpacing.md - 0.1),
    );
  }
}

void _expectIndicatorInset(WidgetTester tester, Finder field, Finder value) {
  final compartmentStart = tester.getTopRight(field).dx - BullSizes.touchTarget;
  expect(
    compartmentStart - tester.getTopRight(value).dx,
    greaterThanOrEqualTo(BullSpacing.md - 0.1),
  );
}

Finder get _linkText =>
    find.descendant(of: find.byType(BullTextLink), matching: find.byType(Text));

void main() {
  setUpAll(() async {
    for (final path in [
      'assets/fonts/GolosText.ttf',
      '../../assets/fonts/GolosText.ttf',
    ]) {
      final font = File(path);
      if (font.existsSync()) {
        final bytes = await font.readAsBytes();
        await (FontLoader(
          BullTypography.fontFamily,
        )..addFont(Future.value(ByteData.sublistView(bytes)))).load();
        return;
      }
    }
    throw StateError('Expected the app’s Golos Text font');
  });

  testWidgets('Auto Swap fee and balances share a 64 dp left-aligned frame', (
    tester,
  ) async {
    for (final (label, number, unit, interactive) in [
      ('Max swap fee', '1.5', '%', false),
      ('Target Instant Wallet Balance', '50000', 'sats', true),
      ('Maximum Instant Wallet Balance', '150000', 'sats', true),
    ]) {
      for (final value in [number, _number]) {
        await tester.pumpWidget(
          _preview(
            BullInputText(
              key: ValueKey(label),
              label: label,
              value: value,
              onlyNumbers: true,
              suffixText: unit,
              unitAction: interactive
                  ? (label: 'Change unit', onPressed: _ignore)
                  : null,
              onChanged: _ignoreText,
            ),
          ),
        );
        final editor = find.byType(EditableText);
        final surface = InputDecorator.containerOf(tester.element(editor));
        if (surface == null) throw StateError('Expected a painted input');
        expect(surface.size.height, closeTo(64, 0.1));
        _expectGeometry(tester, label: label, value: editor);
        final unitFinder = find.text(unit.toUpperCase());
        double baseline(RenderBox box) {
          final metric = box.getDryBaseline(
            BoxConstraints.tight(box.size),
            TextBaseline.alphabetic,
          );
          if (metric == null) throw StateError('Missing alphabetic baseline');
          return box.localToGlobal(Offset(0, metric)).dy;
        }

        final render = tester.state<EditableTextState>(editor).renderEditable;
        expect(
          baseline(tester.renderObject<RenderBox>(unitFinder)),
          closeTo(baseline(render), 1),
        );
        if (value == number) {
          final selected = render
              .getBoxesForSelection(
                TextSelection(baseOffset: 0, extentOffset: value.length),
              )
              .single;
          final space = TextPainter(
            text: TextSpan(
              text: ' ',
              style: tester.widget<EditableText>(editor).style,
            ),
            textDirection: TextDirection.ltr,
          )..layout();
          expect(
            tester.getTopLeft(unitFinder).dx -
                render.localToGlobal(Offset(selected.right, 0)).dx,
            closeTo(space.width, 1),
          );
          space.dispose();
        }
      }
    }
  });

  testWidgets(
    'boxed form and destination editors reserve padding before scan',
    (tester) async {
      for (final field in [
        const BullTextFormField(
          labelText: 'Destination',
          initialValue: _value,
          action: BullInputAction(
            icon: BullIcons.qrCodeScanner,
            tooltip: 'Scan',
            onPressed: _ignore,
          ),
        ),
        const BullPaymentDestinationInput(
          value: _value,
          label: 'Destination',
          hint: 'Address',
          scanLabel: 'Scan',
          onScan: _ignore,
          onChanged: _ignoreText,
        ),
      ]) {
        await tester.pumpWidget(_preview(field));
        _expectGeometry(
          tester,
          label: 'Destination',
          value: find.byType(EditableText),
          action: find.byTooltip('Scan'),
        );
      }
      await tester.pumpWidget(
        _preview(
          const BullTextFormField(
            labelText: 'Fee',
            initialValue: _number,
            suffixText: 'sats',
          ),
        ),
      );
      _expectGeometry(tester, label: 'Fee', value: find.byType(EditableText));
    },
  );

  testWidgets('one-line boxed inputs share label and value offsets', (
    tester,
  ) async {
    const label = 'Destination';
    const value = 'Wallet address';
    final editor = find.byType(EditableText);
    final text = find.text(value);
    final cases = [
      (const BullTextFormField(labelText: label, initialValue: value), editor),
      (
        const BullInputText(label: label, value: value, onChanged: _ignoreText),
        editor,
      ),
      (
        const BullPaymentDestinationInput(
          value: '',
          label: label,
          hint: value,
          scanLabel: 'Scan',
          onScan: _ignore,
          onChanged: _ignoreText,
        ),
        text,
      ),
      (
        const BullPaymentDestinationInput(
          value: value,
          label: label,
          hint: 'Address',
          scanLabel: 'Scan',
          onScan: _ignore,
          onChanged: _ignoreText,
          error: 'Invalid',
        ),
        editor,
      ),
      (
        const BullPaymentDestinationInput(
          value: value,
          label: label,
          hint: 'Address',
          scanLabel: 'Scan',
          onScan: _ignore,
          onChanged: _ignoreText,
          clearLabel: 'Clear',
          recognised: true,
        ),
        _linkText,
      ),
      (
        const BullCopyField(label: label, text: value, copiedMessage: 'Copied'),
        _linkText,
      ),
      (
        const BullSelectorField(
          label: label,
          value: value,
          hint: 'Pick',
          onTap: _ignore,
        ),
        text,
      ),
      (
        const BullDropdown<String>(
          label: label,
          value: value,
          items: [BullPickerItem(value: value, label: value)],
          onChanged: _ignoreText,
        ),
        text,
      ),
    ];
    const box = ValueKey('boxed-input');
    Offset? reference;
    for (final (field, body) in cases) {
      await tester.pumpWidget(_preview(KeyedSubtree(key: box, child: field)));
      final top = tester.getTopLeft(find.byKey(box)).dy;
      final offsets = Offset(
        tester.getTopLeft(find.text(label.toUpperCase())).dy - top,
        tester.getTopLeft(body).dy - top,
      );
      final expected = reference ??= offsets;
      expect(
        offsets.dx,
        closeTo(expected.dx, 0.5),
        reason: '${field.runtimeType} caption',
      );
      expect(
        offsets.dy,
        closeTo(expected.dy, 0.5),
        reason: '${field.runtimeType} value',
      );
    }
  });

  testWidgets('a leading magnifier has its own slot next to label and hint', (
    tester,
  ) async {
    const hint = 'Search and select a biller';
    for (final value in ['', _value]) {
      await tester.pumpWidget(
        _preview(
          BullTextFormField(
            key: ValueKey(value),
            labelText: 'Biller name',
            hintText: hint,
            initialValue: value,
            prefix: const Icon(Icons.search),
          ),
        ),
      );
      final editor = find.byType(EditableText);
      final label = tester.getRect(find.text('BILLER NAME'));
      final body = value.isEmpty ? find.text(hint) : editor;
      _expectGeometry(tester, label: 'Biller name', value: body);
      final icon = find.byIcon(Icons.search);
      final glyph = tester.getRect(icon);
      expect(glyph.overlaps(label), isFalse);
      expect(glyph.overlaps(tester.getRect(body)), isFalse);
      expect(glyph.right, lessThan(label.left));
      expect(glyph.size, const Size.square(20));
      final surface = InputDecorator.containerOf(tester.element(editor));
      if (surface == null) throw StateError('Expected a painted input');
      expect(
        glyph.center.dy,
        closeTo(
          surface.localToGlobal(surface.size.center(Offset.zero)).dy,
          0.1,
        ),
      );
      expect(
        IconTheme.of(tester.element(icon)).color,
        AppColors.light.textMuted,
      );
    }
  });

  testWidgets(
    'recognised and read-only public links start after their label and use the full available line',
    (tester) async {
      await tester.pumpWidget(
        _preview(
          const BullPaymentDestinationInput(
            value: _value,
            recognised: true,
            label: 'Destination',
            hint: 'Address',
            scanLabel: 'Scan',
            clearLabel: 'Clear',
            onScan: _ignore,
            onChanged: _ignoreText,
          ),
        ),
      );
      _expectGeometry(
        tester,
        label: 'Destination',
        value: _linkText,
        action: find.byTooltip('Scan'),
      );

      for (final value in ['bc1q-fixture-address-only', _value]) {
        await tester.pumpWidget(
          _preview(
            BullCopyField(
              label: 'Address to verify:',
              text: value,
              copiedMessage: 'Copied',
            ),
          ),
        );
        _expectGeometry(tester, label: 'Address to verify:', value: _linkText);
        final caption = tester.widget<Text>(find.text('ADDRESS TO VERIFY:'));
        expect(caption.style?.color, isNot(AppColors.light.text));
        if (value == _value) {
          expect(tester.widget<Text>(_linkText).data, contains('…'));
        }
      }
    },
  );

  testWidgets(
    'boxed picker, labels, and amount variations align values with their captions',
    (tester) async {
      await tester.pumpWidget(
        _preview(
          const BullSelectorField(
            label: 'Picker',
            value: _value,
            hint: 'Pick',
            onTap: _ignore,
          ),
        ),
      );
      _expectGeometry(tester, label: 'Picker', value: find.text(_value));
      _expectIndicatorInset(
        tester,
        find.byType(BullSelectorField),
        find.text(_value),
      );

      await tester.pumpWidget(
        _preview(
          const BullDropdown<String>(
            label: 'Picker',
            items: [BullPickerItem(value: 'selected', label: _value)],
            value: 'selected',
            onChanged: _ignoreText,
          ),
        ),
      );
      _expectGeometry(tester, label: 'Picker', value: find.text(_value));
      _expectIndicatorInset(
        tester,
        find.byType(BullDropdown<String>),
        find.text(_value),
      );

      await tester.pumpWidget(
        _preview(
          const BullLabelsField(
            title: 'Labels',
            actionLabel: 'Edit',
            labels: ['Public label'],
            onTap: _ignore,
          ),
        ),
      );
      _expectGeometry(
        tester,
        label: 'Labels',
        value: find.byType(BullLabelChip),
      );
      expect(find.byIcon(BullIcons.chevronRight), findsNothing);
      expect(find.byIcon(BullIcons.expandMore), findsNothing);

      await tester.pumpWidget(
        _preview(
          const BullAmountRequestField(
            sats: 123456789,
            addLabel: 'Amount',
            optionalLabel: 'Optional',
            editLabel: 'Edit amount',
            onTap: _ignore,
          ),
        ),
      );
      _expectGeometry(tester, label: 'Amount', value: find.byType(BullAmount));
      expect(find.byIcon(BullIcons.chevronRight), findsNothing);
      expect(find.byIcon(BullIcons.expandMore), findsNothing);

      final controller = TextEditingController(text: '123456789');
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        _preview(
          BullAmountInput(
            canonicalUnit: BitcoinUnit.sats,
            amountController: controller,
            framed: true,
          ),
        ),
      );
      _expectGeometry(
        tester,
        label: 'Amount',
        value: find.byType(EditableText),
      );
    },
  );

  testWidgets(
    'secret and search controls keep their named actions clear of the editor',
    (tester) async {
      await tester.pumpWidget(
        _preview(
          const BullSecretTextInput(
            label: 'Passphrase',
            showLabel: 'Show passphrase',
            hideLabel: 'Hide passphrase',
            onChanged: _ignoreText,
          ),
        ),
      );
      final editor = find.byType(EditableText);
      await tester.enterText(editor, _value);
      await tester.pump();
      _expectGeometry(
        tester,
        label: 'Passphrase',
        value: editor,
        action: find.byTooltip('Show passphrase'),
      );

      await tester.pumpWidget(
        _preview(
          const BullSearchBar(
            hint: 'Search',
            value: _value,
            onChanged: _ignoreText,
            onCleared: _ignore,
            clearTooltip: 'Clear search',
          ),
        ),
      );
      expect(
        tester.getTopLeft(find.byTooltip('Clear search')).dx -
            tester.getTopRight(editor).dx,
        greaterThanOrEqualTo(BullSpacing.md - 0.1),
      );
    },
  );
}
