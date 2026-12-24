import 'package:onboarding_pages/onboarding_pages.dart'
    show OnboardingLocalizations, OnboardingPhysicalRecoveryPage;
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('the recovery shell gates its form and hides it during setup', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    var submit = 0;
    var back = 0;
    Future<void> pump({bool busy = false, Widget? scene}) async {
      await tester.pumpWidget(
        wrapWithTheme(
          OnboardingPhysicalRecoveryPage(
            onBack: () => back++,
            busy: busy,
            entryForm: BullButton.primary(
              label: 'Recover',
              onPressed: () => submit++,
            ),
            setupScene: scene,
          ),
          localizationsDelegates: [OnboardingLocalizations.delegate],
        ),
      );
    }

    await pump();
    expect(find.bySemanticsLabel('Recover Wallet'), findsOneWidget);
    final recover = find.bySemanticsLabel('Recover');
    expect(
      tester.getSemantics(recover),
      isSemantics(label: 'Recover', isButton: true, isEnabled: true),
    );
    await tester.tap(recover);
    await tester.tap(find.byTooltip('Back'));
    expect((submit, back), (1, 1));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));

    await pump(busy: true);
    expect(
      tester
          .widget<BullFadingLinearProgress>(
            find.byType(BullFadingLinearProgress),
          )
          .trigger,
      isTrue,
    );
    expect(recover.hitTestable(), findsNothing);

    await pump(scene: const Text('Setting up'));
    final announced = tester.semantics.simulatedAccessibilityTraversal().map(
      (node) => node.getSemanticsData().label,
    );
    expect(announced, contains('Setting up'));
    expect(announced, isNot(contains('Recover')));
    expect(announced, isNot(contains('Recover Wallet')));
    semantics.dispose();
  });
}
