import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/src/animations/bull_refresh_mark.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _row = ValueKey('first item');
const _footer = ValueKey('footer');
const _mark = ValueKey('bull-refresh-mark');

void main() {
  testWidgets('plain pull opens space above the first item', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: BullPullableBody(
            onRefresh: () async {},
            slivers: const [
              SliverToBoxAdapter(child: SizedBox(key: _row, height: 1400)),
            ],
          ),
        ),
      ),
    );
    final row = find.byKey(_row);
    final base = tester.getRect(row);
    final drag = await _pull(tester, 300);
    expect(tester.getTopLeft(row).dy - base.top, greaterThan(80));
    expect(
      tester.getBottomLeft(find.byKey(_mark)).dy,
      lessThan(tester.getTopLeft(row).dy),
    );
    await drag.up();
    await tester.pumpAndSettle();
    expect(tester.getRect(row), base);
  });

  testWidgets('the mark contrasts with an inverse scaffold background', (
    tester,
  ) async {
    final theme = ThemeData.light();
    await tester.pumpWidget(
      MaterialApp(
        theme: theme,
        home: Scaffold(
          backgroundColor: theme.colorScheme.inverseSurface,
          body: BullPullableBody(
            onRefresh: () async {},
            slivers: const [
              SliverToBoxAdapter(child: SizedBox(key: _row, height: 1400)),
            ],
          ),
        ),
      ),
    );
    final drag = await _pull(tester, 300);
    final painter = tester.widget<CustomPaint>(find.byKey(_mark)).painter;
    expect(
      painter,
      isA<BullRefreshMark>().having(
        (mark) => mark.color,
        'color',
        theme.colorScheme.onInverseSurface,
      ),
    );
    await drag.cancel();
    await tester.pumpAndSettle();
  });

  for (final withFooter in [false, true]) {
    testWidgets('native bounce keeps the bottom hit region ($withFooter)', (
      tester,
    ) async {
      final theme = ThemeData(platform: TargetPlatform.iOS);
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: Scaffold(
            body: BullPullableBody(
              onRefresh: () async {},
              slivers: [
                SliverToBoxAdapter(
                  child: ColoredBox(
                    key: _row,
                    color: theme.colorScheme.surface,
                    child: SizedBox(height: withFooter ? 60 : 1400),
                  ),
                ),
              ],
              bottomChild: withFooter
                  ? ColoredBox(
                      key: _footer,
                      color: theme.colorScheme.primary,
                      child: const SizedBox(width: double.infinity, height: 60),
                    )
                  : null,
            ),
          ),
        ),
      );
      final target = find.byKey(withFooter ? _footer : _row);
      final bottom = tester.getBottomLeft(find.byType(CustomScrollView)).dy;
      final drag = await _pull(tester, 180);
      final position = tester
          .state<ScrollableState>(find.byType(Scrollable))
          .position;
      expect(position.pixels, lessThan(0), reason: 'real native bounce');
      final rendered = tester.renderObject(target);
      expect(
        tester
            .hitTestOnBinding(Offset(200, bottom - 3))
            .path
            .map((entry) => entry.target),
        contains(rendered),
        reason: 'the bottom pixel area should not become a blank, non-interactive band',
      );
      await drag.cancel();
      await tester.pumpAndSettle();
    });
  }
}

Future<TestGesture> _pull(WidgetTester tester, double length) async {
  final drag = await tester.startGesture(const Offset(200, 130));
  for (var i = 0; i < 5; i++) {
    await drag.moveBy(Offset(0, length / 5));
    await tester.pump(const Duration(milliseconds: 20));
  }
  return drag;
}
