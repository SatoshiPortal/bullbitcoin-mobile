import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart' show BitcoinUnit;

void main() {
  Widget wrap({required ThemeData theme, required Widget child}) => MaterialApp(
    theme: theme,
    localizationsDelegates: bullUiLocalizationsDelegates,
    supportedLocales: BullUiLocalizations.supportedLocales,
    home: Scaffold(
      body: Align(alignment: Alignment.topCenter, child: child),
    ),
  );

  BullTheme colorsOf(ThemeData theme) {
    final colors = theme.extension<BullTheme>();
    if (colors == null) throw StateError('Missing BullTheme extension');
    return colors;
  }

  for (final (label, theme) in [
    ('dark', AppTheme.themeData(AppThemeType.dark)),
    ('light', AppTheme.themeData(AppThemeType.light)),
  ]) {
    final colors = colorsOf(theme);

    testWidgets('hero digits turn error colour and unit stays muted ($label)', (
      tester,
    ) async {
      final controller = TextEditingController(text: '12500');
      addTearDown(controller.dispose);

      Future<void> pump({
        String? error,
        bool hasError = false,
        bool readOnly = false,
      }) => tester.pumpWidget(
        wrap(
          theme: theme,
          child: BullAmountInput(
            hero: true,
            canonicalUnit: BitcoinUnit.sats,
            amountController: controller,
            error: error,
            hasError: hasError,
            readOnly: readOnly,
          ),
        ),
      );

      await pump();
      final normalField = tester.widget<TextField>(find.byType(TextField));
      expect(normalField.style?.color, colors.text);
      final normalUnit = tester.widget<Text>(find.text('sats'));
      expect(normalUnit.style?.color, colors.textMuted);
      final normalFieldRect = tester.getRect(find.byType(TextField));
      final normalUnitRect = tester.getRect(find.text('sats'));

      await pump(error: 'Exceeds balance');
      final errorField = tester.widget<TextField>(find.byType(TextField));
      expect(errorField.style?.color, colors.error);
      final errorUnit = tester.widget<Text>(find.text('sats'));
      expect(errorUnit.style?.color, colors.textMuted);
      expect(find.text('Exceeds balance'), findsOneWidget);

      await pump(hasError: true);
      final flagField = tester.widget<TextField>(find.byType(TextField));
      expect(flagField.style?.color, colors.error);
      expect(tester.getRect(find.byType(TextField)), normalFieldRect);
      expect(tester.getRect(find.text('sats')), normalUnitRect);

      await pump(error: 'Fixed amount too high', readOnly: true);
      final readOnlyField = tester.widget<TextField>(find.byType(TextField));
      expect(readOnlyField.style?.color, colors.error);
    });

    testWidgets(
      'boxed framed digits turn error colour and unit stays muted ($label)',
      (tester) async {
        final controller = TextEditingController(text: '50000');
        addTearDown(controller.dispose);

        Future<void> pump({String? error}) => tester.pumpWidget(
          wrap(
            theme: theme,
            child: BullAmountInput(
              framed: true,
              canonicalUnit: BitcoinUnit.sats,
              amountController: controller,
              error: error,
            ),
          ),
        );

        await pump();
        final normalField = tester.widget<TextField>(find.byType(TextField));
        expect(normalField.style?.color, colors.text);
        final normalUnit = tester.widget<Text>(find.text('SATS'));
        expect(normalUnit.style?.color, colors.textMuted);
        final normalDigitsRect = tester.getRect(find.byType(EditableText));
        final normalUnitRect = tester.getRect(find.text('SATS'));

        await pump(error: 'Below minimum');
        final errorField = tester.widget<TextField>(find.byType(TextField));
        expect(errorField.style?.color, colors.error);
        final errorUnit = tester.widget<Text>(find.text('SATS'));
        expect(errorUnit.style?.color, colors.textMuted);
        expect(find.text('Below minimum'), findsOneWidget);
        expect(tester.getRect(find.byType(EditableText)), normalDigitsRect);
        expect(tester.getRect(find.text('SATS')), normalUnitRect);
      },
    );
  }

  testWidgets('empty placeholder keeps muted hint style even in error', (
    tester,
  ) async {
    final theme = AppTheme.themeData(AppThemeType.dark);
    final colors = colorsOf(theme);
    final controller = TextEditingController();
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      wrap(
        theme: theme,
        child: BullAmountInput(
          hero: true,
          canonicalUnit: BitcoinUnit.sats,
          amountController: controller,
          error: 'Amount required',
        ),
      ),
    );

    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.style?.color, colors.error);
    expect(field.decoration?.hintStyle?.color, colors.textMuted);
  });

  testWidgets('missing-price error turns fiat digits red', (tester) async {
    final theme = AppTheme.themeData(AppThemeType.dark);
    final colors = colorsOf(theme);
    final controller = TextEditingController(text: '100');
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      wrap(
        theme: theme,
        child: BullAmountInput(
          hero: true,
          canonicalUnit: BitcoinUnit.sats,
          amountController: controller,
          initialCurrencyCode: 'CAD',
          currencies: const [BullAmountCurrency(code: 'CAD', decimals: 2)],
        ),
      ),
    );

    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.style?.color, colors.error);
  });

  for (final (label, theme) in [
    ('dark', AppTheme.themeData(AppThemeType.dark)),
    ('light', AppTheme.themeData(AppThemeType.light)),
  ]) {
    final colors = colorsOf(theme);

    testWidgets(
      'unit-suffixed BullInputText turns digits red and keeps unit muted ($label)',
      (tester) async {
        await tester.pumpWidget(
          wrap(
            theme: theme,
            child: BullInputText(
              value: '1.5',
              label: 'Fee rate',
              onlyNumbers: true,
              suffixText: 'sat/vB',
              error: 'Minimum is 2 sat/vB',
              onChanged: (_) {},
            ),
          ),
        );

        final field = tester.widget<TextField>(find.byType(TextField));
        expect(field.style?.color, colors.error);
        final unit = tester.widget<Text>(find.text('SAT/VB'));
        expect(unit.style?.color, colors.textMuted);
        expect(find.text('Minimum is 2 sat/vB'), findsOneWidget);
      },
    );

    testWidgets(
      'plain BullInputText in error keeps normal text colour ($label)',
      (tester) async {
        await tester.pumpWidget(
          wrap(
            theme: theme,
            child: BullInputText(
              value: 'bc1qinvalid',
              label: 'Address',
              error: 'Invalid address',
              onChanged: (_) {},
            ),
          ),
        );

        final field = tester.widget<TextField>(find.byType(TextField));
        expect(field.style?.color, colors.onSurface);
        expect(field.style?.color, isNot(colors.error));
      },
    );
  }

  testWidgets('unit-suffixed BullTextFormField turns digits red in error', (
    tester,
  ) async {
    final theme = AppTheme.themeData(AppThemeType.dark);
    final colors = colorsOf(theme);
    await tester.pumpWidget(
      wrap(
        theme: theme,
        child: const BullTextFormField(
          initialValue: '500',
          labelText: 'Custom fee',
          suffixText: 'sats',
          errorText: 'Too low',
        ),
      ),
    );

    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.style?.color, colors.error);
    final unit = tester.widget<Text>(find.text('SATS'));
    expect(unit.style?.color, colors.textMuted);
  });

  testWidgets('plain BullTextFormField in error keeps normal text colour', (
    tester,
  ) async {
    final theme = AppTheme.themeData(AppThemeType.dark);
    final colors = colorsOf(theme);
    await tester.pumpWidget(
      wrap(
        theme: theme,
        child: const BullTextFormField(
          initialValue: 'my-wallet',
          labelText: 'Label',
          errorText: 'Already used',
        ),
      ),
    );

    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.style?.color, isNot(colors.error));
  });

  testWidgets(
    'unit-suffixed BullTextFormField turns digits red on validator failure and resets when valid',
    (tester) async {
      final theme = AppTheme.themeData(AppThemeType.dark);
      final colors = colorsOf(theme);
      final formKey = GlobalKey<FormState>();
      final controller = TextEditingController(text: '1');
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        wrap(
          theme: theme,
          child: Form(
            key: formKey,
            child: BullTextFormField(
              controller: controller,
              labelText: 'Fee rate',
              suffixText: 'sat/vB',
              validator: (v) => (int.tryParse(v ?? '') ?? 0) < 2
                  ? 'Minimum is 2 sat/vB'
                  : null,
            ),
          ),
        ),
      );

      expect(formKey.currentState?.validate(), isFalse);
      await tester.pump();
      await tester.pump();
      var field = tester.widget<TextField>(find.byType(TextField));
      expect(field.style?.color, colors.error);
      final unit = tester.widget<Text>(find.text('SAT/VB'));
      expect(unit.style?.color, colors.textMuted);

      controller.text = '5';
      expect(formKey.currentState?.validate(), isTrue);
      await tester.pump();
      await tester.pump();
      field = tester.widget<TextField>(find.byType(TextField));
      expect(field.style?.color, isNot(colors.error));
    },
  );

  testWidgets(
    'plain BullTextFormField keeps normal text colour on validator failure',
    (tester) async {
      final theme = AppTheme.themeData(AppThemeType.dark);
      final colors = colorsOf(theme);
      final formKey = GlobalKey<FormState>();

      await tester.pumpWidget(
        wrap(
          theme: theme,
          child: Form(
            key: formKey,
            child: BullTextFormField(
              initialValue: 'bad',
              labelText: 'Label',
              validator: (_) => 'Invalid label',
            ),
          ),
        ),
      );

      expect(formKey.currentState?.validate(), isFalse);
      await tester.pump();
      await tester.pump();
      final field = tester.widget<TextField>(find.byType(TextField));
      expect(field.style?.color, isNot(colors.error));
    },
  );
}
