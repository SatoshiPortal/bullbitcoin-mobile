import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Widget _host(Widget child, {AppThemeType theme = AppThemeType.dark}) =>
    MaterialApp(
      theme: AppTheme.themeData(theme),
      localizationsDelegates: bullUiLocalizationsDelegates,
      supportedLocales: BullUiLocalizations.supportedLocales,
      home: Scaffold(body: child),
    );

void main() {
  for (final theme in [AppThemeType.light, AppThemeType.dark]) {
    testWidgets(
      'disabled destination and amount hints have 4.5:1 contrast in $theme',
      (tester) async {
        await tester.pumpWidget(
          _host(
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                BullPaymentDestinationInput(
                  value: '',
                  enabled: false,
                  label: 'Destination',
                  hint: 'Address',
                  scanLabel: 'Scan',
                  onScan: () {},
                  onChanged: (_) {},
                ),
                const BullAmountRequestField(
                  sats: null,
                  addLabel: 'Amount',
                  optionalLabel: 'Optional',
                  editLabel: 'Edit amount',
                  onTap: null,
                ),
              ],
            ),
            theme: theme,
          ),
        );
        final rect = tester.getRect(find.byType(BullAmountRequestField));
        final amountSurface = tester
            .widgetList<DecoratedBox>(
              find.descendant(
                of: find.byType(BullAmountRequestField),
                matching: find.byType(DecoratedBox),
              ),
            )
            .map((box) => box.decoration)
            .whereType<BoxDecoration>()
            .single;
        expect(rect.height, greaterThanOrEqualTo(64));
        final destinationSurface = tester
            .widget<TextField>(find.byType(TextField))
            .decoration
            ?.fillColor;
        for (final (text, background) in [
          ('Address', destinationSurface),
          ('Optional', amountSurface.color),
        ]) {
          final foreground = tester.widget<Text>(find.text(text)).style?.color;
          if (foreground == null || background == null) {
            throw StateError('Missing hint colors for $text');
          }
          final a = foreground.computeLuminance() + 0.05;
          final b = background.computeLuminance() + 0.05;
          expect(
            a > b ? a / b : b / a,
            greaterThanOrEqualTo(4.5),
            reason: text,
          );
        }
      },
    );

    testWidgets(
      'disabled and read-only captions have 4.5:1 contrast in $theme',
      (tester) async {
        for (final disabled in [true, false]) {
          await tester.pumpWidget(
            _host(
              BullTextFormField(
                labelText: 'Account',
                disabled: disabled,
                readOnly: !disabled,
              ),
              theme: theme,
            ),
          );
          final foreground = tester
              .widget<Text>(find.text('ACCOUNT'))
              .style
              ?.color;
          final background = tester
              .widget<TextField>(find.byType(TextField))
              .decoration
              ?.fillColor;
          if (foreground == null || background == null) {
            throw StateError('Missing caption colors');
          }
          final a = foreground.computeLuminance() + 0.05;
          final b = background.computeLuminance() + 0.05;
          expect(a > b ? a / b : b / a, greaterThanOrEqualTo(4.5));
        }
      },
    );
  }

  testWidgets('explicit named action shows and hides a password', (
    tester,
  ) async {
    var obscured = true;
    final semantics = tester.ensureSemantics();
    try {
      await tester.pumpWidget(
        _host(
          StatefulBuilder(
            builder: (context, setState) => BullTextFormField(
              labelText: 'Password',
              initialValue: 'synthetic',
              obscureText: obscured,
              protectValue: true,
              action: BullInputAction(
                icon: obscured ? BullIcons.visibility : BullIcons.visibilityOff,
                tooltip: obscured ? 'Show passphrase' : 'Hide passphrase',
                onPressed: () => setState(() => obscured = !obscured),
              ),
            ),
          ),
        ),
      );
      final editor = find.byType(EditableText);
      expect(tester.widget<EditableText>(editor).obscureText, isTrue);
      expect(tester.getSemantics(editor).getSemanticsData().value, isEmpty);
      expect(find.bySemanticsLabel('Show passphrase'), findsOneWidget);
      await tester.tap(find.byTooltip('Show passphrase'));
      await tester.pump();
      expect(tester.widget<EditableText>(editor).obscureText, isFalse);
      expect(tester.getSemantics(editor).getSemanticsData().value, isEmpty);
      expect(find.bySemanticsLabel('Hide passphrase'), findsOneWidget);
      await tester.tap(find.byTooltip('Hide passphrase'));
      await tester.pump();
      expect(tester.widget<EditableText>(editor).obscureText, isTrue);
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('the outlined surface grows for a long label at text scale 1.3', (
    tester,
  ) async {
    Future<Rect> pump(String label, {String? error}) async {
      await tester.pumpWidget(
        _host(
          MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(1.3)),
            child: Center(
              child: SizedBox(
                width: 210,
                child: BullTextFormField(labelText: label, errorText: error),
              ),
            ),
          ),
        ),
      );
      final container = InputDecorator.containerOf(
        tester.element(find.byType(EditableText)),
      );
      if (container == null) throw StateError('Input surface was not rendered');
      return container.localToGlobal(Offset.zero) & container.size;
    }

    final short = await pump('Account');
    expect(short.height, greaterThanOrEqualTo(64));
    final long = await pump(
      'An account label long enough to wrap at least twice',
      error: 'Required',
    );
    expect(long.height, greaterThan(short.height));
    expect(
      tester.getCenter(find.text('Required')).dy,
      greaterThanOrEqualTo(long.bottom),
    );
    final decoration = tester
        .widget<TextField>(find.byType(TextField))
        .decoration;
    expect(
      decoration?.focusedBorder?.borderSide,
      BorderSide(color: AppColors.dark.text, width: 2),
    );
    expect(
      decoration?.errorBorder?.borderSide,
      BorderSide(color: AppColors.dark.error, width: 2),
    );
    expect(
      decoration?.focusedErrorBorder?.borderSide,
      decoration?.errorBorder?.borderSide,
    );
  });

  testWidgets('uses theme colors and validates input', (tester) async {
    final formKey = GlobalKey<FormState>();
    await tester.pumpWidget(
      _host(
        Form(
          key: formKey,
          child: BullTextFormField(
            labelText: 'Account',
            hintText: 'Enter value',
            validator: (value) =>
                (value == null || value.isEmpty) ? 'Required' : null,
          ),
        ),
      ),
    );

    expect(find.text('ACCOUNT'), findsOneWidget);
    expect(formKey.currentState?.validate(), isFalse);
    await tester.pump();
    expect(find.text('Required'), findsOneWidget);

    await tester.enterText(find.byType(TextFormField), '12345');
    expect(formKey.currentState?.validate(), isTrue);
    await tester.pump();
    expect(find.text('Required'), findsNothing);

    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.decoration?.fillColor, AppColors.dark.cardBackground);
  });

  testWidgets('validator message wins over errorText; errorText clears', (
    tester,
  ) async {
    final formKey = GlobalKey<FormState>();
    Widget field({String? serverError}) => _host(
      Form(
        key: formKey,
        child: BullTextFormField(
          labelText: 'Account',
          errorText: serverError,
          validator: (value) =>
              (value == null || value.isEmpty) ? 'Required' : null,
        ),
      ),
    );

    await tester.pumpWidget(field(serverError: 'Refused by the exchange'));
    // Not validated yet: the explicit error shows.
    expect(find.text('Refused by the exchange'), findsOneWidget);

    // The validator has a message for the empty value: it takes precedence.
    expect(formKey.currentState?.validate(), isFalse);
    await tester.pump();
    expect(find.text('Required'), findsOneWidget);
    expect(find.text('Refused by the exchange'), findsNothing);

    // A valid value leaves only the explicit error.
    await tester.enterText(find.byType(TextFormField), '12345');
    expect(formKey.currentState?.validate(), isTrue);
    await tester.pump();
    expect(find.text('Required'), findsNothing);
    expect(find.text('Refused by the exchange'), findsOneWidget);

    // Clearing the explicit error removes it from the rendered field.
    await tester.pumpWidget(field());
    await tester.pump();
    expect(find.text('Refused by the exchange'), findsNothing);
    expect(find.text('Required'), findsNothing);
  });

  testWidgets('the caption names the editable semantics node', (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      _host(const BullTextFormField(labelText: 'Account')),
    );

    final named = find.bySemanticsLabel('Account');
    expect(named, findsOneWidget);
    final data = tester.getSemantics(named).getSemanticsData();
    expect(data.flagsCollection.isTextField, isTrue);
    semantics.dispose();
  });

  testWidgets('has a themed disabled border and focused border', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        const BullTextFormField(
          labelText: 'Account',
          initialValue: 'Alice',
          disabled: true,
        ),
      ),
    );
    var field = tester.widget<TextField>(find.byType(TextField));
    expect(field.enabled, isFalse);
    expect(
      (field.decoration?.disabledBorder as OutlineInputBorder?)
          ?.borderSide
          .color,
      AppColors.dark.border,
    );

    await tester.pumpWidget(
      _host(const BullTextFormField(labelText: 'Account')),
    );
    field = tester.widget<TextField>(find.byType(TextField));
    expect(field.enabled, isTrue);
    expect(
      (field.decoration?.focusedBorder as OutlineInputBorder?)
          ?.borderSide
          .color,
      AppColors.dark.text,
    );
  });
}
