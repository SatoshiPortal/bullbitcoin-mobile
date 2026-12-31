import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart';

void _tap() {}
void _change(String _) {}

Widget _host(Widget field) => wrapWithTheme(
  Scaffold(
    body: Center(child: SizedBox(width: 350, child: field)),
  ),
);

void _placeholder(TextStyle? style, {FontStyle fontStyle = FontStyle.italic}) {
  expect(style?.fontStyle, fontStyle);
  expect(style?.color, testBullTheme.textMuted);
}

void main() {
  testWidgets('text and protected fields inherit the muted italic hint', (
    tester,
  ) async {
    for (final (field, fontStyle) in <(Widget, FontStyle)>[
      (
        const BullInputText(value: '', hint: 'Example', onChanged: _change),
        FontStyle.italic,
      ),
      (
        const BullInputText(
          value: '',
          hint: 'Example',
          onChanged: _change,
          hintStyle: TextStyle(fontWeight: FontWeight.w600),
        ),
        FontStyle.italic,
      ),
      (
        const BullInputText(
          value: '',
          hint: 'Example',
          onChanged: _change,
          hintStyle: TextStyle(fontStyle: FontStyle.normal),
        ),
        FontStyle.normal,
      ),
      (
        const BullTextFormField(hintText: 'Example', disabled: true),
        FontStyle.italic,
      ),
      (
        const BullTextFormField(hintText: 'Example', protectValue: true),
        FontStyle.italic,
      ),
      (
        const BullSecretTextInput(
          label: 'Password',
          hint: 'Example',
          showLabel: 'Show password',
          hideLabel: 'Hide password',
          onChanged: _change,
        ),
        FontStyle.italic,
      ),
    ]) {
      await tester.pumpWidget(_host(field));
      final native = tester.widget<TextField>(find.byType(TextField));
      _placeholder(native.decoration?.hintStyle, fontStyle: fontStyle);
      expect(native.style?.fontStyle, isNot(FontStyle.italic));
    }
  });

  testWidgets('boxed and hero amounts distinguish placeholders from values', (
    tester,
  ) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    for (final (field, hintStyle) in [
      (
        BullAmountInput.quoted(
          amountController: controller,
          code: 'eur',
          decimals: 2,
        ),
        FontStyle.italic,
      ),
      (
        BullAmountInput(
          amountController: controller,
          canonicalUnit: BitcoinUnit.sats,
          framed: true,
        ),
        FontStyle.italic,
      ),
      (
        BullAmountInput(
          amountController: controller,
          canonicalUnit: BitcoinUnit.sats,
          compact: true,
        ),
        FontStyle.italic,
      ),
      (
        BullAmountInput(
          amountController: controller,
          canonicalUnit: BitcoinUnit.sats,
          hero: true,
        ),
        FontStyle.normal,
      ),
      (
        BullHeroAmountField(controller: controller, code: 'CAD', decimals: 2),
        FontStyle.normal,
      ),
    ]) {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(_host(field));
      final native = tester.widget<TextField>(find.byType(TextField));
      _placeholder(native.decoration?.hintStyle, fontStyle: hintStyle);
      expect(native.style?.fontStyle, isNot(FontStyle.italic));
    }
  });

  testWidgets('search, destination and editor boxes style the empty value', (
    tester,
  ) async {
    for (final (field, hint) in <(Widget, String)>[
      (
        const BullSearchBar(
          hint: 'Search logs',
          value: '',
          onChanged: _change,
          onCleared: _tap,
          clearTooltip: 'Clear search',
        ),
        'Search logs',
      ),
      (
        const BullPaymentDestinationInput(
          value: '',
          onChanged: _change,
          hint: 'Enter an address',
          scanLabel: 'Scan',
          onScan: _tap,
          enabled: false,
        ),
        'Enter an address',
      ),
      (
        const BullAmountRequestField(
          sats: null,
          addLabel: 'Amount',
          optionalLabel: 'Optional',
          editLabel: 'Edit amount',
          onTap: _tap,
        ),
        'Optional',
      ),
      (
        const BullLabelsField(
          title: 'Private labels',
          actionLabel: 'Add a label',
          labels: [],
          onTap: _tap,
        ),
        'Add a label',
      ),
      (
        const BullTransferPairCard(
          from: BullTransferParty(
            directionLabel: 'From',
            placeholder: 'Choose a wallet',
          ),
        ),
        'Choose a wallet',
      ),
    ]) {
      await tester.pumpWidget(_host(field));
      _placeholder(tester.widget<Text>(find.text(hint)).style);
    }
  });

  testWidgets('choice boxes keep the down arrow in all states', (tester) async {
    for (final (enabled, selected) in [
      (true, false),
      (true, true),
      (false, false),
      (false, true),
    ]) {
      for (final field in <Widget>[
        BullSelectorField(
          label: 'Choice',
          hint: 'Choose a method',
          value: selected ? 'SEPA' : null,
          enabled: enabled,
          onTap: _tap,
          clearTooltip: 'Clear choice',
          onClear: _tap,
        ),
        BullDropdown<String>(
          label: 'Choice',
          hint: 'Choose a method',
          items: const [BullPickerItem(value: 'sepa', label: 'SEPA')],
          value: selected ? 'sepa' : null,
          onChanged: enabled ? _change : null,
        ),
        BullTransferPairCard(
          from: BullTransferParty(
            directionLabel: 'From',
            name: selected ? 'SEPA' : null,
            placeholder: 'Choose a method',
            onTap: enabled ? _tap : null,
          ),
        ),
      ]) {
        await tester.pumpWidget(_host(field));
        final value = tester.widget<Text>(
          find.text(selected ? 'SEPA' : 'Choose a method'),
        );
        if (selected) {
          expect(value.style?.fontStyle, isNot(FontStyle.italic));
          expect(value.style?.color, testBullTheme.text);
        } else {
          _placeholder(value.style);
        }
        final arrow = tester.widget<Icon>(find.byIcon(BullIcons.expandMore));
        expect(
          arrow.color,
          enabled ? testBullTheme.text : testBullTheme.textMuted,
        );
        expect(find.byIcon(BullIcons.chevronRight), findsNothing);
      }
    }
  });

  testWidgets(
    'boxed units use readable display capitals near the number size',
    (tester) async {
      for (final size in [16.0, 24.0]) {
        for (final field in <Widget>[
          BullInputText(
            value: '5',
            suffixText: 'sat/vB',
            onlyNumbers: true,
            style: TextStyle(fontSize: size),
            onChanged: _change,
          ),
          BullTextFormField(
            initialValue: '5',
            suffixText: 'sat/vB',
            style: TextStyle(fontSize: size),
          ),
        ]) {
          await tester.pumpWidget(_host(field));
          final unit = tester.widget<Text>(find.text('SAT/VB'));
          expect(
            unit.style?.fontFamily,
            testBullTypography.heroAmount.fontFamily,
          );
          expect(
            unit.style?.fontSize,
            inInclusiveRange(size * .80, size * .85),
          );
          expect(unit.style?.color, testBullTheme.textMuted);
          expect(unit.semanticsLabel, 'sat/vB');
        }
      }
      final amount = TextEditingController(text: '25000');
      addTearDown(amount.dispose);
      for (final field in [
        BullAmountInput.quoted(
          amountController: amount,
          code: 'sats',
          decimals: 0,
        ),
        BullAmountInput(
          amountController: amount,
          canonicalUnit: BitcoinUnit.sats,
          bitcoinDisplayUnit: BitcoinUnit.sats,
          framed: true,
        ),
        BullAmountInput(
          amountController: amount,
          canonicalUnit: BitcoinUnit.sats,
          bitcoinDisplayUnit: BitcoinUnit.sats,
          compact: true,
        ),
      ]) {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpWidget(_host(field));
        final unit = tester.widget<Text>(find.text('SATS'));
        final number = tester.widget<EditableText>(find.byType(EditableText));
        expect(
          unit.style?.fontFamily,
          testBullTypography.heroAmount.fontFamily,
        );
        expect(
          unit.style?.fontSize,
          inInclusiveRange(
            (number.style.fontSize ?? 0) * .80,
            (number.style.fontSize ?? 0) * .85,
          ),
        );
        expect(unit.style?.color, testBullTheme.textMuted);
      }
    },
  );

  testWidgets('unit captions retain a legible floor and honor text scaling', (
    tester,
  ) async {
    const field = BullInputText(
      value: '1.5',
      suffixText: 'sats',
      style: TextStyle(fontSize: 10),
      onChanged: _change,
    );
    final heights = <double>[];
    for (final scale in [1.0, 2.0]) {
      await tester.pumpWidget(
        _host(
          Builder(
            builder: (context) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(scale)),
              child: field,
            ),
          ),
        ),
      );
      final unit = find.text('SATS');
      expect(
        tester.widget<Text>(unit).style?.fontSize,
        testBullTypography.caption.fontSize,
      );
      heights.add(tester.getSize(unit).height);
    }
    expect(heights.last / heights.first, closeTo(2, .1));
    await tester.pumpWidget(
      _host(
        const BullInputText(value: '1.5', suffixText: '%', onChanged: _change),
      ),
    );
    final number = tester.widget<EditableText>(find.byType(EditableText));
    final percent = tester.widget<Text>(find.text('%'));
    expect(percent.style?.fontFamily, number.style.fontFamily);
    expect(percent.style?.fontSize, number.style.fontSize);
  });

  testWidgets('the boxed compact currency picker keeps its disabled arrow', (
    tester,
  ) async {
    final amount = TextEditingController();
    addTearDown(amount.dispose);
    for (final disabled in [false, true]) {
      await tester.pumpWidget(
        _host(
          BullAmountInput(
            amountController: amount,
            canonicalUnit: BitcoinUnit.sats,
            compact: true,
            readOnly: disabled,
            currencies: const [BullAmountCurrency(code: 'CAD', decimals: 2)],
          ),
        ),
      );
      final arrow = tester.widget<Icon>(find.byIcon(BullIcons.expandMore));
      expect(
        arrow.color,
        disabled ? testBullTheme.textMuted : testBullTheme.text,
      );
      if (!disabled) {
        await tester.tap(find.byTooltip('Currency: Bitcoin'));
        await tester.pumpAndSettle();
        expect(find.text('Enter amount in'), findsOneWidget);
        Navigator.of(tester.element(find.text('Enter amount in'))).pop();
        await tester.pumpAndSettle();
      }
    }
  });
}
