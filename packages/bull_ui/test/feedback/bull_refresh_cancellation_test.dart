import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  for (final physics in <ScrollPhysics>[
    const ClampingScrollPhysics(),
    const BouncingScrollPhysics(),
  ]) {
    testWidgets('$physics: a canceled armed pointer does not refresh', (
      tester,
    ) async {
      final statuses = <RefreshIndicatorStatus?>[];
      var calls = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: BullRefreshIndicator(
              showProgress: false,
              onStatusChange: statuses.add,
              onRefresh: () async => calls++,
              child: ListView(
                physics: physics,
                children: const [SizedBox(height: 1200)],
              ),
            ),
          ),
        ),
      );
      final point = tester.getCenter(find.byType(ListView));
      final touch = await tester.startGesture(point);
      for (var i = 1; i <= 5; i++) {
        await touch.moveBy(
          const Offset(0, 70),
          timeStamp: Duration(milliseconds: 40 * i),
        );
        await tester.pump(const Duration(milliseconds: 40));
      }
      expect(statuses.last, RefreshIndicatorStatus.armed);
      await touch.cancel();
      await tester.pumpAndSettle();
      expect(calls, 0);
      expect(statuses, [
        RefreshIndicatorStatus.drag,
        RefreshIndicatorStatus.armed,
        RefreshIndicatorStatus.canceled,
        null,
      ]);
    });
  }
}
