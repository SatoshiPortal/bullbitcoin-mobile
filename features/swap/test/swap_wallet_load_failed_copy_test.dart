import 'package:bull_ui/bull_ui.dart' show BullUiLocalizations;
import 'package:flutter_test/flutter_test.dart';
import 'package:swap_feature/src/swap_l10n.dart';

void main() {
  // The balance line of the swap form keeps the swap copy when it moved to
  // bull_ui, in every language: bull_ui's own wallet-load message differs in
  // some of them (French and Spanish).
  for (final locale in BullUiLocalizations.supportedLocales) {
    test('swap balance failure reads as the swap copy in $locale', () async {
      final page = await BullUiLocalizations.delegate.load(locale);
      expect(
        page.swapWalletLoadFailed,
        swapCopy(locale.toString()).walletLoadFailed,
      );
    });
  }
}
