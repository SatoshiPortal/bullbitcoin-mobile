import 'package:address_view/address_view.dart';
import 'package:bull_payjoin/bull_payjoin.dart'
    show PayjoinReceiverSession, PayjoinStatus;
import 'package:flutter_test/flutter_test.dart';
import 'package:receive/receive.dart' show ReceiveWallet;
import 'package:receive/src/presentation/bloc/receive_bloc.dart';
import 'package:primitives/primitives.dart'
    show BitcoinNetwork, LiquidNetwork, ScriptType;
import 'package:transactions/transactions.dart'
    show WalletTransaction, WalletTransactionDirection, WalletTransactionStatus;
import 'package:swaps/swaps.dart'
    show LnReceiveSwap, Swap, SwapStatus, SwapType;

void main() {
  test(
    'recomposing the receive amount preserves the full PQ endpoint in the QR',
    () {
      const address = '2N47mmrWXsNBvQR6k78hWJoTji57zXwNcU7';
      const endpoint =
          'HTTPS://PAYJO.IN:443/TXJCGKTKXLUUZ#EX1WKV8CEC'
          '-OH1QYPM59NK2LXXS4890SUAXXYT25Z2VAPHP0X7YEYCJXGWAG6UG9ZU6NQ'
          '-PQ1-RK1Q0DJS3VVDXWQQTLQ8022QGXSX7ML9PHZ6EDSF6AKEWQG758JPS2EV';
      final state = ReceiveState(
        type: ReceiveType.bitcoin,
        wallet: ReceiveWallet(
          id: 'w',
          network: BitcoinNetwork.testnet,
          scriptType: ScriptType.bip84,
          signsLocally: true,
          signerDevice: null,
          balanceSat: BigInt.from(100000),
          confirmedBalanceSat: BigInt.from(100000),
        ),
        bitcoinAddress: WalletAddress(
          walletId: 'w',
          index: 0,
          address: address,
          createdAt: DateTime.utc(2026),
          updatedAt: DateTime.utc(2026),
        ),
        payjoinAttemptSettled: true,
        payjoin: PayjoinReceiverSession(
          status: PayjoinStatus.started,
          id: 'pj',
          network: BitcoinNetwork.testnet,
          walletId: 'w',
          payjoinUri: Uri(
            scheme: 'bitcoin',
            path: address,
            queryParameters: {'pjos': '0', 'pj': endpoint},
          ).toString(),
          createdAt: DateTime.utc(2026),
          expiresAt: DateTime.utc(2027),
          hasOriginalTransaction: false,
          hasProposal: false,
        ),
      );
      final uri = Uri.parse(state.copyWith(confirmedAmountSat: 25000).qrData);
      expect(uri.queryParameters['amount'], '0.00025');
      expect(uri.queryParameters['pjos'], '0');
      expect(uri.queryParameters['pj'], endpoint);
      expect(
        uri.hasFragment,
        isFalse,
        reason: 'the fragment belongs inside pj=',
      );
    },
  );

  test(
    'lightning settlement is the claim transaction in the receive wallet',
    () {
      LnReceiveSwap swap(String? receiveTxid) => Swap.lnReceive(
        id: 'swap',
        keyIndex: 0,
        type: SwapType.lightningToLiquid,
        status: SwapStatus.completed,
        network: LiquidNetwork.testnet,
        creationTime: DateTime.utc(2026),
        receiveWalletId: 'wallet',
        invoice: 'invoice',
        receiveTxid: receiveTxid,
      ) as LnReceiveSwap;
      ReceiveState state(String? receiveTxid) => ReceiveState(
        type: ReceiveType.lightning,
        lightningSwap: swap(receiveTxid),
      );
      expect(state(null).settlement, isNull);
      expect(state('').settlement, isNull);
      expect(state('claim').settlement, (walletId: 'wallet', txId: 'claim'));
      expect(state('claim').settlementConfirmed, isFalse);
    },
  );

  test('completed payjoin without a txid never borrows the address tx', () {
    WalletTransaction tx() => WalletTransaction(
      walletId: 'w',
      network: BitcoinNetwork.mainnet,
      direction: WalletTransactionDirection.incoming,
      status: WalletTransactionStatus.confirmed,
      txId: 'unrelated',
      amountSat: 1,
      feeSat: 0,
      vsize: 1,
      inputs: const [],
      outputs: const [],
      isRbf: false,
    );
    for (final status in [PayjoinStatus.completed, PayjoinStatus.aborted]) {
      final state = ReceiveState(
        type: ReceiveType.bitcoin,
        payjoin: PayjoinReceiverSession(
          status: status,
          id: 'pj',
          network: BitcoinNetwork.mainnet,
          walletId: 'w',
          payjoinUri: 'bitcoin:x',
          createdAt: DateTime(2026),
          expiresAt: DateTime(2027),
          hasOriginalTransaction: true,
          hasProposal: true,
        ),
        tx: tx(),
        settlementTx: tx(),
      );
      expect(state.settlement, isNull);
      expect(state.settlementConfirmed, isFalse);
    }
  });

  test('direct payment is not routed away on a failed swap status', () {
    ReceiveState state({required bool direct}) => ReceiveState(
      type: ReceiveType.lightning,
      lightningSwap: Swap.lnReceive(
        id: 'swap',
        keyIndex: 0,
        type: SwapType.lightningToLiquid,
        status: SwapStatus.failed,
        network: LiquidNetwork.testnet,
        creationTime: DateTime.utc(2026),
        receiveWalletId: 'wallet',
        invoice: 'invoice',
        wasDirectPayment: direct,
      ) as LnReceiveSwap,
    );
    expect(state(direct: true).hasTerminalLightningSwapFailure, isFalse);
    expect(state(direct: false).hasTerminalLightningSwapFailure, isTrue);
  });
}
