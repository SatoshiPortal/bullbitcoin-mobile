import 'package:bull_ui/app_theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  void expectPlainPill(SwitchThemeData theme, AppColors colors) {
    const off = <WidgetState>{};
    const on = {WidgetState.selected};
    expect(theme.trackColor?.resolve(off), colors.textMuted);
    expect(theme.trackColor?.resolve(on), colors.primary);
    for (final states in [off, on]) {
      expect(theme.thumbColor?.resolve(states), colors.onPrimaryFixed);
      expect(theme.trackOutlineColor?.resolve(states), colors.transparent);
      expect(theme.trackOutlineWidth?.resolve(states), 0);
      // The transparent circle only preserves Material's thumb geometry.
      final glyph = theme.thumbIcon?.resolve(states);
      expect(glyph?.icon, Icons.circle);
      expect(glyph?.color, colors.transparent);
    }
  }

  for (final (type, colors) in [
    (AppThemeType.light, AppColors.light),
    (AppThemeType.dark, AppColors.dark),
  ]) {
    testWidgets('raw Material switches inherit the plain pill ($type)', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.themeData(type),
          home: Scaffold(body: Switch(value: false, onChanged: (_) {})),
        ),
      );
      expectPlainPill(
        SwitchTheme.of(tester.element(find.byType(Switch))),
        colors,
      );
    });
  }
}
