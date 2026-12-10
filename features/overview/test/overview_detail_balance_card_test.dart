import 'package:bull_ui/pages.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:overview/src/ui/widgets/overview_detail_balance_card.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/secrets.dart' show WalletSigner;

void main() {
  const bitcoin = AssetImage('bitcoin');
  const liquid = AssetImage('liquid');
  const eyeToggle = SizedBox(key: ValueKey('eye'));
  const syncingIndicator = SizedBox(key: ValueKey('syncing'));

  void expectCard({
    required Network network,
    required WalletSigner signer,
    required BigInt? balanceSat,
    required AssetImage background,
    required bool isLiquid,
    required bool signsLocally,
    required bool watchOnly,
    required int displayedSat,
  }) {
    final card = buildDetailBalanceCard(
      network: network,
      signer: signer,
      balanceSat: balanceSat,
      bitcoinBackground: bitcoin,
      liquidBackground: liquid,
      eyeToggle: eyeToggle,
      fiatBalance: (balanceSat) => Text('$balanceSat sats'),
      syncingIndicator: syncingIndicator,
    );

    expect(card.background, same(background));
    expect(card.isLiquid, isLiquid);
    expect(card.signsLocally, signsLocally);
    expect(card.watchOnly, watchOnly);
    expect(
      card.balanceText,
      isA<WalletDetailBalanceAmount>().having(
        (amount) => amount.balanceSat,
        'balanceSat',
        displayedSat,
      ),
    );
    expect(
      card.fiatBalance,
      isA<Text>().having((text) => text.data, 'data', '$displayedSat sats'),
    );
    expect(card.eyeToggle, same(eyeToggle));
    expect(card.syncingIndicator, same(syncingIndicator));
  }

  test('local Bitcoin uses the secure artwork and local signer styling', () {
    expectCard(
      network: BitcoinNetwork.mainnet,
      signer: WalletSigner.local,
      balanceSat: BigInt.from(123),
      background: bitcoin,
      isLiquid: false,
      signsLocally: true,
      watchOnly: false,
      displayedSat: 123,
    );
  });

  test('local Liquid uses the instant artwork and local signer styling', () {
    expectCard(
      network: LiquidNetwork.mainnet,
      signer: WalletSigner.local,
      balanceSat: BigInt.from(456),
      background: liquid,
      isLiquid: true,
      signsLocally: true,
      watchOnly: false,
      displayedSat: 456,
    );
  });

  test(
    'watch-only Bitcoin uses watch-only instead of local signer styling',
    () {
      expectCard(
        network: BitcoinNetwork.mainnet,
        signer: WalletSigner.none,
        balanceSat: BigInt.from(789),
        background: bitcoin,
        isLiquid: false,
        signsLocally: false,
        watchOnly: true,
        displayedSat: 789,
      );
    },
  );

  test('a null balance falls back to zero for both card amounts', () {
    expectCard(
      network: BitcoinNetwork.mainnet,
      signer: WalletSigner.local,
      balanceSat: null,
      background: bitcoin,
      isLiquid: false,
      signsLocally: true,
      watchOnly: false,
      displayedSat: 0,
    );
  });
}
