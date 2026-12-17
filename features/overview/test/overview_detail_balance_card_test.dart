import 'package:bull_ui/pages.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:overview/src/widgets/overview_detail_balance_card.dart';
import 'package:secrets/secrets.dart' show WalletSigner;

void main() {
  for (final (signer, identity) in [
    (WalletSigner.local, null),
    (WalletSigner.none, 'Watch-Only'),
    (WalletSigner.remote, 'Watch-Signer'),
  ]) {
    test(
      'uses the same amount for both displays and retains identity ($signer)',
      () {
        final card = buildDetailBalanceCard(
          signer: signer,
          balanceSat: BigInt.from(123),
          fiatBalance: (balanceSat) => Text('$balanceSat sats'),
          watchOnlyLabel: 'Watch-Only',
          watchSignerLabel: 'Watch-Signer',
        );
        expect(card.identityLabel, identity);
        expect(
          card.balanceText,
          isA<WalletDetailBalanceAmount>()
              .having((amount) => amount.balanceSat, 'balanceSat', 123)
              .having((amount) => amount.fieldManual, 'fieldManual', true),
        );
        expect(
          card.fiatBalance,
          isA<Text>().having((text) => text.data, 'data', '123 sats'),
        );
        expect(card.eyeToggle, isNull);
      },
    );
  }
}
