import 'dart:async';

import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/pages.dart' show NetworkSettingsPage;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_app.dart';

void main() {
  Future<Completer<void>> pull(
    WidgetTester tester, {
    bool showProgress = true,
  }) async {
    final refresh = Completer<void>();
    await tester.pumpWidget(
      wrapWithTheme(
        BullPullableBody(
          onRefresh: () => refresh.future,
          showProgress: showProgress,
          slivers: const [SliverToBoxAdapter(child: SizedBox(height: 100))],
        ),
      ),
    );
    await tester.fling(
      find.byType(CustomScrollView),
      const Offset(0, 400),
      1000,
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    return refresh;
  }

  testWidgets('a refresh shows a pinned line, never a circular spinner', (
    tester,
  ) async {
    final refresh = await pull(tester);

    final line = find.byType(LinearProgressIndicator);
    expect(line, findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    final mark = find.byKey(const ValueKey('bull-refresh-mark'));
    expect(
      tester.getTopLeft(line).dy,
      tester.getTopLeft(find.byType(BullRefreshIndicator)).dy,
    );
    expect(tester.getBottomLeft(line).dy, lessThan(tester.getTopLeft(mark).dy));

    refresh.complete();
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<BullFadingLinearProgress>(
            find.byType(BullFadingLinearProgress),
          )
          .trigger,
      isFalse,
    );
  });

  testWidgets(
    'a pull hides active body and app-bar lines until its own fades',
    (tester) async {
      final work = Completer<void>();
      await tester.pumpWidget(
        wrapWithTheme(
          NetworkSettingsPage(
            title: 'Servers',
            busy: true,
            body: BullPullableBody(
              onRefresh: () => work.future,
              slivers: const [
                SliverToBoxAdapter(
                  child: BullFadingLinearProgress(trigger: true),
                ),
              ],
            ),
          ),
        ),
      );
      final lines = find.byType(LinearProgressIndicator);
      Iterable<Element> visibleLines() => lines.evaluate().where((element) {
        final fade = element.findAncestorWidgetOfExactType<FadeTransition>();
        return fade == null || fade.opacity.value > 0;
      });
      expect(visibleLines(), hasLength(1));
      expect(find.byType(BullLoader), findsOneWidget);
      final indicator = tester.state<BullRefreshIndicatorState>(
        find.byType(BullRefreshIndicator),
      );
      final finished = indicator.show();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 1000));
      expect(lines, findsOneWidget);
      expect(
        tester.getTopLeft(lines).dy,
        tester.getTopLeft(find.byType(BullPullableBody)).dy,
      );

      work.complete();
      await finished;
      await tester.pump();
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        expect(lines, findsOneWidget);
      }
      final opacity = tester
          .element(lines)
          .findAncestorWidgetOfExactType<FadeTransition>()
          ?.opacity
          .value;
      expect(opacity, inExclusiveRange(0, 1));

      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(visibleLines(), hasLength(1));
      expect(find.byType(BullLoader), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('a screen with its own progress can hide the line', (
    tester,
  ) async {
    final refresh = await pull(tester, showProgress: false);

    expect(find.byType(LinearProgressIndicator), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsNothing);

    refresh.complete();
    await tester.pumpAndSettle();
  });
}
