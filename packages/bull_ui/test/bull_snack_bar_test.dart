import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_app.dart';

void main() {
  testWidgets('BullSnackBar fires the undo action callback', (tester) async {
    var undone = 0;
    late BuildContext ctx;

    await tester.pumpWidget(
      wrapWithTheme(
        Builder(
          builder: (context) {
            ctx = context;
            return const SizedBox.shrink();
          },
        ),
      ),
    );

    BullSnackBar.show(
      ctx,
      message: '2 coins unfrozen',
      leadingIcon: BullIcons.acUnit,
      actionLabel: 'Undo',
      onAction: () => undone++,
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Undo'), findsOneWidget);
    expect(find.text('2 coins unfrozen'), findsOneWidget);

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();

    expect(undone, 1);
  });

  testWidgets('BullSnackBar action has button semantics and 48 dp tap target', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    try {
      late BuildContext ctx;

      await tester.pumpWidget(
        wrapWithTheme(
          Builder(
            builder: (context) {
              ctx = context;
              return const SizedBox.shrink();
            },
          ),
        ),
      );

      BullSnackBar.show(
        ctx,
        message: '2 coins unfrozen',
        actionLabel: 'Undo',
        onAction: () {},
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      final action = find.bySemanticsLabel('Undo');
      expect(action, findsOneWidget);
      expect(tester.getSemantics(action), isSemantics(isButton: true));

      final size = tester.getSize(action);
      expect(size.width, greaterThanOrEqualTo(48));
      expect(size.height, greaterThanOrEqualTo(48));

      BullSnackBar.dismiss();
      await tester.pumpAndSettle();
    } finally {
      handle.dispose();
    }
  });

  testWidgets('BullSnackBar wraps the message in a single live region', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    try {
      late BuildContext ctx;

      await tester.pumpWidget(
        wrapWithTheme(
          Builder(
            builder: (context) {
              ctx = context;
              return const SizedBox.shrink();
            },
          ),
        ),
      );

      BullSnackBar.show(ctx, message: 'Copied to clipboard');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      final liveRegions = find.byWidgetPredicate(
        (widget) =>
            widget is Semantics &&
            widget.container &&
            widget.properties.liveRegion == true,
      );
      expect(liveRegions, findsOneWidget);

      final semantics = tester.getSemantics(find.text('Copied to clipboard'));
      expect(semantics.flagsCollection.isLiveRegion, isTrue);

      BullSnackBar.dismiss();
      await tester.pumpAndSettle();
    } finally {
      handle.dispose();
    }
  });

  testWidgets(
    'BullSnackBar leaves no pending timer after the widget tree is disposed',
    (tester) async {
      late BuildContext ctx;

      await tester.pumpWidget(
        wrapWithTheme(
          Builder(
            builder: (context) {
              ctx = context;
              return const SizedBox.shrink();
            },
          ),
        ),
      );

      BullSnackBar.show(ctx, message: 'Transient notice');
      await tester.pump();

      // Dispose the widget tree immediately without waiting for auto-dismiss.
      // Do not pump past the 3s display duration: the test framework's
      // post-test invariant (`!timersPending`) fails if the timer outlived
      // widget disposal.
      await tester.pumpWidget(const SizedBox.shrink());
      expect(find.text('Transient notice'), findsNothing);
    },
  );
}
