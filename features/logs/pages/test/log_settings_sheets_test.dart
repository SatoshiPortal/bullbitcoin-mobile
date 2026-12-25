import 'package:bull_ui/bull_ui.dart';
import 'package:logs_pages/logs_pages.dart'
    show LogsFilterContent, showLogsSettingsSheet;
import 'package:bull_ui/testing.dart';
import 'package:flutter/widgets.dart'
    show Builder, Container, TextEditingController;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show MaterialApp, ThemeData;

void main() {
  testWidgets(
    'LogsFilterContent relies on BullBottomSheet for its grab handle',
    (tester) async {
      final controller = TextEditingController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: bullUiLocalizationsDelegates,
          theme: ThemeData(
            extensions: testBullExtensions,
            textTheme: testBullTypography.toTextTheme(),
          ),
          home: Builder(
            builder: (context) => BullButton.secondary(
              label: 'Open filters',
              onPressed: () => showLogsSettingsSheet(
                context,
                LogsFilterContent(
                  severities: const [],
                  dateLabel: 'Date',
                  onDate: () {},
                  clearDateLabel: 'Clear',
                  onClearDate: null,
                  controller: controller,
                  query: '',
                  onQuery: (_) {},
                  searchHint: 'Search',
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
