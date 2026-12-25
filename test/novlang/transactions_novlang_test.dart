import 'package:bb_mobile/generated/novlang/novlang_transactions_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show Locale;
import 'package:novlang/novlang.dart';
import 'package:transactions_pages/transactions_pages.dart';

void main() {
  test(
    'the Activity catalogue applies Apple vocabulary in every locale',
    () async {
      for (final locale in TransactionsLocalizations.supportedLocales) {
        final apple = await NovlangTransactionsLocalizationsDelegate(
          NovlangPolicy.apple,
        ).load(locale);
        expect(apple.coreSwapsChainPending, isNotEmpty, reason: '$locale');
      }
      const en = Locale('en');
      final apple = await NovlangTransactionsLocalizationsDelegate(
        NovlangPolicy.apple,
      ).load(en);
      final normal = await NovlangTransactionsLocalizationsDelegate(
        NovlangPolicy.none,
      ).load(en);
      expect(apple.coreSwapsChainPending, 'Transfer is not yet initialized.');
      expect(normal.coreSwapsChainPending, 'Swap is not yet initialized.');
      expect(apple.transactionDetailLabelTransferId, 'Transfer ID');
      expect(normal.transactionDetailLabelTransferId, 'Swap ID');
      expect(apple.transactionDetailLabelTransferStatus, 'Transfer status');
      expect(normal.transactionDetailLabelTransferStatus, 'Swap status');
      expect(apple.transactionDetailLabelTransferFee, 'Transfer Fee');
      expect(normal.transactionDetailLabelTransferFee, 'Swap fee');
    },
  );
}
