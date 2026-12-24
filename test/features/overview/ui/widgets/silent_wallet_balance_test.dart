import 'package:overview_pages/overview_pages.dart'
    show OverviewLocalizations, WalletDetailBalanceCard;
import 'package:silent_pages/silent_pages.dart'
    show SilentLocalizations, SilentWalletBalance;
import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets(
    'Silent balance keeps supplied fiat and uses the wallet unit control',
    (tester) async {
      const fiat = Text('fiat quote');
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.themeData(AppThemeType.light),
          localizationsDelegates: const [
            OverviewLocalizations.delegate,
            SilentLocalizations.delegate,
            ...bullUiLocalizationsDelegates,
          ],
          home: Scaffold(
            body: SilentWalletBalance(balanceSat: 1200, fiatBalance: fiat),
          ),
        ),
      );
      final card = tester.widget<WalletDetailBalanceCard>(
        find.byType(WalletDetailBalanceCard),
      );
      expect(find.byIcon(Icons.visibility), findsNothing);
      expect(find.byIcon(Icons.visibility_off), findsNothing);
      expect(find.byType(Image), findsNothing);
      expect(card.fiatBalance, same(fiat));
      final amount = tester.widget<BullAmount>(find.byType(BullAmount));
      expect(amount.magnitude.value, BigInt.from(1200));
      expect(amount.interactive, isTrue);
    },
  );
}
