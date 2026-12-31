import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  for (final bottomBar in [false, true]) {
    testWidgets(
      'a host gutter is not added again in ${bottomBar ? 'the bar' : 'the body'}',
      (tester) async {
        final action = BullButton.primary(label: 'Continue', onPressed: () {});
        const field = SizedBox(
          key: ValueKey('host field'),
          width: double.infinity,
          height: 64,
        );
        const gutter = EdgeInsets.symmetric(horizontal: BullSpacing.page);
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(extensions: testBullExtensions),
            home: BullScaffold(
              body: Padding(
                padding: gutter,
                child: bottomBar
                    ? field
                    : BullPinnedActions(
                        actions: action,
                        applyHorizontalPadding: false,
                        child: field,
                      ),
              ),
              bottomNavigationBar: bottomBar
                  ? Padding(
                      padding: gutter,
                      child: BullPinnedActions.bar(
                        actions: action,
                        applyHorizontalPadding: false,
                      ),
                    )
                  : null,
            ),
          ),
        );
        final actionRect = tester.getRect(find.byType(BullButton));
        final fieldRect = tester.getRect(
          find.byKey(const ValueKey('host field')),
        );
        expect(actionRect.left, fieldRect.left);
        expect(actionRect.right, fieldRect.right);
      },
    );
  }

  for (final bottomBar in [false, true]) {
    testWidgets(
      'pinned actions stay reachable in the ${bottomBar ? 'bar' : 'body'}',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(390, 750);
        tester.view.padding = const FakeViewPadding(bottom: 34);
        addTearDown(tester.view.reset);
        final semantics = tester.ensureSemantics();
        try {
          final child = ListView(
            children: [
              for (var i = 0; i < 60; i++)
                SizedBox(height: 60, child: Text('Row $i')),
            ],
          );
          var tapped = 0;
          final actions = BullButton.primary(
            label: 'Continue',
            onPressed: () => tapped++,
          );
          await tester.pumpWidget(
            MaterialApp(
              theme: ThemeData(extensions: testBullExtensions),
              home: BullScaffold(
                body: bottomBar
                    ? child
                    : BullPinnedActions(actions: actions, child: child),
                bottomNavigationBar: bottomBar
                    ? BullPinnedActions.bar(actions: actions)
                    : null,
              ),
            ),
          );
          final action = find.bySemanticsLabel('Continue');
          final first = tester.getRect(action);
          expect(first.bottom, 750 - 34);
          expect(first.left, BullSpacing.page);
          expect(first.right, 390 - BullSpacing.page);
          await tester.drag(find.byType(ListView), const Offset(0, -500));
          await tester.pumpAndSettle();
          expect(find.text('Row 0'), findsNothing);
          expect(tester.getRect(action), first);

          tester.view.padding = const FakeViewPadding();
          tester.view.viewInsets = const FakeViewPadding(bottom: 280);
          await tester.pumpAndSettle();
          expect(tester.getRect(action).bottom, 750 - 280 - BullSpacing.md);
          await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
          await tester.tap(action);
          expect(tapped, 1);
        } finally {
          semantics.dispose();
        }
      },
    );
  }
}
