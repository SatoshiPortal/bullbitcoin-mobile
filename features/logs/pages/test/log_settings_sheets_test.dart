import 'package:bull_ui/bull_ui.dart';
import 'package:logs_pages/logs_pages.dart'
    show LogsFilterContent, LogsLocalizations, showLogsSettingsSheet;
import 'package:bull_ui/testing.dart';
import 'package:flutter/widgets.dart' show Builder, Container;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show MaterialApp, ThemeData;

void main() {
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
      await tester.tap(find.text('Open filters'));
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
}
