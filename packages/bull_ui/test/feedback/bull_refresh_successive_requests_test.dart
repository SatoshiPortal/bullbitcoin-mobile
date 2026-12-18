import 'dart:async';

import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  for (final programmatic in [true, false]) {
    testWidgets(
      'a second ${programmatic ? 'show' : 'pull'} runs within the first visual loop',
      (tester) async {
        final key = GlobalKey<BullRefreshIndicatorState>();
        final secondWork = Completer<void>();
        final statuses = <RefreshIndicatorStatus?>[];
        var calls = 0;
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: BullRefreshIndicator(
                key: key,
                showProgress: false,
                onStatusChange: statuses.add,
                onRefresh: () =>
                    ++calls == 1 ? Future<void>.value() : secondWork.future,
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  children: const [SizedBox(height: 1200)],
                ),
              ),
            ),
          ),
        );
        final indicator = tester.state<BullRefreshIndicatorState>(
          find.byKey(key),
        );
        final first = indicator.show();
        await _snap(tester);
        await first;
        expect(calls, 1);
        expect(statuses.last, RefreshIndicatorStatus.refresh);

        Future<void>? second;
        if (programmatic) {
          second = indicator.show();
          expect(second, isNot(same(first)));
        } else {
          await tester.drag(find.byType(ListView), const Offset(0, 260));
        }
        await _snap(tester);
        expect(calls, 2);
        if (second != null) expect(indicator.show(), same(second));
        secondWork.complete();
        await tester.pumpAndSettle();
        expect(statuses.last, isNull);
      },
    );
  }
}

Future<void> _snap(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
}
