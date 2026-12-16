import 'dart:async';

import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/pages.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  for (final initiallyRefreshing in [true, false]) {
    testWidgets(
      'show awaits existing sync (already running=$initiallyRefreshing)',
      (tester) async {
        final gate = Completer<void>();
        var requests = 0;
        var waits = 0;
        Widget build(bool refreshing) => MaterialApp(
          home: Scaffold(
            body: WalletRefreshBody(
              isRefreshing: refreshing,
              waitForRefresh: () {
                waits++;
                return gate.future;
              },
              onRefresh: () async {
                requests++;
              },
              slivers: const [SliverToBoxAdapter(child: SizedBox(height: 200))],
            ),
          ),
        );
        await tester.pumpWidget(build(initiallyRefreshing));
        if (!initiallyRefreshing) {
          await tester.pumpWidget(build(true));
        }
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));
        expect(
          requests,
          0,
          reason: 'show must not enqueue another pass or fetch price',
        );
        expect(waits, 1);
        expect(find.byType(RefreshProgressIndicator), findsNothing);
        expect(find.byKey(const ValueKey('bull-refresh-mark')), findsNothing);
        final line = find.byType(BullFadingLinearProgress);
        final bar = find.descendant(
          of: line,
          matching: find.byType(LinearProgressIndicator),
        );
        final fade = find.descendant(
          of: line,
          matching: find.byType(FadeTransition),
        );
        void expectLineHidden() {
          expect(
            tester.widget<BullFadingLinearProgress>(line).trigger,
            isFalse,
          );
          expect(tester.widget<FadeTransition>(fade).opacity.value, 0);
          expect(TickerMode.valuesOf(tester.element(bar)).enabled, isFalse);
        }

        expectLineHidden();
        await tester.pumpWidget(build(true));
        expect(waits, 1);
        gate.complete();
        await tester.pumpWidget(build(false));
        await tester.pumpAndSettle();
        expectLineHidden();
        expect(find.byType(RefreshProgressIndicator), findsNothing);
        expect(requests, 0);
        expect(waits, 1);
      },
    );
  }

  testWidgets('a Home pull requests one refresh without a global line', (
    tester,
  ) async {
    final gate = Completer<void>();
    var requests = 0;
    var waits = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: WalletRefreshBody(
            isRefreshing: false,
            showProgress: false,
            waitForRefresh: () async {
              waits++;
            },
            onRefresh: () {
              requests++;
              return gate.future;
            },
            slivers: const [SliverToBoxAdapter(child: SizedBox(height: 800))],
          ),
        ),
      ),
    );
    await tester.drag(find.byType(CustomScrollView), const Offset(0, 500));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(requests, 1);
    expect(waits, 0);
    expect(find.byType(LinearProgressIndicator), findsNothing);
    gate.complete();
    await tester.pumpAndSettle();
  });
}
