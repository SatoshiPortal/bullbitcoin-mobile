import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/testing.dart';
import 'package:swap_feature/src/domain/entities/swap_wallet.dart';
import 'package:swap_feature/src/presentation/transfer_bloc.dart';
import 'package:swap_feature/src/ui/swap_router.dart';

void main() {
  final from = SwapWallet(
    walletRegistrationForTesting(id: 'send', network: BitcoinNetwork.mainnet),
    null,
    false,
  );
  final to = SwapWallet(
    walletRegistrationForTesting(
      id: 'receive',
      network: BitcoinNetwork.mainnet,
    ),
    null,
    false,
  );

  test('a late cross-chain funding txid cannot take over navigation', () {
    const before = TransferState(sendToExternal: true);
    const after = TransferState(sendToExternal: true, txId: 'funding');
    expect(shouldNavigateOnTransferBroadcast(before, after), isFalse);
  });

  test('a broadcast same-chain transfer hands off to the sending wallet', () {
    expect(
      sameChainTransferBroadcast(
        TransferState(fromWallet: from, toWallet: to, txId: 'tx'),
      ),
      (txId: 'tx', walletId: 'send'),
    );
  });

  test('a same-chain transfer without a transaction has nowhere to go', () {
    expect(
      sameChainTransferBroadcast(TransferState(fromWallet: from, toWallet: to)),
      isNull,
    );
  });

  test('an external send is not a same-chain transfer', () {
    expect(
      sameChainTransferBroadcast(
        TransferState(
          fromWallet: from,
          toWallet: to,
          txId: 'tx',
          sendToExternal: true,
        ),
      ),
      isNull,
    );
  });
}
