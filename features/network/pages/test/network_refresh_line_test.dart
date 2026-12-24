import 'dart:async';

import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:network_pages/network_pages.dart' show NetworkSettingsPage;

void main() {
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
      expect(visibleLines(), hasLength(2));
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
      expect(visibleLines(), hasLength(2));
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
