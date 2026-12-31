import 'package:bull_ui/bull_ui.dart';
import 'package:logs_pages/logs_pages.dart'
    show
        LogsDeleteContent,
        LogsFilterContent,
        LogsLocalizations,
        showLogsSettingsSheet;
import 'package:bull_ui/testing.dart';
import 'package:flutter/widgets.dart' show Builder, Container;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart'
    show Brightness, Material, MaterialApp, Size, ThemeData;

void main() {
  testWidgets('date selector opens and clears independently', (tester) async {
    var opened = 0;
    var cleared = 0;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: [
          LogsLocalizations.delegate,
          ...bullUiLocalizationsDelegates,
        ],
        theme: testBullThemeData(Brightness.light),
        home: LogsFilterContent<int>(
          severities: const {},
          selectedSeverities: const {},
          onSeverities: (_) {},
          dateLabel: '2026-12-30',
          onDate: () => opened++,
          onClearDate: () => cleared++,
          onReset: null,
        ),
      ),
    );
    await tester.tap(find.byType(BullSelectorField));
    expect(opened, 1);
    final clear = find.byType(BullInputAction);
    expect(tester.getSize(clear).shortestSide, greaterThanOrEqualTo(48));
    await tester.tap(clear);
    expect(cleared, 1);
    expect(opened, 1);
  });

  testWidgets(
    'LogsFilterContent relies on BullBottomSheet for its grab handle',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: [
            LogsLocalizations.delegate,
            ...bullUiLocalizationsDelegates,
          ],
          theme: ThemeData(
            extensions: testBullExtensions,
            textTheme: testBullTypography.toTextTheme(),
          ),
          home: Builder(
            builder: (context) => BullButton.secondary(
              label: 'Open filters',
              onPressed: () => showLogsSettingsSheet(
                context,
                LogsFilterContent<int>(
                  severities: const {},
                  selectedSeverities: const {},
                  onSeverities: (_) {},
                  dateLabel: 'Date',
                  onDate: () {},
                  onClearDate: null,
                  onReset: null,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('OPEN FILTERS'));
      await tester.pumpAndSettle();
      final handles = find.byWidgetPredicate(
        (widget) =>
            widget is Container &&
            widget.constraints?.maxHeight == 4 &&
            (widget.constraints?.maxWidth == 36 ||
                widget.constraints?.maxWidth == 40),
      );
      expect(handles, findsOneWidget);
    },
  );

  testWidgets('LogsDeleteContent pins primary action at viewport bottom', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 260);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: [
          LogsLocalizations.delegate,
          ...bullUiLocalizationsDelegates,
        ],
        theme: testBullThemeData(Brightness.light),
        home: Material(
          child: LogsDeleteContent(
            message: List.filled(20, 'Long confirmation copy.').join(' '),
            onDelete: () {},
            onCancel: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final button = find.byType(BullButton).last;
    final before = tester.getBottomLeft(button).dy;
    expect(before, greaterThanOrEqualTo(260 - BullSpacing.lg - 8));
    expect(before, lessThanOrEqualTo(260));
  });
}
