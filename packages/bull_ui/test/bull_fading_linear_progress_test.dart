import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_app.dart';

void main() {
  const key = ValueKey('bull-fading-linear-progress');
  const duration = Duration(milliseconds: 100);

  double opacityOf(WidgetTester tester) {
    return tester
        .widget<FadeTransition>(
          find.descendant(
            of: find.byKey(key),
            matching: find.byType(FadeTransition),
          ),
        )
        .opacity
        .value;
  }

  testWidgets('false trigger preserves layout and becomes scheduler-idle', (
    tester,
  ) async {
    await tester.pumpWidget(
      wrapWithTheme(
        const BullFadingLinearProgress(
          key: key,
          trigger: false,
          height: 7,
          duration: duration,
        ),
      ),
    );

    expect(tester.getSize(find.byKey(key)).height, 7);
    expect(
      tester.widget<AnimatedOpacity>(find.byType(AnimatedOpacity)).opacity,
      0,
    );

    await tester.pump(duration);

    expect(opacityOf(tester), 0);
    expect(tester.binding.transientCallbackCount, 0);
  });

  testWidgets('true trigger keeps transient callbacks active', (tester) async {
    await tester.pumpWidget(
      wrapWithTheme(
        const BullFadingLinearProgress(
          key: key,
          trigger: true,
          duration: duration,
        ),
      ),
    );

    expect(tester.binding.transientCallbackCount, greaterThan(0));

    await tester.pump(const Duration(milliseconds: 40));

    expect(tester.binding.transientCallbackCount, greaterThan(0));
  });

  testWidgets('true to false fades through an intermediate opacity', (
    tester,
  ) async {
    await tester.pumpWidget(
      wrapWithTheme(
        const BullFadingLinearProgress(
          key: key,
          trigger: true,
          duration: duration,
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 10));

    await tester.pumpWidget(
      wrapWithTheme(
        const BullFadingLinearProgress(
          key: key,
          trigger: false,
          duration: duration,
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 40));

    expect(opacityOf(tester), greaterThan(0));
    expect(opacityOf(tester), lessThan(1));

    await tester.pump(const Duration(milliseconds: 70));

    expect(opacityOf(tester), 0);
    expect(tester.binding.transientCallbackCount, 0);
  });

  testWidgets('keeps ticker enabled during fade-out', (tester) async {
    await tester.pumpWidget(
      wrapWithTheme(
        const BullFadingLinearProgress(
          key: key,
          trigger: true,
          duration: duration,
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 10));
    await tester.pumpWidget(
      wrapWithTheme(
        const BullFadingLinearProgress(
          key: key,
          trigger: false,
          duration: duration,
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 40));
    expect(
      tester
          .widget<TickerMode>(
            find.descendant(
              of: find.byKey(key),
              matching: find.byType(TickerMode),
            ),
          )
          .enabled,
      isTrue,
    );
    await tester.pump(duration);
    await tester.pump();
    expect(
      tester
          .widget<TickerMode>(
            find.descendant(
              of: find.byKey(key),
              matching: find.byType(TickerMode),
            ),
          )
          .enabled,
      isFalse,
    );
    expect(tester.binding.transientCallbackCount, 0);
  });

  testWidgets('does not disable a ticker re-enabled before fade-out ends', (
    tester,
  ) async {
    await tester.pumpWidget(
      wrapWithTheme(
        const BullFadingLinearProgress(
          key: key,
          trigger: true,
          duration: duration,
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 10));
    await tester.pumpWidget(
      wrapWithTheme(
        const BullFadingLinearProgress(
          key: key,
          trigger: false,
          duration: duration,
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 40));
    await tester.pumpWidget(
      wrapWithTheme(
        const BullFadingLinearProgress(
          key: key,
          trigger: true,
          duration: duration,
        ),
      ),
    );
    await tester.pump(duration);
    expect(
      tester
          .widget<TickerMode>(
            find.descendant(
              of: find.byKey(key),
              matching: find.byType(TickerMode),
            ),
          )
          .enabled,
      isTrue,
    );
    expect(tester.binding.transientCallbackCount, greaterThan(0));
  });

  for (final (themeType, expectedForeground, expectedBackground) in [
    (
      AppThemeType.light,
      AppColors.light.primary,
      AppColors.light.surfaceContainerHighest,
    ),
    (
      AppThemeType.dark,
      AppColors.dark.primaryText,
      AppColors.dark.surfaceContainerHighest,
    ),
  ]) {
    testWidgets(
      'uses unified 3dp sharp track and themed defaults in ${themeType.name}',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.themeData(themeType),
            home: const Scaffold(
              body: BullFadingLinearProgress(
                key: key,
                trigger: true,
                value: 0.4,
              ),
            ),
          ),
        );
        expect(
          tester.getSize(find.byKey(key)).height,
          BullFadingLinearProgress.defaultHeight,
        );
        final barFinder = find.descendant(
          of: find.byKey(key),
          matching: find.byType(LinearProgressIndicator),
        );
        final bar = tester.widget<LinearProgressIndicator>(barFinder);
        expect(bar.value, 0.4);
        expect(bar.color, expectedForeground);
        expect(bar.backgroundColor, expectedBackground);
        final indicatorTheme = ProgressIndicatorTheme.of(
          tester.element(barFinder),
        );
        expect(indicatorTheme.borderRadius, BorderRadius.zero);
        expect(indicatorTheme.stopIndicatorRadius, 0);
        expect(indicatorTheme.trackGap, 0);
      },
    );
  }

  testWidgets(
    'reduced motion keeps indeterminate semantics and zero transient callbacks',
    (tester) async {
      final handle = tester.ensureSemantics();
      try {
        await tester.pumpWidget(
          wrapWithTheme(
            const MediaQuery(
              data: MediaQueryData(disableAnimations: true),
              child: BullFadingLinearProgress(
                key: key,
                trigger: true,
                duration: duration,
              ),
            ),
          ),
        );
        await tester.pump();

        final barFinder = find.descendant(
          of: find.byKey(key),
          matching: find.byType(LinearProgressIndicator),
        );
        final bar = tester.widget<LinearProgressIndicator>(barFinder);
        expect(bar.value, isNull);
        expect(tester.getSemantics(barFinder).value, isEmpty);
        expect(tester.binding.transientCallbackCount, 0);
      } finally {
        handle.dispose();
      }
    },
  );

  testWidgets(
    'defers onHidden when duration is zero so ancestor setState is safe',
    (tester) async {
      var hiddenCount = 0;
      late StateSetter setParentState;
      var trigger = true;

      await tester.pumpWidget(
        wrapWithTheme(
          StatefulBuilder(
            builder: (context, setState) {
              setParentState = setState;
              return BullFadingLinearProgress(
                key: key,
                trigger: trigger,
                duration: Duration.zero,
                onHidden: () {
                  hiddenCount++;
                  setState(() {});
                },
              );
            },
          ),
        ),
      );
      await tester.pump();

      setParentState(() => trigger = false);
      await tester.pump();
      await tester.pump();

      expect(hiddenCount, 1);
      expect(tester.takeException(), isNull);
    },
  );
}
