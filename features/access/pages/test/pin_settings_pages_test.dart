import 'dart:math';

import 'package:access_pages/access_pages.dart'
    show AccessLocalizations, PinEntryPage, PinEntryStep, PinSettingsPage;
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  void testWithSemantics(String name, Future<void> Function(WidgetTester) run) {
    testWidgets(name, (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        await run(tester);
      } finally {
        semantics.dispose();
      }
    });
  }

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

  Future<void> checkTapTargets(WidgetTester tester) async {
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
  }

  void checkBack(WidgetTester tester) {
    final back = find.byTooltip('Back');
    expect(back, findsOneWidget);
    expect(
      tester.getSemantics(back),
      isSemantics(tooltip: 'Back', isButton: true, hasTapAction: true),
    );
  }

  void checkHeading(WidgetTester tester, String label) {
    final heading = find.bySemanticsLabel(label);
    expect(heading, findsOneWidget);
    expect(
      tester.getSemantics(heading),
      matchesSemantics(label: label, isHeader: true),
    );
  }

  void checkAction(WidgetTester tester, String label, {required bool enabled}) {
    final button = find.bySemanticsLabel(label);
    expect(button, findsOneWidget);
    expect(
      tester.getSemantics(button),
      isSemantics(
        label: label,
        isButton: true,
        hasEnabledState: true,
        isEnabled: enabled,
        hasTapAction: enabled,
      ),
    );
  }

  testWithSemantics('PIN management names its heading and available actions', (
    tester,
  ) async {
    var changes = 0;
    var removals = 0;
    await tester.pumpWidget(
      app(
        PinSettingsPage(
          isPinSet: true,
          onBack: () {},
          onEdit: () => changes++,
          onRemove: () => removals++,
          onBackUp: () {},
        ),
      ),
    );

    checkHeading(tester, 'PIN');
    checkHeading(tester, 'Manage your security PIN');
    checkBack(tester);
    checkAction(tester, 'Change PIN', enabled: true);
    checkAction(tester, 'Remove Security PIN', enabled: true);
    expect(find.bySemanticsLabel('Start Backup'), findsNothing);
    await checkTapTargets(tester);

    await tester.tap(find.bySemanticsLabel('Change PIN'));
    await tester.tap(find.bySemanticsLabel('Remove Security PIN'));
    expect((changes, removals), (1, 1));
  });

  testWithSemantics(
    'a configured PIN still says Change when removal is unavailable',
    (tester) async {
      await tester.pumpWidget(
        app(
          PinSettingsPage(
            isPinSet: true,
            onBack: () {},
            onEdit: () {},
            onRemove: null,
            onBackUp: () {},
          ),
        ),
      );

      checkAction(tester, 'Change PIN', enabled: true);
      expect(find.bySemanticsLabel('Create PIN'), findsNothing);
      expect(find.bySemanticsLabel('Remove Security PIN'), findsNothing);
    },
  );

  testWithSemantics(
    'PIN management exposes a blocked create and backup action',
    (tester) async {
      var backups = 0;
      await tester.pumpWidget(
        app(
          PinSettingsPage(
            isPinSet: false,
            backupRequired: true,
            onBack: () {},
            onEdit: null,
            onRemove: null,
            onBackUp: () => backups++,
          ),
        ),
      );

      expect(
        find.bySemanticsLabel(
          RegExp(
            r'(^|\n)Please complete a wallet backup before setting a PIN(\n|$)',
          ),
        ),
        findsOneWidget,
      );
      checkAction(tester, 'Create PIN', enabled: false);
      checkAction(tester, 'Start Backup', enabled: true);
      expect(find.bySemanticsLabel('Remove Security PIN'), findsNothing);
      await checkTapTargets(tester);
      await tester.tap(find.bySemanticsLabel('Start Backup'));
      expect(backups, 1);
    },
  );

  for (final step in PinEntryStep.values) {
    testWithSemantics(
      '${step.name} names controls without exposing the entry',
      (tester) async {
        final choosing = step == PinEntryStep.choose;
        final submit = choosing ? 'Continue' : 'Confirm';
        // A generated glyph exercises the reveal path without storing a PIN
        // in the test or including entered data in assertion diagnostics.
        final sample = Random().nextInt(10).toString();
        var backspaces = 0;
        var submissions = 0;

        Widget page({required bool obscure, required bool eligible}) => app(
          PinEntryPage(
            step: step,
            showMismatch: !choosing,
            pinField: Builder(
              builder: (_) => BullPinDots(
                value: sample,
                obscure: obscure,
                showLabel: 'Show PIN',
                hideLabel: 'Hide PIN',
                onToggleObscure: () {},
              ),
            ),
            onBack: () {},
            onDigit: (_) {},
            onBackspace: () => backspaces++,
            onSubmit: eligible ? () => submissions++ : null,
          ),
        );

        await tester.pumpWidget(page(obscure: true, eligible: false));
        final fieldText = find.descendant(
          of: find.byType(BullPinDots),
          matching: find.byType(Text),
        );
        expect(fieldText.evaluate().isEmpty, isTrue);
        checkHeading(tester, 'Create PIN');
        if (choosing) {
          expect(
            find.text(
              'Your PIN protects access to your wallet and settings. Keep it memorable.',
            ),
            findsOneWidget,
          );
        } else {
          checkHeading(tester, 'Confirm new pin');
        }
        checkBack(tester);
        checkAction(tester, submit, enabled: false);
        checkAction(tester, 'Show PIN', enabled: true);
        checkAction(tester, 'Delete', enabled: true);
        final scramble = find.bySemanticsLabel(
          'Scramble the digits on every tap',
        );
        expect(scramble, findsOneWidget);
        expect(
          tester.getSemantics(scramble),
          isSemantics(hasToggledState: true, isToggled: false),
        );
        await tester.tap(scramble);
        await tester.pump();
        expect(
          tester.getSemantics(scramble),
          isSemantics(hasToggledState: true, isToggled: true),
        );
        await checkTapTargets(tester);
        await tester.tap(find.bySemanticsLabel('Delete'));
        expect(backspaces, 1);

        await tester.pumpWidget(page(obscure: false, eligible: true));
        expect(fieldText.evaluate().isNotEmpty, isTrue);
        checkAction(tester, 'Hide PIN', enabled: true);
        checkAction(tester, submit, enabled: true);
        // Only the keys are announced, even while the field shows a digit.
        expect(
          find.bySemanticsLabel(RegExp(r'^\d$')).evaluate().length == 10,
          isTrue,
          reason: 'Only keypad keys expose digit labels.',
        );
        if (!choosing) {
          expect(find.bySemanticsLabel('PINs do not match'), findsOneWidget);
        }
        await tester.tap(find.bySemanticsLabel(submit));
        expect(submissions, 1);
      },
    );
  }
}
