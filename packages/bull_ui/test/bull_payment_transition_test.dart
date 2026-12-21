import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'test_app.dart';

void main() {
  PreferredSizeWidget sceneHeader(BuildContext context, String title) =>
      PreferredSize(
        preferredSize: const Size.fromHeight(kToolbarHeight),
        child: BullTopBar(title: title, onAction: () {}),
      );

  testWidgets('a page header uses the dark scene foreground in a light app', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.themeData(AppThemeType.light),
        home: BullPaymentTransition(
          network: BullPaymentNetwork.bitcoin,
          phase: BullPaymentPhase.sending,
          status: 'Sending',
          headerBuilder: sceneHeader,
          onDone: () {},
        ),
      ),
    );
    final darkText = AppTheme.themeData(AppThemeType.dark)
        .extension<BullTheme>()
        ?.text;
    final bar = find.byType(BullTopBar);
    final title = find.descendant(of: bar, matching: find.text('SEND'));
    final close = find.descendant(of: bar, matching: find.byType(IconButton));
    expect(darkText, isNotNull);
    expect(tester.widget<Text>(title).style?.color, darkText);
    expect(tester.widget<IconButton>(close).color, darkText);
  });

  test('a page header cannot also provide the default back button', () {
    expect(
      () => BullPaymentTransition(
        network: BullPaymentNetwork.bitcoin,
        phase: BullPaymentPhase.sending,
        status: 'Sending',
        headerBuilder: sceneHeader,
        onBack: () {},
        onDone: () {},
      ),
      throwsAssertionError,
    );
  });

  testWidgets('a standalone payment keeps its back arrow and inline badge', (
    tester,
  ) async {
    var backs = 0;
    await tester.pumpWidget(
      wrapWithTheme(
        BullPaymentTransition(
          network: BullPaymentNetwork.bitcoin,
          phase: BullPaymentPhase.sending,
          title: 'Standalone payment',
          status: 'Sending',
          onBack: () => backs++,
          onDone: () {},
        ),
      ),
    );
    final back = find.byType(BackButton);
    final title = find.text('Standalone payment');
    final badge = find.text('BITCOIN');
    expect(find.byType(BullTopBar), findsNothing);
    expect(
      tester.getCenter(badge).dy,
      closeTo(tester.getCenter(title).dy, 0.01),
    );
    expect(tester.getCenter(back).dx, lessThan(tester.getCenter(title).dx));
    await tester.tap(back);
    expect(backs, 1);
  });
}
