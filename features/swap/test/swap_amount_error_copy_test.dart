import 'package:bull_ui/bull_ui.dart' show BullUiLocalizations;
import 'package:flutter_test/flutter_test.dart';
import 'package:swap_feature/src/swap_l10n.dart';

void main() {
  // The amount errors of the swap form moved to bull_ui with the form; they
  // keep the swap copy in every language.
  for (final locale in BullUiLocalizations.supportedLocales) {
    test('amount errors read as the swap copy in $locale', () async {
      final page = await BullUiLocalizations.delegate.load(locale);
      final swap = swapCopy(locale.toString());
      expect(page.swapInsufficientFunds, swap.swapInsufficientFunds);
      expect(
        page.swapErrorAmountBelowMinimum('25000'),
        swap.swapErrorAmountBelowMinimum('25000'),
      );
      expect(
        page.swapErrorAmountAboveMaximum('1000000'),
        swap.swapErrorAmountAboveMaximum('1000000'),
      );
    });
  }
}
