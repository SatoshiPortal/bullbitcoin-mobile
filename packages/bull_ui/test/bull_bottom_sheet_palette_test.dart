import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  for (final theme in AppThemeType.values) {
    final dark = theme == AppThemeType.dark;
    final fill = dark ? const Color(0xFF000000) : const Color(0xFFF5F4F0);
    final edge = dark
        ? const BorderSide(color: Color(0xFF373738))
        : BorderSide.none;
    final scrim = dark
        ? const Color(0xD914161B)
        : const Color(0xFF000000).withValues(alpha: 0.45);

    for (final useKit in [true, false]) {
      testWidgets('$theme sheet palette (use kit: $useKit)', (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.themeData(theme),
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () {
                    const body = SizedBox(height: 100);
                    if (useKit) {
                      BullBottomSheet.show<void>(context: context, child: body);
                    } else {
                      showModalBottomSheet<void>(
                        context: context,
                        builder: (_) => body,
                      );
                    }
                  },
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();

        final sheet = find.byType(BottomSheet);
        final material = tester.widget<Material>(
          find.descendant(of: sheet, matching: find.byType(Material)).first,
        );
        final shape = material.shape as RoundedRectangleBorder;
        final barrier = tester.widget<ModalBarrier>(
          find.byType(ModalBarrier).last,
        );
        expect(
          (material.color, shape.side, barrier.color),
          (fill, edge, scrim),
        );
        expect(
          shape.borderRadius,
          const BorderRadius.vertical(top: Radius.circular(8)),
        );
      });
    }

    testWidgets('$theme stacked kit sheets preserve the intended scrim', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.themeData(theme),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => BullBottomSheet.show<void>(
                  context: context,
                  child: Builder(
                    builder: (context) => TextButton(
                      onPressed: () => BullBottomSheet.show<void>(
                        context: context,
                        child: const SizedBox(height: 100),
                      ),
                      child: const Text('Open second'),
                    ),
                  ),
                ),
                child: const Text('Open first'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open first'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open second'));
      await tester.pumpAndSettle();

      Iterable<Color> paintedBarriers() => tester
          .widgetList<ModalBarrier>(find.byType(ModalBarrier))
          .map((barrier) => barrier.color)
          .whereType<Color>()
          .where((color) => color.a != 0);

      expect(paintedBarriers(), dark ? [scrim] : [scrim, scrim]);
      // The upper barrier remains dismissible even when scrim stacking is
      // suppressed, and the original scrim is restored when it is dismissed.
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsOneWidget);
      expect(paintedBarriers(), [scrim]);
    });
  }
}
