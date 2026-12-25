import 'package:access_pages/access_pages.dart'
    show AccessLocalizations, PinUnlockPage;
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Widget app(Widget page) => MaterialApp(
    theme: ThemeData(
      extensions: testBullExtensions,
      textTheme: testBullTypography.toTextTheme(),
    ),
    localizationsDelegates: [
      AccessLocalizations.delegate,
      ...bullUiLocalizationsDelegates,
    ],
    home: page,
  );

  testWidgets('the keypad edits the PIN and the submit reports it', (
    tester,
  ) async {
    final digits = <int>[];
    var backspaces = 0;
    var toggles = 0;
    var submits = 0;
    await tester.pumpWidget(
      app(
        PinUnlockPage(
          pinField: BullPinDots(
            showLabel: 'Show PIN',
            hideLabel: 'Hide PIN',
            value: '12',
            obscure: true,
            semanticLabel: 'Enter your PIN',
            onToggleObscure: () => toggles++,
          ),
          padEnabled: true,
          canSubmit: true,
          onDigit: digits.add,
          onBackspace: () => backspaces++,
          onSubmit: () => submits++,
        ),
      ),
    );

    expect(find.text('AUTHENTICATION'), findsOneWidget);
    expect(find.text('Enter your pin code to unlock'), findsOneWidget);

    await tester.tap(find.text('3'));
    await tester.tap(find.text('4'));
    expect(digits, [3, 4]);

    await tester.tap(
      find.descendant(
        of: find.byType(BullPinPad),
        matching: find.byIcon(Icons.backspace_outlined),
      ),
    );
    expect(backspaces, 1);

    await tester.tap(find.byIcon(Icons.visibility_off_outlined));
    expect(toggles, 1);

    await tester.tap(find.bySemanticsLabel('Unlock'));
    expect(submits, 1);
  });

  testWidgets('a busy unlock greys the keypad and refuses submission', (
    tester,
  ) async {
    var digits = 0;
    var submits = 0;
    await tester.pumpWidget(
      app(
        PinUnlockPage(
          pinField: BullPinDots(
            showLabel: 'Show PIN',
            hideLabel: 'Hide PIN',
            value: '1234',
            obscure: true,
            semanticLabel: 'Enter your PIN',
            onToggleObscure: () {},
          ),
          padEnabled: false,
          canSubmit: false,
          onDigit: (_) => digits++,
          onBackspace: () {},
          onSubmit: () => submits++,
        ),
      ),
    );

    await tester.tap(find.text('5'));
    await tester.tap(find.bySemanticsLabel('Unlock'));
    expect((digits, submits), (0, 0));
  });

  testWidgets('a cooldown shows its localized countdown', (tester) async {
    await tester.pumpWidget(
      app(
        PinUnlockPage(
          pinField: BullPinDots(
            showLabel: 'Show PIN',
            hideLabel: 'Hide PIN',
            value: '1234',
            obscure: true,
            semanticLabel: 'Enter your PIN',
            onToggleObscure: () {},
          ),
          cooldownSeconds: 5,
          onDigit: (_) {},
          onBackspace: () {},
          onSubmit: () {},
        ),
      ),
    );

    expect(
      find.text('Too many failed attempts. Try again in 5 s.'),
      findsOneWidget,
    );
    // No back button unless the caller says the route may pop.
    expect(find.byTooltip('Back'), findsNothing);
  });

  testWidgets('a poppable unlock shows the back button it was given', (
    tester,
  ) async {
    var backs = 0;
    await tester.pumpWidget(
      app(
        PinUnlockPage(
          pinField: BullPinDots(
            showLabel: 'Show PIN',
            hideLabel: 'Hide PIN',
            value: '',
            obscure: true,
            semanticLabel: 'Enter your PIN',
            onToggleObscure: () {},
          ),
          canPop: true,
          onBack: () => backs++,
          onDigit: (_) {},
          onBackspace: () {},
          onSubmit: () {},
        ),
      ),
    );

    await tester.tap(find.byTooltip('Back'));
    expect(backs, 1);
  });

  // AGENTS.md "Accessibility": drivable by name, and the label is said once.
  testWidgets('the unlock button and the keypad are named in the tree', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    var submits = 0;
    await tester.pumpWidget(
      app(
        PinUnlockPage(
          pinField: BullPinDots(
            showLabel: 'Show PIN',
            hideLabel: 'Hide PIN',
            value: '1234',
            obscure: true,
            semanticLabel: 'Enter your pin code to unlock',
            onToggleObscure: () {},
          ),
          canSubmit: true,
          onDigit: (_) {},
          onBackspace: () {},
          onSubmit: () => submits++,
        ),
      ),
    );

    final submit = tester.getSemantics(find.bySemanticsLabel('Unlock'));
    expect(submit.getSemanticsData().label, 'Unlock');
    expect(submit.getSemanticsData().tooltip, isEmpty);
    expect(
      submit,
      isSemantics(label: 'Unlock', isButton: true, hasTapAction: true),
    );

    // The digits typed so far never reach the tree: only the hint names the
    // field, so a reader hears no key material.
    expect(find.bySemanticsLabel(RegExp('1234')), findsNothing);
    expect(find.bySemanticsLabel('Show PIN'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('Unlock'));
    expect(submits, 1);

    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));

    handle.dispose();
  });
}
