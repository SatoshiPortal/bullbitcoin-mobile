import 'dart:math' as math;

import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Widget wrap(Widget child) => MaterialApp(
    theme: ThemeData(
      extensions: testBullExtensions,
      textTheme: testBullTypography.toTextTheme(),
    ),
    home: child,
  );

  group('BullPageShell', () {
    testWidgets('moves the only heading at the actual scroll boundary', (
      tester,
    ) async {
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      const title = 'Before you start';
      final large = find.text(title);
      final small = find.text(title.toUpperCase());

      void expectOnlyHeading() {
        final headings = tester.semantics
            .simulatedAccessibilityTraversal()
            .where((node) => node.label == title);
        expect(headings, hasLength(1));
        expect(headings.single, matchesSemantics(label: title, isHeader: true));
      }

      await tester.pumpWidget(
        wrap(
          MediaQuery.withClampedTextScaling(
            minScaleFactor: 2,
            child: BullPageShell(
              collapsingTitle: title,
              scrollController: scroll,
              bodyPadding: const EdgeInsets.only(top: 17, left: 12, right: 12),
              body: const SizedBox(height: 1000),
            ),
          ),
        ),
      );
      final viewportTop = tester
          .getTopLeft(find.byType(SingleChildScrollView))
          .dy;
      final threshold = tester.getBottomLeft(large).dy - viewportTop;
      expect(small, findsNothing);
      expectOnlyHeading();

      scroll.jumpTo(threshold - 1);
      await tester.pump();
      expect(tester.getBottomLeft(large).dy, viewportTop + 1);
      expect(small, findsNothing);
      expectOnlyHeading();

      scroll.jumpTo(threshold);
      await tester.pump();
      expect(tester.getBottomLeft(large).dy, viewportTop);
      expect(small, findsOneWidget);
      expectOnlyHeading();

      scroll.jumpTo(threshold - 1);
      await tester.pump();
      expect(small, findsNothing);
      expectOnlyHeading();
    });

    testWidgets(
      'renders top bar with trailing widget, scrollable body, and pinned footer actions',
      (tester) async {
        final handle = tester.ensureSemantics();
        var backTapped = 0;
        var skipTapped = 0;
        var primaryTapped = 0;
        var secondaryTapped = 0;

        await tester.pumpWidget(
          wrap(
            BullPageShell(
              title: 'Before you start',
              onBack: () => backTapped++,
              trailing: BullButton.ghost(
                label: 'Skip',
                compact: true,
                uppercase: true,
                onPressed: () => skipTapped++,
              ),
              body: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (var i = 0; i < 30; i++)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Text('Item $i'),
                    ),
                ],
              ),
              showFooterDivider: true,
              footerActions: [
                BullButton.primary(
                  label: 'Continue',
                  uppercase: true,
                  onPressed: () => primaryTapped++,
                ),
                BullButton.secondary(
                  label: 'Import wallet',
                  uppercase: true,
                  onPressed: () => secondaryTapped++,
                ),
              ],
            ),
          ),
        );

        expect(find.text('BEFORE YOU START'), findsOneWidget);
        expect(find.byType(SingleChildScrollView), findsOneWidget);
        expect(find.bySemanticsLabel('Continue'), findsOneWidget);
        expect(find.bySemanticsLabel('Import wallet'), findsOneWidget);

        await tester.tap(find.byTooltip('Back'));
        await tester.tap(find.bySemanticsLabel('Skip'));
        await tester.tap(find.bySemanticsLabel('Continue'));
        await tester.tap(find.bySemanticsLabel('Import wallet'));
        expect(backTapped, 1);
        expect(skipTapped, 1);
        expect(primaryTapped, 1);
        expect(secondaryTapped, 1);

        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        handle.dispose();
      },
    );

    for (final bottomInset in [34.0, 0.0]) {
      testWidgets('uses the larger footer gap with a $bottomInset dp inset', (
        tester,
      ) async {
        tester.view.devicePixelRatio = 2;
        tester.view.physicalSize = const Size(804, 1748);
        final padding = FakeViewPadding(bottom: bottomInset * 2);
        tester.view.padding = padding;
        tester.view.viewPadding = padding;
        addTearDown(tester.view.reset);

        const bodyKey = Key('body');
        const footerKey = Key('footer');
        await tester.pumpWidget(
          wrap(
            const BullPageShell(
              scrollable: false,
              applyHorizontalPadding: false,
              body: SizedBox.expand(key: bodyKey),
              footer: SizedBox(key: footerKey, height: 52),
            ),
          ),
        );

        final screen = tester.getRect(find.byType(BullPageShell));
        final body = tester.getRect(find.byKey(bodyKey));
        final footer = tester.getRect(find.byKey(footerKey));
        expect(
          screen.bottom - footer.bottom,
          math.max(bottomInset, BullSpacing.md),
        );
        expect(footer.top - body.bottom, BullSpacing.sm);
        expect(footer.left - screen.left, BullSpacing.page);
        expect(screen.right - footer.right, BullSpacing.page);
      });
    }

    testWidgets(
      'does not double-wrap scroll when caller owns ListView (scrollable: false)',
      (tester) async {
        await tester.pumpWidget(
          wrap(
            BullPageShell(
              title: 'Accounts',
              scrollable: false,
              body: ListView.builder(
                itemCount: 5,
                itemBuilder: (_, i) => Text('Row $i'),
              ),
            ),
          ),
        );
        expect(find.byType(SingleChildScrollView), findsNothing);
        expect(find.byType(ListView), findsOneWidget);
        expect(find.text('Row 0'), findsOneWidget);
      },
    );

    testWidgets('hides footer when keyboard is visible if requested', (
      tester,
    ) async {
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(viewInsets: EdgeInsets.only(bottom: 300)),
          child: wrap(
            BullPageShell(
              title: 'Search',
              hideFooterWhenKeyboardVisible: true,
              body: const Text('Field'),
              footerActions: [
                BullButton.primary(label: 'Done', onPressed: () {}),
              ],
            ),
          ),
        ),
      );
      expect(find.text('Done'), findsNothing);
    });

    testWidgets('a passive page does not rebuild its body for IME ticks', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(400, 800);
      addTearDown(tester.view.reset);
      var builds = 0;
      await tester.pumpWidget(
        wrap(
          BullPageShell(
            resizeToAvoidBottomInset: false,
            body: Builder(
              builder: (context) {
                builds++;
                final media = MediaQuery.of(context);
                return Text('${media.size.width}');
              },
            ),
          ),
        ),
      );
      final initialBuilds = builds;
      final scrollView = find.byType(SingleChildScrollView);
      final viewport = tester.getRect(scrollView);
      for (final inset in [80.0, 160.0, 240.0, 160.0, 80.0, 0.0]) {
        tester.view.viewInsets = FakeViewPadding(bottom: inset);
        await tester.pump();
        expect(tester.getRect(scrollView), viewport);
      }
      expect(builds - initialBuilds, 0, reason: 'IME-only ticks');

      tester.view.physicalSize = const Size(450, 800);
      await tester.pump();
      expect(find.text('450.0'), findsOneWidget);
      expect(tester.getSize(scrollView).width, 450);
    });

    testWidgets('supports full-bleed BullPatternBackground behind content', (
      tester,
    ) async {
      await tester.pumpWidget(
        wrap(
          BullPageShell(
            background: const BullPatternBackground(
              tone: BullPatternTone.launch,
            ),
            body: const Text('OWN YOUR MONEY'),
            footerActions: [
              BullButton.onDark(
                label: 'Import wallet',
                uppercase: true,
                onPressed: () {},
              ),
            ],
          ),
        ),
      );
      expect(find.byType(BullPatternBackground), findsOneWidget);
      expect(find.text('OWN YOUR MONEY'), findsOneWidget);
    });
  });
}
