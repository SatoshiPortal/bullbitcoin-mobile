import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:coins_pages/coins_pages.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show Builder;

void main() {
  testWidgets(
    'the coins sheet exposes header and selectable 48 dp label chips',
    (tester) async {
      final semantics = tester.ensureSemantics();
      final changes = <CoinsSortFilterChoice>[];
      await tester.pumpWidget(
        wrapWithTheme(
          Builder(
            builder: (context) => BullFilterButton(
              tooltip: 'Open',
              active: true,
              onPressed: () => CoinsSortFilterSheet.show(
                context,
                showKeychain: false,
                selection: (
                  sort: 1,
                  keychain: 0,
                  frozen: 0,
                  labels: const {'KYC'},
                ),
                allLabels: const {'KYC'},
                onChanged: changes.add,
              ),
            ),
          ),
          localizationsDelegates: [
            CoinsLocalizations.delegate,
            ...bullUiLocalizationsDelegates,
          ],
        ),
      );
      await tester.tap(find.byTooltip('Open'));
      await tester.pumpAndSettle();
      expect(find.text('Keychain'), findsNothing);

      expect(
        find.ancestor(
          of: find.text('Sort & Filter'),
          matching: find.byWidgetPredicate(
            (w) => w is Semantics && w.properties.header == true,
          ),
        ),
        findsOneWidget,
      );

      expect(
        tester.getSemantics(find.text('KYC')),
        isSemantics(
          label: 'KYC',
          isButton: true,
          isSelected: true,
          hasSelectedState: true,
          hasTapAction: true,
        ),
      );
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));

      // Reset clears the filters and keeps the order.
      await tester.tap(find.text('RESET'));
      await tester.pumpAndSettle();
      expect(changes.single.sort, 1);
      expect(changes.single.labels, isEmpty);
      semantics.dispose();
    },
  );
}
