import 'package:bull_payjoin/bull_payjoin.dart';
import 'package:exchange/exchange.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart'
    show BitcoinNetwork, LiquidNetwork, Network, Sats;
import 'package:swaps/order_swaps.dart';
import 'package:swaps/swaps.dart';
import 'package:transactions/testing.dart';

Network _routeNetwork(OrderSwapNetwork inNetwork, OrderSwapNetwork outNetwork) {
  final onChain = inNetwork == OrderSwapNetwork.lightning
      ? outNetwork
      : inNetwork;
  return onChain == OrderSwapNetwork.liquid
      ? LiquidNetwork.testnet
      : BitcoinNetwork.testnet;
}

void main() {
  final order = Order.buy(
    orderId: 'buy',
    orderType: OrderType.buy,
    message: OrderMessage(code: '', message: ''),
    orderNumber: 1,
    payinAmount: 100,
    payinCurrency: 'CAD',
    payoutAmount: .001,
    payoutCurrency: 'BTC',
    payinMethod: OrderPaymentMethod.cadBalance,
    payoutMethod: OrderPaymentMethod.bitcoin,
    orderStatus: OrderStatus.completed,
    payinStatus: OrderPayinStatus.completed,
    payoutStatus: OrderPayoutStatus.completed,
    createdAt: DateTime.utc(2026),
    environment: ExchangeEnvironment.testnet,
  );
  for (final (filter, direction) in [
    (TransactionsFilter.receive, WalletTransactionDirection.incoming),
    (TransactionsFilter.send, WalletTransactionDirection.outgoing),
  ]) {
    test(
      '${filter.name} keeps wallet payments but excludes exchange orders',
      () {
        final wallet = Transaction(
          walletTransaction: WalletTransaction(
            walletId: 'wallet-1',
            network: BitcoinNetwork.mainnet,
            direction: direction,
            status: WalletTransactionStatus.confirmed,
            txId: 'wallet-payment',
            amountSat: 1000,
            feeSat: 100,
            vsize: 150,
            inputs: const [],
            outputs: const [],
            isRbf: false,
          ),
        );
        final exchange = Transaction(
          order: order,
          walletTransaction: direction == WalletTransactionDirection.outgoing
              ? wallet.walletTransaction?.copyWith(txId: 'order-payment')
              : null,
        );
        expect(
          _filteredRows([wallet, exchange], filter: TransactionsFilter.all),
          [wallet, exchange],
        );
        expect(_filteredRows([wallet, exchange], filter: filter), [wallet]);
      },
    );
  }

  group('Swap filter', () {
    final timestamp = DateTime.utc(2026);

    for (final (network, send, receive) in <(Network, SwapType, SwapType)>[
      (
        BitcoinNetwork.mainnet,
        SwapType.bitcoinToLightning,
        SwapType.lightningToBitcoin,
      ),
      (
        LiquidNetwork.mainnet,
        SwapType.liquidToLightning,
        SwapType.lightningToLiquid,
      ),
    ]) {
      for (final swap in [
        Swap.lnSend(
          id: 'send',
          keyIndex: 0,
          type: send,
          status: SwapStatus.completed,
          network: network,
          creationTime: timestamp,
          sendWalletId: 'wallet-1',
          invoice: 'test-invoice',
          paymentAddress: 'test-address',
          paymentAmount: 1000,
          sendTxid: 'lockup',
        ),
        Swap.lnReceive(
          id: 'receive',
          keyIndex: 1,
          type: receive,
          status: SwapStatus.completed,
          network: network,
          creationTime: timestamp,
          receiveWalletId: 'wallet-1',
          invoice: 'test-invoice',
          receiveTxid: 'claim',
        ),
      ]) {
        test('includes completed ${swap.type.name}', () {
          final tx = Transaction(swap: swap);
          expect(_filteredRows([tx]), [tx]);
          final sending = swap.type == send;
          expect(
            _filteredRows([tx], filter: TransactionsFilter.send),
            sending ? [tx] : isEmpty,
          );
          expect(
            _filteredRows([tx], filter: TransactionsFilter.receive),
            sending ? isEmpty : [tx],
          );
        });
      }
    }

    test('includes a completed Exchange swap to Lightning', () {
      final tx = Transaction(
        orderSwap: _orderSwap(
          status: OrderSwapLocalStatus.completed,
          outNetwork: OrderSwapNetwork.lightning,
        ),
      );
      expect(_filteredRows([tx]), [tx]);
    });

    test('includes a completed Exchange swap from Lightning', () {
      final tx = Transaction(
        orderSwap: _orderSwap(
          status: OrderSwapLocalStatus.completed,
          inNetwork: OrderSwapNetwork.lightning,
        ),
      );
      expect(_filteredRows([tx]), [tx]);
    });

    test('includes a Lightning swap joined to its wallet transaction', () {
      final tx = Transaction(
        walletTransaction: const WalletTransaction(
          walletId: 'wallet-1',
          network: BitcoinNetwork.mainnet,
          direction: WalletTransactionDirection.outgoing,
          status: WalletTransactionStatus.confirmed,
          txId: 'lockup',
          amountSat: 1000,
          feeSat: 100,
          vsize: 150,
          inputs: [],
          outputs: [],
          isRbf: false,
        ),
        swap: Swap.lnSend(
          id: 'joined',
          keyIndex: 0,
          type: SwapType.bitcoinToLightning,
          status: SwapStatus.completed,
          network: BitcoinNetwork.mainnet,
          creationTime: timestamp,
          sendWalletId: 'wallet-1',
          invoice: 'test-invoice',
          paymentAddress: 'test-address',
          paymentAmount: 1000,
          sendTxid: 'lockup',
        ),
      );
      expect(_filteredRows([tx]), [tx]);
    });

    test('keeps internal chain swaps, not transfers, orders or Payjoins', () {
      final chain = Swap.chain(
        id: 'internal',
        keyIndex: 0,
        type: SwapType.bitcoinToLiquid,
        status: SwapStatus.completed,
        network: BitcoinNetwork.mainnet,
        creationTime: timestamp,
        sendWalletId: 'wallet-1',
        receiveWalletId: 'wallet-2',
        paymentAddress: 'test-address',
        paymentAmount: 1000,
        sendTxid: 'lockup',
        receiveTxid: 'claim',
      );
      final internal = Transaction(swap: chain);
      for (final direction in [
        TransactionsFilter.send,
        TransactionsFilter.receive,
      ]) {
        expect(_filteredRows([internal], filter: direction), isEmpty);
      }
      final payjoin = PayjoinSenderSession(
        status: PayjoinStatus.completed,
        uri: 'bitcoin:test-address?pj=https://example.com',
        network: BitcoinNetwork.mainnet,
        walletId: 'wallet-1',
        originalTransactionId: 'original',
        amount: Sats.fromInt(1000),
        createdAt: timestamp,
        expiresAt: timestamp.add(const Duration(minutes: 5)),
        transactionId: 'proposal',
      );
      expect(
        _filteredRows([
          internal,
          const Transaction(
            walletTransaction: WalletTransaction(
              walletId: 'wallet-1',
              network: BitcoinNetwork.mainnet,
              direction: WalletTransactionDirection.outgoing,
              status: WalletTransactionStatus.confirmed,
              txId: 'transfer',
              amountSat: 1000,
              feeSat: 100,
              vsize: 150,
              inputs: [],
              outputs: [],
              isRbf: false,
              isToSelf: true,
            ),
          ),
          Transaction(
            order: Order.buy(
              orderId: 'buy',
              orderType: OrderType.buy,
              message: OrderMessage(code: '', message: ''),
              orderNumber: 1,
              payinAmount: 100,
              payinCurrency: 'CAD',
              payoutAmount: 0.001,
              payoutCurrency: 'BTC',
              payinMethod: OrderPaymentMethod.cadBalance,
              payoutMethod: OrderPaymentMethod.bitcoin,
              orderStatus: OrderStatus.completed,
              payinStatus: OrderPayinStatus.completed,
              payoutStatus: OrderPayoutStatus.completed,
              createdAt: timestamp,
              environment: ExchangeEnvironment.mainnet,
            ),
          ),
          Transaction(payjoin: payjoin),
          Transaction(swap: chain, payjoin: payjoin),
        ]),
        [internal],
      );
    });

    for (final status in [
      OrderSwapLocalStatus.failed,
      OrderSwapLocalStatus.expired,
    ]) {
      test('excludes an unfunded ${status.name} Exchange Lightning swap', () {
        final tx = Transaction(
          orderSwap: _orderSwap(
            status: status,
            outNetwork: OrderSwapNetwork.lightning,
            funded: false,
          ),
        );
        expect(_filteredRows([tx]), isEmpty);
      });
    }
    for (final status in [SwapStatus.failed, SwapStatus.expired]) {
      test(
        'excludes a ${status.name} Boltz Lightning swap without movement',
        () {
          final tx = Transaction(
            swap: Swap.lnSend(
              id: 'unfunded-lightning',
              keyIndex: 0,
              type: SwapType.bitcoinToLightning,
              status: status,
              network: BitcoinNetwork.mainnet,
              creationTime: timestamp,
              sendWalletId: 'wallet-1',
              invoice: 'test-invoice',
              paymentAddress: 'test-address',
              paymentAmount: 1000,
            ),
          );
          expect(_filteredRows([tx]), isEmpty);
        },
      );
    }
  });

  for (final status in [SwapStatus.failed, SwapStatus.expired]) {
    for (final evidence in ['none', 'send', 'receive', 'refund']) {
      test('legacy ${status.name} history with $evidence evidence', () {
        final swap = Swap.chain(
          id: 'legacy',
          keyIndex: 0,
          type: SwapType.bitcoinToLiquid,
          status: status,
          network: BitcoinNetwork.mainnet,
          creationTime: DateTime.utc(2026),
          sendWalletId: 'wallet-1',
          paymentAddress: 'test-only-address',
          paymentAmount: 1000,
          sendTxid: evidence == 'send' ? 'send-tx' : null,
          receiveTxid: evidence == 'receive' ? 'receive-tx' : null,
          refundTxid: evidence == 'refund' ? 'refund-tx' : null,
        );
        final transaction = Transaction(swap: swap);
        final history =
            TransactionsState(transactions: [transaction])
                .filteredTransactionsByDay
                ?.values
                .expand((items) => items)
                .toList() ??
            [];
        expect(history, evidence == 'none' ? isEmpty : [transaction]);
        expect(
          _filteredRows([transaction]),
          evidence == 'none' ? isEmpty : [transaction],
        );
      });
    }
  }

  group('unfunded Boltz swaps', () {
    Swap chain({String? sendTxid, String? pendingLockupTx}) => Swap.chain(
      id: 'chain',
      keyIndex: 0,
      type: SwapType.bitcoinToLiquid,
      status: SwapStatus.pending,
      network: BitcoinNetwork.mainnet,
      creationTime: DateTime.utc(2026),
      sendWalletId: 'wallet-1',
      paymentAddress: 'test-only-address',
      paymentAmount: 1000,
      sendTxid: sendTxid,
      pendingLockupTx: pendingLockupTx,
      receiveWalletId: 'wallet-2',
    );

    final unpaidInvoice = Swap.lnReceive(
      id: 'receive',
      keyIndex: 1,
      type: SwapType.lightningToLiquid,
      status: SwapStatus.pending,
      network: LiquidNetwork.mainnet,
      creationTime: DateTime.utc(2026),
      receiveWalletId: 'wallet-2',
      invoice: '',
    );

    final unsentSubmarine = Swap.lnSend(
      id: 'send',
      keyIndex: 2,
      type: SwapType.liquidToLightning,
      status: SwapStatus.pending,
      network: LiquidNetwork.mainnet,
      creationTime: DateTime.utc(2026),
      sendWalletId: 'wallet-2',
      invoice: '',
      paymentAddress: 'test-only-address',
      paymentAmount: 1000,
    );

    List<Transaction> listed(TransactionsState state) =>
        state.filteredTransactionsByDay?.values
            .expand((items) => items)
            .toList() ??
        [];

    for (final (name, swap) in [
      ('a chain swap we never locked up for', chain()),
      ('a submarine swap we never locked up for', unsentSubmarine),
      ('an invoice nobody has paid', unpaidInvoice),
    ]) {
      test('$name is not shown as in progress', () {
        final transaction = Transaction(swap: swap);
        final state = TransactionsState(transactions: [transaction]);

        expect(transaction.isUnfundedSwap, isTrue);
        expect(state.ongoingSwaps, isEmpty);
        expect(listed(state), isEmpty);
        expect(state.walletHistoryByDay, isEmpty);
      });
    }

    for (final (name, swap) in [
      ('a broadcast lockup', chain(sendTxid: 'lockup-tx')),
      ('a signed lockup awaiting broadcast', chain(pendingLockupTx: 'hex')),
      ('a paid invoice', unpaidInvoice.copyWith(status: SwapStatus.paid)),
    ]) {
      test('$name stays in progress', () {
        final transaction = Transaction(swap: swap);
        final state = TransactionsState(transactions: [transaction]);

        expect(transaction.isUnfundedSwap, isFalse);
        expect(state.ongoingSwaps, [transaction]);
        expect(state.walletHistoryByDay, {
          _pendingDay: [transaction],
        });
      });
    }
  });

  test('shows an ongoing Exchange payin in the ongoing section', () {
    final transaction = Transaction(orderSwap: _orderSwap());
    for (final filters in [
      const <TransactionsFilter>{},
      const {TransactionsFilter.swap},
    ]) {
      final state = TransactionsState(
        transactions: [transaction],
        filters: filters,
      );
      expect(state.ongoingSwaps, [transaction]);
      expect(state.filteredTransactionsByDay, isEmpty);
      expect(state.walletHistoryByDay, {
        _pendingDay: [transaction],
      });
    }
  });

  test('keeps a completed swap under its date in the wallet history', () {
    final transaction = Transaction(
      orderSwap: _orderSwap(status: OrderSwapLocalStatus.completed),
    );
    final state = TransactionsState(transactions: [transaction]);

    expect(state.walletHistoryByDay, state.filteredTransactionsByDay);
    expect(state.walletHistoryByDay!.keys, isNot(contains(_pendingDay)));
  });

  test('shows a completed Exchange swap in the dated list', () {
    final transaction = Transaction(
      orderSwap: _orderSwap(status: OrderSwapLocalStatus.completed),
    );
    final state = TransactionsState(transactions: [transaction]);

    expect(state.ongoingSwaps, isEmpty);
    expect(state.filteredTransactionsByDay!.values.expand((items) => items), [
      transaction,
    ]);
  });

  test('filters an Exchange chain swap without requiring a legacy swap', () {
    final transaction = Transaction(
      orderSwap: _orderSwap(
        status: OrderSwapLocalStatus.completed,
        inNetwork: OrderSwapNetwork.liquid,
        outNetwork: OrderSwapNetwork.bitcoin,
      ),
    );
    final state = TransactionsState(
      transactions: [transaction],
      filters: const {TransactionsFilter.swap},
    );

    expect(state.filteredTransactionsByDay!.values.expand((items) => items), [
      transaction,
    ]);
  });

  test('keeps a funded expired Exchange swap visible', () {
    final transaction = Transaction(
      orderSwap: _orderSwap(status: OrderSwapLocalStatus.expired),
    );
    final state = TransactionsState(transactions: [transaction]);
    expect(state.filteredTransactionsByDay?.values.expand((items) => items), [
      transaction,
    ]);
  });

  test('keeps a funded failed Exchange swap visible', () {
    final transaction = Transaction(
      orderSwap: _orderSwap(status: OrderSwapLocalStatus.failed),
    );
    final state = TransactionsState(transactions: [transaction]);

    expect(state.ongoingSwaps, isEmpty);
    expect(state.filteredTransactionsByDay!.values.expand((items) => items), [
      transaction,
    ]);
  });
}

