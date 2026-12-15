import 'dart:async';

import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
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
}
