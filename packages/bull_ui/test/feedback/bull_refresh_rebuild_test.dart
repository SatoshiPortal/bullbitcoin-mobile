import 'dart:async';

import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets(
    'new parent content paints on the next frame during refresh and hold',
    (tester) async {
      final key = GlobalKey<BullRefreshIndicatorState>();
      final work = Completer<void>();
      final statuses = <RefreshIndicatorStatus?>[];
      var content = 'Initial';
      late StateSetter updateParent;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) {
                updateParent = setState;
                return BullRefreshIndicator(
                  key: key,
                  onRefresh: () => work.future,
                  onStatusChange: statuses.add,
                  child: ListView(children: [Text(content)]),
                );
              },
            ),
          ),
        ),
      );
      final shown = tester
          .state<BullRefreshIndicatorState>(find.byKey(key))
          .show();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(statuses.last, RefreshIndicatorStatus.refresh);

      updateParent(() => content = 'While pending');
      await tester.pump();
      expect(find.text('Initial'), findsNothing);
      expect(find.text('While pending'), findsOneWidget);
      expect(statuses.last, RefreshIndicatorStatus.refresh);

      work.complete();
      await shown;
      expect(statuses.last, RefreshIndicatorStatus.refresh);
      updateParent(() => content = 'While holding');
      await tester.pump();
      expect(find.text('While pending'), findsNothing);
      expect(find.text('While holding'), findsOneWidget);
      expect(statuses.last, RefreshIndicatorStatus.refresh);

      await tester.pumpAndSettle();
    },
  );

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
    final semantics = find.descendant(
      of: find.byKey(key),
      matching: find.byWidgetPredicate(
        (widget) =>
            widget is Semantics &&
            (widget.properties.customSemanticsActions?.isNotEmpty ?? false),
      ),
    );
    final before = tester.widget(semantics);
    await tester.pump(const Duration(milliseconds: 50));
    expect(tester.widget(semantics), same(before));
    work.complete();
    await tester.pumpAndSettle();
  });
}
