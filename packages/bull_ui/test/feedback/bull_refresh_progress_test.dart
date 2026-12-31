import 'dart:async';

import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  for (final offEdge in [false, true]) {
    testWidgets(
      '${offEdge ? 'off-edge show' : 'pull'} pins animated progress to the safe area until work completes',
      (tester) async {
        const padding = 24.0;
        final key = GlobalKey<BullRefreshIndicatorState>();
        final work = Completer<void>();
        final controller = ScrollController(
          initialScrollOffset: offEdge ? 200 : 0,
        );
        addTearDown(controller.dispose);
        var calls = 0;
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => MediaQuery(
                  data: MediaQuery.of(context)
                      .copyWith(padding: const EdgeInsets.only(top: padding)),
                  child: BullRefreshIndicator(
                    key: key,
                    onRefresh: () {
                      calls++;
                      return work.future;
                    },
                    child: ListView.builder(
                      controller: controller,
                      padding: EdgeInsets.zero,
                      itemCount: 40,
                      itemExtent: 56,
                      itemBuilder: (_, index) => Text('Row $index'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        if (offEdge) {
          unawaited(
            tester.state<BullRefreshIndicatorState>(find.byKey(key)).show(),
          );
        } else {
          await tester.drag(find.byType(ListView), const Offset(0, 360));
        }
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 120));
        await tester.pump(const Duration(milliseconds: 130));
        expect(calls, 1);

        final top = tester.getTopLeft(find.byKey(key)).dy + padding;
        final line = find.byKey(const ValueKey('bull-refresh-progress'));
        final bar = find.descendant(
          of: line,
          matching: find.byType(LinearProgressIndicator),
        );
        final paint = find.descendant(
          of: bar,
          matching: find.byType(CustomPaint),
        );
        final fade = find
            .ancestor(of: bar, matching: find.byType(FadeTransition))
            .first;
        double opacity() => tester.widget<FadeTransition>(fade).opacity.value;
        expect(tester.getTopLeft(line).dy, top);
        expect(tester.widget<LinearProgressIndicator>(bar).value, isNull);
        expect(opacity(), greaterThan(0));
        final first = tester.widget<CustomPaint>(paint).painter;
        if (first == null) fail('Expected SDK progress painter');
        await tester.pump(const Duration(milliseconds: 130));
        expect(tester.getTopLeft(line).dy, top);
        expect(
          tester.widget<CustomPaint>(paint).painter?.shouldRepaint(first),
          isTrue,
        );
        expect(opacity(), greaterThan(0));
        final beforeCompletion = opacity();

        work.complete();
        await tester.pump();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expect(tester.getTopLeft(line).dy, top);
        expect(opacity(), inExclusiveRange(0, beforeCompletion));
        await tester.pumpAndSettle();
      },
    );
  }

  testWidgets('the line fades around a pending refresh and stops ticking', (
    tester,
  ) async {
    final refresh = Completer<void>();
    var calls = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: BullRefreshIndicator(
            onRefresh: () {
              calls++;
              return refresh.future;
            },
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              children: const [Text('Content')],
            ),
          ),
        ),
      ),
    );
    final line = find.byType(BullFadingLinearProgress);
    final fade = find.descendant(
      of: line,
      matching: find.byType(FadeTransition),
    );
    bool trigger() => tester.widget<BullFadingLinearProgress>(line).trigger;
    double opacity() => tester.widget<FadeTransition>(fade).opacity.value;

    expect(trigger(), isFalse);
    expect(opacity(), 0);
    await tester.drag(find.byType(ListView), const Offset(0, 340));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(calls, 1);
    expect(trigger(), isTrue);
    final bar = tester.widget<LinearProgressIndicator>(
      find.descendant(of: line, matching: find.byType(LinearProgressIndicator)),
    );
    expect(bar.value, isNull);
    expect(bar.color, isNull);
    expect(bar.backgroundColor, isNull);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(opacity(), inExclusiveRange(0, 1));
    await tester.pump(const Duration(seconds: 1));
    expect(opacity(), 1);

    refresh.complete();
    await tester.pump();
    await tester.pump();
    expect(trigger(), isFalse);
    await tester.pump(const Duration(milliseconds: 500));
    expect(opacity(), inExclusiveRange(0, 1));
    await tester.pump(const Duration(milliseconds: 520));
    await tester.pump();
    expect(opacity(), 0);
    expect(tester.binding.transientCallbackCount, 0);
  });

  testWidgets('reduced motion uses the SDK bar and keeps its fade', (
    tester,
  ) async {
    final refresh = Completer<void>();
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: true),
            child: Scaffold(
              body: BullRefreshIndicator(
                onRefresh: () => refresh.future,
                child: ListView(children: const [Text('Content')]),
              ),
            ),
          ),
        ),
      ),
    );
    final state = tester.state<BullRefreshIndicatorState>(
      find.byType(BullRefreshIndicator),
    );
    final shown = state.show();
    await tester.pump();
    final line = find.byType(LinearProgressIndicator);
    final mark = find.byKey(const ValueKey('bull-refresh-cubes'));
    expect(line, findsOneWidget);
    expect(tester.widget<LinearProgressIndicator>(line).value, isNull);
    expect(mark, findsOneWidget);
    await tester.pump(const Duration(milliseconds: 150));

    refresh.complete();
    await shown;
    await tester.pump();
    expect(mark, findsNothing);
    expect(line, findsOneWidget);
    final fade = find
        .ancestor(of: line, matching: find.byType(FadeTransition))
        .first;
    await tester.pump(const Duration(milliseconds: 500));
    expect(
      tester.widget<FadeTransition>(fade).opacity.value,
      inExclusiveRange(0, 1),
    );
    await tester.pumpAndSettle();
    expect(tester.widget<FadeTransition>(fade).opacity.value, 0);
  });
}
