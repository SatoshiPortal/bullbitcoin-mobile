import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Future<void> openSheet(WidgetTester tester, Widget content) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: testBullExtensions),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () =>
                  BullBottomSheet.show<void>(context: context, child: content),
              child: const Text('Open sheet'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open sheet'));
    await tester.pumpAndSettle();
  }

  testWidgets('announces one header and a named 48 dp close action', (
    tester,
  ) async {
    await openSheet(
      tester,
      const BullSheetContent(title: 'Instructions', body: Text('Some steps')),
    );
    final headings = tester.semantics.simulatedAccessibilityTraversal().where(
      (node) => node.label == 'Instructions',
    );
    expect(headings, hasLength(1));
    expect(
      headings.single,
      matchesSemantics(label: 'Instructions', isHeader: true),
    );
    final close = find.byTooltip('Close');
    expect(tester.getSize(close), const Size.square(48));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await tester.tap(close);
    await tester.pumpAndSettle();
    expect(find.byType(BullSheetContent), findsNothing);
  });

  testWidgets('opt-in footer spacing separates the body from the action', (
    tester,
  ) async {
    for (final spacing in [0.0, BullSpacing.md]) {
      await openSheet(
        tester,
        BullSheetContent(
          title: 'Edit server',
          body: const Text('Server URL'),
          footerSpacing: spacing,
          footer: BullButton.primary(label: 'Save', onPressed: () {}),
        ),
      );
      final body = tester.getRect(find.text('Server URL'));
      final footer = tester.getRect(find.byType(BullButton));
      expect(footer.top - body.bottom, closeTo(spacing, 0.01));
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
    }
  });

  testWidgets('honors an explicit close action and tooltip', (tester) async {
    var cancelled = false;
    await openSheet(
      tester,
      BullSheetContent(
        title: 'Edit address',
        body: const Text('Existing address'),
        close: BullSheetCloseAction(
          tooltip: 'Discard draft',
          onPressed: () => cancelled = true,
        ),
      ),
    );
    await tester.tap(find.byTooltip('Discard draft'));
    expect(cancelled, isTrue);
    expect(find.byType(BullSheetContent), findsOneWidget);
  });

  testWidgets('inset animation moves the footer without rebuilding the body', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(402, 600);
    addTearDown(tester.view.reset);

    var builds = 0;
    await openSheet(
      tester,
      BullSheetContent(
        title: 'Edit server',
        body: Builder(
          builder: (context) {
            builds++;
            final media = MediaQuery.of(context);
            return Text('${media.size.width}', textScaler: media.textScaler);
          },
        ),
        footer: const SizedBox(key: Key('footer'), height: 48),
      ),
    );
    final footer = find.byKey(const Key('footer'));
    final initialBottom = tester.getBottomLeft(footer).dy;
    final initialBuilds = builds;

    for (final inset in [40.0, 120.0, 220.0, 120.0, 40.0, 0.0]) {
      tester.view.viewInsets = FakeViewPadding(bottom: inset);
      await tester.pump();
      expect(tester.getBottomLeft(footer).dy, initialBottom - inset);
    }
    expect(builds - initialBuilds, 0, reason: 'IME-only ticks');

    tester.view.physicalSize = const Size(420, 600);
    await tester.pump();
    expect(find.text('420.0'), findsOneWidget);
    expect(builds - initialBuilds, 1, reason: 'real viewport width changed');
  });

  testWidgets('scrolls the body and pins the footer above viewInsets', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(402, 600);
    addTearDown(tester.view.reset);
    var saved = false;
    await openSheet(
      tester,
      BullSheetContent(
        title: 'Edit server',
        body: const Column(
          children: [
            TextField(decoration: InputDecoration(labelText: 'Server')),
            SizedBox(height: 700),
            Text('Last instruction'),
          ],
        ),
        footer: BullButton.primary(
          label: 'Save',
          onPressed: () => saved = true,
        ),
      ),
    );
    final save = find.bySemanticsLabel('Save');
    final normalBottom = tester.getBottomLeft(save).dy;
    await tester.tap(find.byType(TextField));
    tester.view.viewInsets = const FakeViewPadding(bottom: 270);
    await tester.pumpAndSettle();
    final keyboardBottom = normalBottom - 270;
    expect(tester.getBottomLeft(save).dy, keyboardBottom);
    expect(tester.getBottomLeft(save).dy, lessThan(600 - 270));
    expect(find.text('Last instruction').hitTestable(), findsNothing);
    await tester.drag(
      find.byType(SingleChildScrollView),
      const Offset(0, -900),
    );
    await tester.pumpAndSettle();
    expect(find.text('Last instruction').hitTestable(), findsOneWidget);
    expect(tester.getBottomLeft(save).dy, keyboardBottom);
    await tester.tap(save);
    expect(saved, isTrue);
  });
}