const _pendingDay = 8640000000000000;

Iterable<Transaction> _filteredRows(
  List<Transaction> transactions, {
  TransactionsFilter filter = TransactionsFilter.swap,
}) =>
    TransactionsState(
      transactions: transactions,
      filters: filter == TransactionsFilter.all ? const {} : {filter},
    ).filteredTransactionsByDay?.values.expand((items) => items) ??
    const [];

OrderSwapRecord _orderSwap({
  OrderSwapLocalStatus status = OrderSwapLocalStatus.payinBroadcast,
  OrderSwapNetwork inNetwork = OrderSwapNetwork.bitcoin,
  OrderSwapNetwork outNetwork = OrderSwapNetwork.liquid,
  bool funded = true,
}) {
  final createdAt = DateTime.utc(2026, 8, 6);
  return OrderSwapRecord(
    localId: 'local-1',
    purpose: switch ((inNetwork, outNetwork)) {
      (OrderSwapNetwork.lightning, _) => OrderSwapPurpose.receiveLightning,
      (_, OrderSwapNetwork.lightning) => OrderSwapPurpose.sendLightning,
      _ => OrderSwapPurpose.sendCrossChain,
    },
    network: _routeNetwork(inNetwork, outNetwork),
    inNetwork: inNetwork,
    outNetwork: outNetwork,
    isInAmountFixed: false,
    requestedAmountSat: BigInt.from(120000),
    sourceWalletId: inNetwork == OrderSwapNetwork.lightning ? null : 'wallet-1',
    destinationWalletId: inNetwork == OrderSwapNetwork.lightning
        ? 'wallet-1'
        : null,
    destination: 'destination',
    fallback: 'fallback',
    order: OrderSwap(
      orderId: 'order-1',
      orderNumber: 1,
      inNetwork: inNetwork,
      outNetwork: outNetwork,
      payinAmountSat: BigInt.from(120000),
      payoutAmountSat: BigInt.from(120000),
      payinCurrency: 'BTC',
      payoutCurrency: outNetwork == OrderSwapNetwork.liquid ? 'LBTC' : 'BTC',
      payinMethod: switch (inNetwork) {
        OrderSwapNetwork.bitcoin => 'Bitcoin On-Chain',
        OrderSwapNetwork.liquid => 'Liquid Network',
        OrderSwapNetwork.lightning => 'Lightning Network',
      },
      payoutMethod: switch (outNetwork) {
        OrderSwapNetwork.bitcoin => 'Bitcoin On-Chain',
        OrderSwapNetwork.liquid => 'Liquid Network',
        OrderSwapNetwork.lightning => 'Lightning Network',
      },
      orderType: 'Funding',
      orderStatus: 'In progress',
      payinStatus: 'In progress',
      payoutStatus: 'Not started',
      messageCode: 'PAYMENT_IN_PROGRESS',
      createdAt: createdAt,
      confirmationDeadline: createdAt.add(const Duration(minutes: 5)),
    ),
    localPayinTransactionId: funded ? 'payin-txid' : null,
    createdAt: createdAt,
    localStatus: status,
  );
}
