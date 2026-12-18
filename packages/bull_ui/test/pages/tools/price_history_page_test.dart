import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/pages.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  for (final theme in [AppThemeType.light, AppThemeType.dark]) {
    testWidgets(
      'keeps the chart panel on the page background in ${theme.name} mode',
      (tester) async {
        final chartKey = ValueKey('price-chart-${theme.name}');
        final themeData = AppTheme.themeData(theme);

        await tester.pumpWidget(
          MaterialApp(
            theme: themeData,
            home: PriceHistoryPage(
              title: 'Price history',
              onBack: () {},
              chart: SizedBox(key: chartKey),
            ),
          ),
        );

        final scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
        expect(scaffold.backgroundColor, themeData.scaffoldBackgroundColor);

        final panel = tester.widget<Container>(
          find
              .ancestor(
                of: find.byKey(chartKey),
                matching: find.byType(Container),
              )
              .first,
        );
        expect(panel.child, find.byKey(chartKey).evaluate().single.widget);
        expect(panel.color, scaffold.backgroundColor);
      },
    );
  }
}
