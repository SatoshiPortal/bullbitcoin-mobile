import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Widget _host(Widget child) => MaterialApp(
  theme: AppTheme.themeData(AppThemeType.light),
  home: Scaffold(
    body: Center(
      child: SizedBox(
        width: 210,
        child: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(1.3)),
          child: child,
        ),
      ),
    ),
  ),
);

void main() {
  testWidgets('grows for a long label and places errors below the box', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(BullSelectorField(label: 'Date', hint: 'Any', onTap: () {})),
    );
    final short = tester.getSize(find.byType(BullSelectorField)).height;
    expect(short, greaterThanOrEqualTo(64));
    await tester.pumpWidget(
      _host(
        BullSelectorField(
          label: 'A long date label that wraps across several lines',
          hint: 'Any',
          onTap: () {},
        ),
      ),
    );
    expect(
      tester.getSize(find.byType(BullSelectorField)).height,
      greaterThan(short),
    );
    await tester.pumpWidget(
      _host(
        BullSelectorField(
          label: 'A long date label that wraps across several lines',
          hint: 'Any',
          onTap: () {},
          errorText: 'Invalid date',
        ),
      ),
    );
    final box = find.descendant(
      of: find.byType(BullSelectorField),
      matching: find.byWidgetPredicate(
        (widget) =>
            widget is DecoratedBox &&
            widget.decoration is BoxDecoration &&
            (widget.decoration as BoxDecoration).border != null,
      ),
    );
    expect(
      tester.getTopLeft(find.text('Invalid date')).dy,
      greaterThanOrEqualTo(tester.getBottomLeft(box).dy),
    );
  });

  testWidgets('names the selector and responds across the box', (tester) async {
    var taps = 0;
    final semantics = tester.ensureSemantics();
    try {
      await tester.pumpWidget(
        _host(
          BullSelectorField(
            label: 'Start date',
            value: '2026-12-30',
            hint: 'Any date',
            onTap: () => taps++,
          ),
        ),
      );
      expect(
        tester.getSemantics(find.bySemanticsLabel('Start date')),
        isSemantics(
          label: 'Start date',
          value: '2026-12-30',
          isButton: true,
          hasEnabledState: true,
          isEnabled: true,
          hasTapAction: true,
        ),
      );
      final rect = tester.getRect(find.byType(BullSelectorField));
      await tester.tapAt(rect.topLeft + const Offset(4, 4));
      await tester.tapAt(rect.bottomRight - const Offset(4, 4));
      expect(taps, 2);
      await tester.pumpWidget(
        _host(
          BullSelectorField(
            label: 'Start date',
            hint: 'Any date',
            enabled: false,
            onTap: () => taps++,
          ),
        ),
      );
      await tester.tap(find.byType(BullSelectorField));
      expect(taps, 2);
      expect(
        tester.getSemantics(find.bySemanticsLabel('Start date')),
        isSemantics(
          label: 'Start date',
          value: 'Any date',
          isButton: true,
          hasEnabledState: true,
        ),
      );
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('clear is a separate named 48 dp action only for a value', (
    tester,
  ) async {
    var taps = 0;
    var clears = 0;
    final semantics = tester.ensureSemantics();
    try {
      Widget field(String? value) => _host(
        BullSelectorField(
          label: 'Date',
          value: value,
          hint: 'Any',
          onTap: () => taps++,
          onClear: () => clears++,
          clearTooltip: 'Clear date',
        ),
      );
      await tester.pumpWidget(field(null));
      expect(find.bySemanticsLabel('Clear date'), findsNothing);
      await tester.pumpWidget(field('2026-12-30'));
      final clear = find.bySemanticsLabel('Clear date');
      expect(clear, findsOneWidget);
      expect(tester.getSize(clear).shortestSide, greaterThanOrEqualTo(48));
      await tester.tap(clear);
      expect(clears, 1);
      expect(taps, 0);
    } finally {
      semantics.dispose();
    }
  });
}
