import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('the whole cubes fit inside the parallax gap throughout a pull', (
    tester,
  ) async {
    const header = ValueKey('header');
    const row = ValueKey('row');
    const mark = ValueKey('bull-refresh-cubes');
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: TargetPlatform.android),
        home: Scaffold(
          body: BullPullableBody(
            onRefresh: () async {},
            slowPlane: const SizedBox(key: header, height: 70),
            slivers: const [
              SliverToBoxAdapter(child: SizedBox(key: row, height: 1200)),
            ],
          ),
        ),
      ),
    );
    final drag = await tester.startGesture(const Offset(200, 160));
    await drag.moveBy(const Offset(0, 24));
    for (final delta in [25.0, 50.0, 75.0, 120.0]) {
      await drag.moveBy(Offset(0, delta));
      await tester.pump();
      final rect = tester.getRect(find.byKey(mark));
      final headerBottom = tester.getBottomLeft(find.byKey(header)).dy;
      final rowTop = tester.getTopLeft(find.byKey(row)).dy;
      expect(rect.top, greaterThanOrEqualTo(headerBottom - .01));
      expect(rect.bottom, lessThanOrEqualTo(rowTop + .01));
    }
    await drag.cancel();
    await tester.pumpAndSettle();
  });
}
