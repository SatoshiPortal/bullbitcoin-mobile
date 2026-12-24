import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:coins_pages/coins_pages.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'CoinsSortFilterPanel exposes header and selectable 48 dp label chips',
    (tester) async {
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(
        wrapWithTheme(
          CoinsSortFilterPanel(
            showKeychain: false,
            selection: (sort: 0, keychain: 0, frozen: 0, labels: const {'KYC'}),
            allLabels: const {'KYC'},
            onReset: () {},
            onApply: (_) {},
          ),
          localizationsDelegates: const [CoinsLocalizations.delegate],
        ),
      );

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
        matchesSemantics(
          label: 'KYC',
          isButton: true,
          isSelected: true,
          hasSelectedState: true,
          hasTapAction: true,
        ),
      );

      final chipTarget = find.ancestor(
        of: find.text('KYC'),
        matching: find.byType(GestureDetector),
      );
      final size = tester.getSize(chipTarget.first);
      expect(size.width, greaterThanOrEqualTo(48));
      expect(size.height, greaterThanOrEqualTo(48));
      semantics.dispose();
    },
  );
}
