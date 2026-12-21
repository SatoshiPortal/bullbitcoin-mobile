import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Future<Future<bool>> openSheet(
    WidgetTester tester, {
    bool isDismissible = true,
  }) async {
    Future<bool>? result;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.themeData(AppThemeType.light),
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: TextButton(
                onPressed: () {
                  result = BullConfirmSheet.show(
                    context: context,
                    title: 'Delete server?',
                    message: 'This custom server will be removed.',
                    cancelLabel: 'Cancel',
                    confirmLabel: 'Delete',
                    isDismissible: isDismissible,
                  );
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    final openedResult = result;
    if (openedResult == null) {
      fail('Expected BullConfirmSheet.show to return a Future');
    }
    return openedResult;
  }

  testWidgets('confirm returns true', (tester) async {
    final resultFuture = await openSheet(tester);

    await tester.tap(find.text('DELETE'));
    await tester.pumpAndSettle();

    expect(await resultFuture, isTrue);
  });

  testWidgets('cancel returns false', (tester) async {
    final resultFuture = await openSheet(tester);

    await tester.tap(find.text('CANCEL'));
    await tester.pumpAndSettle();

    expect(await resultFuture, isFalse);
  });

  testWidgets('header close button returns false', (tester) async {
    final resultFuture = await openSheet(tester);

    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();

    expect(await resultFuture, isFalse);
  });

  testWidgets('scrim tap returns false', (tester) async {
    final resultFuture = await openSheet(tester);

    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();

    expect(await resultFuture, isFalse);
  });

  testWidgets('system back returns false', (tester) async {
    final resultFuture = await openSheet(tester);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expect(await resultFuture, isFalse);
  });

  testWidgets('swipe-down fling returns false', (tester) async {
    final resultFuture = await openSheet(tester);

    await tester.fling(
      find.byType(BullConfirmSheet),
      const Offset(0, 400),
      1200,
    );
    await tester.pumpAndSettle();

    expect(await resultFuture, isFalse);
  });

  testWidgets('scrim tap does not close when isDismissible is false', (
    tester,
  ) async {
    final resultFuture = await openSheet(tester, isDismissible: false);

    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();

    expect(find.byType(BullConfirmSheet), findsOneWidget);

    await tester.tap(find.text('CANCEL'));
    await tester.pumpAndSettle();

    expect(await resultFuture, isFalse);
  });

  testWidgets('announces itself as a route named by its title', (tester) async {
    final handle = tester.ensureSemantics();
    try {
      await openSheet(tester);

      final title = find.semantics.byPredicate(
        (node) =>
            node.label == 'Delete server?' && node.flagsCollection.namesRoute,
      );
      expect(title, findsOne);
      expect(
        find.semantics.ancestor(
          of: title,
          matching: find.semantics.byPredicate(
            (node) => node.flagsCollection.scopesRoute,
          ),
        ),
        findsAtLeast(1),
      );
    } finally {
      handle.dispose();
    }
  });

  testWidgets('exposes semantics labels for title, close, and actions', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    try {
      await openSheet(tester);

      expect(find.bySemanticsLabel('Delete server?'), findsOneWidget);
      expect(tester.getSemantics(find.byTooltip('Close')).tooltip, 'Close');
      expect(find.bySemanticsLabel('Cancel'), findsOneWidget);
      expect(find.bySemanticsLabel('Delete'), findsOneWidget);
    } finally {
      handle.dispose();
    }
  });
}
