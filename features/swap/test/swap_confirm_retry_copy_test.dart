import 'package:bull_ui/bull_ui.dart' show BullUiLocalizations;
import 'package:flutter_test/flutter_test.dart';
import 'package:swap_feature/src/swap_l10n.dart';

void main() {
  // The retry button of a rejected order payin kept its feature copy when the
  // confirmation page moved to bull_ui, in every language.
  for (final locale in BullUiLocalizations.supportedLocales) {
    test('confirmation retry reads as the swap copy in $locale', () async {
      final page = await BullUiLocalizations.delegate.load(locale);
      expect(page.swapConfirmRetry, swapCopy(locale.toString()).retry);
    });
  }
}
