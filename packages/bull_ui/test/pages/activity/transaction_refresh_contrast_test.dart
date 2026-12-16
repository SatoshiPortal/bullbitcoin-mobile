import 'dart:async';
import 'dart:math' as math;

import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart'
    show BullUiLocalizations, bullUiLocalizationsDelegates;
import 'package:bull_ui/pages.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  for (final theme in AppThemeType.values) {
    for (final pending in [true, false]) {
      final screen = pending ? 'pending' : 'details';
      testWidgets(
        '$screen has a contrasting animated refresh in ${theme.name}',
        (tester) async {
          final work = Completer<void>();
          Future<void> refresh() => work.future;
          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.themeData(theme)
                  .copyWith(platform: TargetPlatform.android),
              localizationsDelegates: bullUiLocalizationsDelegates,
              supportedLocales: BullUiLocalizations.supportedLocales,
              home: pending
                  ? PendingTransactionPage(
                      data: const PendingTransactionData(
                        title: 'Bitcoin transaction',
                      ),
                      onClose: () {},
                      onRefresh: refresh,
                      status: const Text('Pending in the mempool'),
                      amount: const Text('10,000 sats'),
                      details: const Text('Incoming test payment'),
                    )
                  : TransactionDetailsContent(
                      title: 'Liquid transaction',
                      onClose: () {},
                      onRefresh: refresh,
                      isIncoming: true,
                      status: const Text('Confirmed'),
                      amount: const Text('10,000 sats'),
                      details: const Text('Incoming test payment'),
                      addNoteLabel: 'Add note',
                    ),
            ),
          );
          await tester.pump();
          await tester.drag(
            find.byType(CustomScrollView),
            const Offset(0, 360),
          );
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
          expect(_contrast(first, second), greaterThanOrEqualTo(4.5));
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
