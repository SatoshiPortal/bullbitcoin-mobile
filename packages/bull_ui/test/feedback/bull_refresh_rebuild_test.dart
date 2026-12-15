import 'dart:async';

import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('loop ticks do not rebuild refresh semantics or planes', (
    tester,
  ) async {
    final key = GlobalKey<BullRefreshIndicatorState>();
    final work = Completer<void>();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: BullPullableBody(
            indicatorKey: key,
            onRefresh: () => work.future,
            slowPlane: const SizedBox(height: 64),
            slivers: const [SliverToBoxAdapter(child: SizedBox(height: 1200))],
          ),
        ),
      ),
    );
    unawaited(tester.state<BullRefreshIndicatorState>(find.byKey(key)).show());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 750));
    // Let the snap spring reach its resting height before measuring.
    await tester.pump(const Duration(milliseconds: 500));
    final listener = find
        .descendant(
          of: find.byKey(key),
          matching: find.byWidgetPredicate(
            (widget) => widget is NotificationListener<ScrollNotification>,
          ),
        )
        .first;
    final before = tester.widget(listener);
    await tester.pump(const Duration(milliseconds: 50));
    expect(tester.widget(listener), same(before));
    work.complete();
    await tester.pumpAndSettle();
  });
}
