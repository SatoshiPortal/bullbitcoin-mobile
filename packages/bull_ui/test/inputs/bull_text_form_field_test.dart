import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Widget _host(Widget child, {AppThemeType theme = AppThemeType.dark}) =>
    MaterialApp(
      theme: AppTheme.themeData(theme),
      home: Scaffold(body: child),
    );

void main() {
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

    expect(find.text('Account'), findsOneWidget);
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
