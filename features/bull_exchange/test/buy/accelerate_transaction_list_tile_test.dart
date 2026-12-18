import 'package:bull_exchange/bull_exchange.dart'
    show AccelerateTransactionListTile, ExchangeLocalizations;
import 'package:bull_ui/app_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:bull_ui/bull_ui.dart' show BullListRow, BullLoader;
import 'package:gif/gif.dart';

void main() {
  for (final theme in [AppThemeType.light, AppThemeType.dark]) {
    for (final reducedMotion in [false, true]) {
      testWidgets('acceleration tile $theme reduced motion $reducedMotion', (
        tester,
      ) async {
        var taps = 0;
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.themeData(theme),
            localizationsDelegates:
                ExchangeLocalizations.localizationsDelegates,
            supportedLocales: ExchangeLocalizations.supportedLocales,
            home: MediaQuery(
              data: MediaQueryData(disableAnimations: reducedMotion),
              child: Scaffold(
                body: AccelerateTransactionListTile(
                  orderId: 'order',
                  onTap: () => taps++,
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(find.byType(CircularProgressIndicator), findsNothing);
        expect(
          tester.getSize(find.byType(BullLoader)),
          const Size.square(BullLoader.smallSize),
        );
        expect(find.byType(Gif), reducedMotion ? findsNothing : findsOneWidget);
        expect(
          find.byIcon(Icons.schedule),
          reducedMotion ? findsOneWidget : findsNothing,
        );
        final row = tester.widget<BullListRow>(find.byType(BullListRow));
        expect(row.title, isNotEmpty);
        expect(row.subtitle, isNotEmpty);
        expect(find.byIcon(Icons.fast_forward_outlined), findsOneWidget);
        await tester.tap(find.byType(BullListRow));
        expect(taps, 1);
        await tester.pumpWidget(const SizedBox.shrink());
      });
    }
  }
}
