import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'test_app.dart';

void main() {
  group('BullTopBar', () {
    testWidgets('paints the given background colour', (tester) async {
      const background = Color(0xFF123456);
      await tester.pumpWidget(
        wrapWithTheme(const BullTopBar(title: 'Import', color: background)),
      );

      expect(find.text('IMPORT'), findsOneWidget);
      expect(
        find.byWidgetPredicate((w) => w is Container && w.color == background),
        findsOneWidget,
      );
    });

    testWidgets('shows a title widget in place of the title text', (
      tester,
    ) async {
      await tester.pumpWidget(
        wrapWithTheme(
          const BullTopBar(title: 'Import', titleWidget: Text('Logo')),
        ),
      );

      expect(find.text('Logo'), findsOneWidget);
      expect(find.text('IMPORT'), findsNothing);
    });

    testWidgets('names its back and close buttons', (tester) async {
      await tester.pumpWidget(
        wrapWithTheme(
          BullTopBar(title: 'Import', onBack: () {}, onAction: () {}),
        ),
      );

      expect(find.byTooltip('Back'), findsOneWidget);
      expect(find.byTooltip('Close'), findsOneWidget);
    });

    testWidgets('keeps both buttons at the 48dp tap target', (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(
        wrapWithTheme(
          BullTopBar(title: 'Import', onBack: () {}, onAction: () {}),
        ),
      );

      for (final tooltip in ['Back', 'Close']) {
        final node = tester.getSemantics(find.byTooltip(tooltip));
        expect(
          node.rect.size,
          const Size.square(BullSizes.touchTarget),
          reason: '$tooltip is a frequent action, below 48dp it is a miss',
        );
        expect(node.getSemanticsData().tooltip, tooltip);
        expect(node.getSemanticsData().label, isEmpty);
      }

      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      handle.dispose();
    });

    for (final scale in [1.0, 2.0]) {
      testWidgets(
        'centers the title on the back and action icons at $scale x',
        (tester) async {
          await tester.pumpWidget(
            _withTextScale(
              scale,
              BullTopBar(title: 'Import', onBack: () {}, onAction: () {}),
            ),
          );

          final title = tester.getCenter(find.text('IMPORT'));
          for (final tooltip in ['Back', 'Close']) {
            final icon = tester.getCenter(find.byTooltip(tooltip));
            expect(
              (title.dy - icon.dy).abs(),
              lessThanOrEqualTo(0.5),
              reason:
                  '$tooltip and the title must share a vertical center, '
                  'otherwise the bar reads misaligned',
            );
          }
        },
      );
    }

    testWidgets('grows for a tall custom title instead of clipping it', (
      tester,
    ) async {
      const copy = 'A long custom page title';
      await tester.pumpWidget(
        _withTextScale(
          2,
          SizedBox(
            width: 320,
            child: BullTopBar(
              title: 'Board to Ark',
              // Ark pages pass a subtitle titleWidget without a line bound, so
              // at 2 x it wraps past the 48 dp icon slot.
              titleWidget: const BullText(copy, role: BullTextRole.subtitle),
              onBack: () {},
              onAction: () {},
            ),
          ),
        ),
      );

      final title = tester.getRect(find.text(copy));
      expect(
        title.height,
        greaterThan(BullSizes.touchTarget),
        reason: 'the subtitle wraps at 2 x, so a fixed 48 dp slot clips it',
      );
      final bar = tester.getRect(find.byType(BullTopBar));
      expect(title.top, greaterThanOrEqualTo(bar.top));
      expect(title.bottom, lessThanOrEqualTo(bar.bottom));
      final icon = tester.getCenter(find.byTooltip('Back'));
      expect(
        (title.center.dy - icon.dy).abs(),
        lessThanOrEqualTo(0.5),
        reason: 'a grown bar must still center the title on its icons',
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('names a custom trailing action with its tooltip', (
      tester,
    ) async {
      await tester.pumpWidget(
        wrapWithTheme(
          BullTopBar(
            title: 'Coins',
            onAction: () {},
            actionIcon: BullIcons.tune,
            actionTooltip: 'Sort & Filter',
          ),
        ),
      );

      expect(find.byTooltip('Sort & Filter'), findsOneWidget);
    });

    testWidgets('keeps a long title on one ellipsized header line', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      const title = 'A very long localized screen title that cannot fit';
      await tester.pumpWidget(
        wrapWithTheme(BullTopBar(title: title, onBack: () {})),
      );

      final visibleTitle = find.text(title.toUpperCase());
      final text = tester.widget<Text>(visibleTitle);
      final context = tester.element(visibleTitle);
      expect(text.maxLines, 1);
      expect(text.overflow, TextOverflow.ellipsis);
      expect(text.style?.fontSize, context.bullType.caption.fontSize);
      expect(text.style?.fontWeight, FontWeight.w700);
      expect(text.style?.letterSpacing, 1.4);
      expect(text.style?.color, context.bull.text);
      expect(
        tester.getSemantics(find.bySemanticsLabel(title)),
        matchesSemantics(label: title, isHeader: true),
      );
      expect(find.bySemanticsLabel(title.toUpperCase()), findsNothing);
      semantics.dispose();
    });

    group('below the status-bar inset', () {
      const inset = 24.0;

      void useInset(WidgetTester tester) {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(400, 800);
        const padding = FakeViewPadding(top: inset);
        tester.view.padding = padding;
        tester.view.viewPadding = padding;
        addTearDown(tester.view.reset);
      }

      /// The controls and the title must sit under the inset, on one line.
      void expectBelowInset(WidgetTester tester) {
        final back = tester.getRect(find.byTooltip('Back'));
        final title = tester.getRect(find.text('IMPORT'));
        expect(
          back.top,
          greaterThanOrEqualTo(inset),
          reason: 'the back button must not paint under the status bar',
        );
        expect(
          title.top,
          greaterThanOrEqualTo(inset),
          reason: 'the title must not paint under the status bar',
        );
        expect(
          (title.center.dy - back.center.dy).abs(),
          lessThanOrEqualTo(0.5),
          reason: 'the title and the back button must share a center',
        );
        expect(tester.takeException(), isNull);
      }

      testWidgets('in the BullPageShell toolbar', (tester) async {
        useInset(tester);
        await tester.pumpWidget(
          wrapWithTheme(
            BullPageShell(
              title: 'Import',
              onBack: () {},
              onAction: () {},
              body: const SizedBox(height: 200),
            ),
          ),
        );

        expectBelowInset(tester);
      });

      testWidgets('in an AppBar flexibleSpace', (tester) async {
        useInset(tester);
        await tester.pumpWidget(
          _app(
            Scaffold(
              appBar: AppBar(
                forceMaterialTransparency: true,
                automaticallyImplyLeading: false,
                toolbarHeight: 56,
                flexibleSpace: BullTopBar(
                  title: 'Import',
                  onBack: () {},
                  onAction: () {},
                ),
              ),
              body: const SizedBox.expand(),
            ),
          ),
        );

        final bar = tester.getRect(find.byType(BullTopBar));
        expect(
          tester.getRect(find.byType(AppBar)).bottom,
          bar.bottom,
          reason: 'the bar keeps the bottom edge of the app bar',
        );
        expectBelowInset(tester);
      });

      testWidgets('in an unbounded Column', (tester) async {
        useInset(tester);
        await tester.pumpWidget(
          wrapWithTheme(
            Column(
              children: [
                BullTopBar(title: 'Import', onBack: () {}, onAction: () {}),
                const Expanded(child: SizedBox.expand()),
              ],
            ),
          ),
        );

        expectBelowInset(tester);
      });
    });

    test('refuses a custom action icon without a name', () {
      expect(
        () => BullTopBar(
          title: 'Coins',
          onAction: () {},
          actionIcon: BullIcons.tune,
        ),
        throwsAssertionError,
      );
    });
  });
}

Widget _app(Widget home) => MaterialApp(
  theme: ThemeData(
    extensions: testBullExtensions,
    textTheme: testBullTypography.toTextTheme(),
  ),
  home: home,
);

Widget _withTextScale(double scale, Widget child) => wrapWithTheme(
  Builder(
    builder: (context) => MediaQuery(
      data: MediaQuery.of(context)
          .copyWith(textScaler: TextScaler.linear(scale)),
      child: child,
    ),
  ),
);
