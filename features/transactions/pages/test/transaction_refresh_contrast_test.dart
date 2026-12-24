import 'dart:async';
import 'dart:math' as math;

import 'package:bull_ui/testing.dart' show testBullThemeData;
import 'package:bull_ui/bull_ui.dart' show bullUiLocalizationsDelegates;
import 'package:transactions_pages/transactions_pages.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  for (final theme in Brightness.values) {
    for (final pending in [true, false]) {
      final screen = pending ? 'pending' : 'details';
      testWidgets(
        '$screen has a contrasting animated refresh in ${theme.name}',
        (tester) async {
          final work = Completer<void>();
          Future<void> refresh() => work.future;
          await tester.pumpWidget(
            MaterialApp(
              theme: testBullThemeData(theme)
                  .copyWith(platform: TargetPlatform.android),
              localizationsDelegates: const [
                TransactionsLocalizations.delegate,
                ...bullUiLocalizationsDelegates,
              ],
              supportedLocales: TransactionsLocalizations.supportedLocales,
              home: TransactionDetailsViewPage(
                title: TransactionDetailsTitle.kind(
                  pending ? .bitcoinPayment : .liquidPayment,
                ),
                fromHistory: !pending,
                onClose: () {},
                onRefresh: refresh,
                rows: [
                  TransactionDetailsTextRow(
                    label: const TransactionDetailsLabel.kind(.status),
                    value: pending ? 'Pending in the mempool' : 'Confirmed',
                  ),
                  const TransactionDetailsAmountRow(
                    label: TransactionDetailsLabel.kind(.payinAmount),
                    amount: TransactionDetailsAmount.sats(10000),
                  ),
                ],
              ),
            ),
          );
          await tester.pump();
          await tester.drag(find.byType(ListView), const Offset(0, 360));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 120));
          await tester.pump(const Duration(milliseconds: 120));

          final line = find.byKey(const ValueKey('bull-refresh-progress'));
          final bar = find.descendant(
            of: line,
            matching: find.byType(LinearProgressIndicator),
          );
          final context = tester.element(bar);
          final sdk = tester.widget<LinearProgressIndicator>(bar);
          final progressTheme = ProgressIndicatorTheme.of(context);
          final foreground = sdk.color ?? progressTheme.color;
          final track = sdk.backgroundColor ?? progressTheme.linearTrackColor;
          if (foreground == null || track == null) {
            fail('Expected resolved line colours');
          }
          final fade = find
              .ancestor(of: bar, matching: find.byType(FadeTransition))
              .first;
          double opacity() => tester.widget<FadeTransition>(fade).opacity.value;
          final backdrop = Theme.of(context).scaffoldBackgroundColor;
          final first = Color.alphaBlend(
            foreground.withValues(alpha: opacity()),
            backdrop,
          );
          final second = Color.alphaBlend(
            track.withValues(alpha: opacity()),
            backdrop,
          );
          expect(sdk.value, isNull);
          expect(
            tester.getTopLeft(line).dy,
            tester.getBottomLeft(find.byType(AppBar)).dy,
          );
          // WCAG 2.1 AA 1.4.11 non-text UI component contrast (>= 3:1).
          expect(_contrast(first, second), greaterThanOrEqualTo(3.0));
          expect(opacity(), 1);

          final paint = find.descendant(
            of: bar,
            matching: find.byType(CustomPaint),
          );
          final initial = tester.widget<CustomPaint>(paint).painter;
          if (initial == null) fail('Expected the SDK progress painter');
          await tester.pump(const Duration(milliseconds: 100));
          expect(
            tester.widget<CustomPaint>(paint).painter?.shouldRepaint(initial),
            isTrue,
          );
          work.complete();
          await tester.pump();
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 500));
          expect(opacity(), inExclusiveRange(0, 1));
          await tester.pumpAndSettle();
          expect(opacity(), 0);
        },
      );
    }
  }
}

double _contrast(Color a, Color b) {
  final x = a.computeLuminance();
  final y = b.computeLuminance();
  return (math.max(x, y) + .05) / (math.min(x, y) + .05);
}
