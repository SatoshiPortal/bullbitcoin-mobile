import 'package:primitives/primitives.dart'
    show LiquidNetwork, NetworkPersistenceCode;
import 'package:swaps/swaps.dart';
import 'package:rust_bindings/boltz.dart' as boltz;
import 'package:flutter_test/flutter_test.dart';

void main() {
  const mapper = SwapStatusMapper();
  final now = DateTime(2026, 6, 12, 12);
  final fresh = now.subtract(const Duration(hours: 1)).millisecondsSinceEpoch;
  final ancient = now.subtract(const Duration(days: 20)).millisecondsSinceEpoch;

  LnReceiveSwapModel lnReceive({
    String status = 'pending',
    String type = 'lightningToLiquid',
    String? receiveTxid,
    bool wasDirectPayment = false,
    bool preimageSent = false,
    int? creationTime,
  }) => LnReceiveSwapModel(
    id: 'rcv123456789',
    type: type,
    status: status,
    network: LiquidNetwork.mainnet.persistenceCode,
    keyIndex: 0,
    creationTime: creationTime ?? fresh,
    receiveWalletId: 'w1',
    invoice: 'lnbc1...',
    receiveTxid: receiveTxid,
    wasDirectPayment: wasDirectPayment,
    preimageSent: preimageSent,
  );

  LnSendSwapModel lnSend({
    String status = 'pending',
    String type = 'liquidToLightning',
    String? sendTxid,
    String? refundTxid,
    String? preimage,
    int? creationTime,
  }) => LnSendSwapModel(
    id: 'snd123456789',
    type: type,
    status: status,
    network: LiquidNetwork.mainnet.persistenceCode,
    keyIndex: 0,
    creationTime: creationTime ?? fresh,
    sendWalletId: 'w1',
    invoice: 'lnbc1...',
    paymentAddress: 'lq1...',
    paymentAmount: 10000,
    sendTxid: sendTxid,
    refundTxid: refundTxid,
    preimage: preimage,
  );

  ChainSwapModel chain({
    String status = 'pending',
    String type = 'liquidToBitcoin',
    String? sendTxid,
    String? receiveTxid,
    String? refundTxid,
    bool preimageSent = false,
  }) => ChainSwapModel(
    id: 'chn123456789',
    type: type,
    status: status,
    network: LiquidNetwork.mainnet.persistenceCode,
    keyIndex: 0,
    creationTime: fresh,
    sendWalletId: 'w1',
    paymentAddress: 'lq1...',
    paymentAmount: 100000,
    sendTxid: sendTxid,
    receiveTxid: receiveTxid,
    refundTxid: refundTxid,
    preimageSent: preimageSent,
  );

  SwapStatusMapping map(
    SwapModel swap,
    boltz.SwapStatus status, {
    String? txid,
    ZeroConfPolicy zeroConf = const ZeroConfPolicy(),
  }) => mapper.map(
    swap: swap,
    boltzStatus: status,
    transactionId: txid,
    now: now,
    zeroConf: zeroConf,
  );

  String statusOf(SwapStatusMapping m) => (m as SwapUpdated).swap.status;

  group('reverse swap (LnReceive) lifecycle', () {
    test('liquid lockup in mempool becomes claimable (0-conf)', () {
      final result = map(lnReceive(), boltz.SwapStatus.txnMempool);
      expect(statusOf(result), 'claimable');
    });

    test('bitcoin lockup in mempool only becomes paid', () {
      final result = map(
        lnReceive(type: 'lightningToBitcoin'),
        boltz.SwapStatus.txnMempool,
      );
      expect(statusOf(result), 'paid');
    });

    test('a bitcoin lockup in mempool is claimable once the user accepts '
        'zero-conf on bitcoin', () {
      final result = map(
        lnReceive(type: 'lightningToBitcoin'),
        boltz.SwapStatus.txnMempool,
        zeroConf: const ZeroConfPolicy(bitcoin: true),
      );
      expect(statusOf(result), 'claimable');
    });

    test('a liquid lockup in mempool only becomes paid once the user '
        'refuses zero-conf on liquid', () {
      final result = map(
        lnReceive(),
        boltz.SwapStatus.txnMempool,
        zeroConf: const ZeroConfPolicy(liquid: false),
      );
      expect(statusOf(result), 'paid');
    });

    test('a confirmed lockup is claimable whatever the zero-conf choice', () {
      final result = map(
        lnReceive(type: 'lightningToBitcoin'),
        boltz.SwapStatus.txnConfirmed,
        zeroConf: ZeroConfPolicy.none,
      );
      expect(statusOf(result), 'claimable');
    });

    test('bitcoin lockup confirmed becomes claimable', () {
      final result = map(
        lnReceive(type: 'lightningToBitcoin', status: 'paid'),
        boltz.SwapStatus.txnConfirmed,
      );
      expect(statusOf(result), 'claimable');
    });

    test('invoice settled without claim txid stays claimable and marks the '
        'preimage as out', () {
      final result = map(
        lnReceive(status: 'claimable'),
        boltz.SwapStatus.invoiceSettled,
      );
      final updated = (result as SwapUpdated).swap as LnReceiveSwapModel;
      expect(updated.status, 'claimable');
      expect(updated.preimageSent, isTrue);
    });

    for (final status in [
      boltz.SwapStatus.swapExpired,
      boltz.SwapStatus.invoiceExpired,
      boltz.SwapStatus.txnRefunded,
      boltz.SwapStatus.txnFailed,
      boltz.SwapStatus.txnLockupFailed,
    ]) {
      test('a swap whose preimage may be out keeps its claim on '
          '${status.name}', () {
        final result = map(
          lnReceive(status: 'claimable', preimageSent: true),
          status,
        );
        expect(result, isA<SwapUnchanged>());
      });
    }

    test('an unmarked swap still expires', () {
      final result = map(
        lnReceive(status: 'claimable'),
        boltz.SwapStatus.swapExpired,
      );
      expect(statusOf(result), 'expired');
    });

    test('a marked swap with its claim recorded is no longer held', () {
      final result = map(
        lnReceive(status: 'claimable', preimageSent: true, receiveTxid: 'tx1'),
        boltz.SwapStatus.invoiceSettled,
      );
      expect(statusOf(result), 'completed');
    });

    test('an expired swap whose invoice Boltz then settled is claimable '
        'again', () {
      final result = map(
        lnReceive(status: 'expired'),
        boltz.SwapStatus.invoiceSettled,
      );
      final updated = (result as SwapUpdated).swap as LnReceiveSwapModel;
      expect(updated.status, 'claimable');
      expect(updated.preimageSent, isTrue);
    });

    test('invoice settled with claim txid completes', () {
      final result = map(
        lnReceive(status: 'claimable', receiveTxid: 'tx1'),
        boltz.SwapStatus.invoiceSettled,
      );
      expect(statusOf(result), 'completed');
    });

    test('boltz refunding itself fails the reverse swap', () {
      final result = map(
        lnReceive(status: 'paid'),
        boltz.SwapStatus.txnRefunded,
      );
      expect(statusOf(result), 'failed');
    });

    test('boltz lockup failure fails the swap (no user funds at risk)', () {
      final result = map(lnReceive(), boltz.SwapStatus.txnFailed);
      expect(statusOf(result), 'failed');
    });
  });

  group('MRH direct payments', () {
    test('transaction.direct with txid holds at paid with the candidate', () {
      final result = map(
        lnReceive(),
        boltz.SwapStatus.txnDirect,
        txid: 'direct-tx',
      );
      final updated = (result as SwapUpdated).swap as LnReceiveSwapModel;
      expect(updated.status, 'paid');
      expect(updated.receiveTxid, 'direct-tx');
      expect(updated.wasDirectPayment, isTrue);
    });

    test('transaction.direct without txid holds at paid, never completed', () {
      final result = map(lnReceive(), boltz.SwapStatus.txnDirect);
      final updated = (result as SwapUpdated).swap as LnReceiveSwapModel;
      expect(updated.status, 'paid');
      expect(updated.wasDirectPayment, isTrue);
      expect(updated.receiveTxid, isNull);
    });

    test('direct payment held at paid is immune to the trailing expiry', () {
      // Boltz ends the MRH lifecycle with swap.expired — the user was paid
      // on-chain, so expiry must not relabel the swap.
      final result = map(
        lnReceive(status: 'paid', wasDirectPayment: true),
        boltz.SwapStatus.swapExpired,
      );
      expect(result, isA<SwapUnchanged>());
    });

    test('completed direct payment is immune to the trailing expiry', () {
      final result = map(
        lnReceive(
          status: 'completed',
          receiveTxid: 'direct-tx',
          wasDirectPayment: true,
        ),
        boltz.SwapStatus.swapExpired,
      );
      expect(result, isA<SwapUnchanged>());
    });

    test('completed direct payment can not be reopened to claimable', () {
      final result = map(
        lnReceive(status: 'completed', wasDirectPayment: true),
        boltz.SwapStatus.invoiceSettled,
      );
      expect(result, isNot(isA<SwapUpdated>()));
    });
  });

  group('submarine swap (LnSend) lifecycle', () {
    test('invoice.paid is persisted as paid with completion time', () {
      final swap = lnSend(status: 'paid', sendTxid: 'lockup-tx');
      final result = map(swap, boltz.SwapStatus.invoicePaid);
      final updated = (result as SwapUpdated).swap as LnSendSwapModel;
      expect(updated.status, 'paid');
      expect(updated.completionTime, isNotNull);
    });

    test('claim pending asks for coop close', () {
      final result = map(
        lnSend(status: 'paid', sendTxid: 'tx'),
        boltz.SwapStatus.txnClaimPending,
      );
      expect(statusOf(result), 'canCoop');
    });

    test('transaction claimed completes a send with its proven preimage', () {
      final result = map(
        lnSend(status: 'canCoop', sendTxid: 'tx', preimage: 'proof'),
        boltz.SwapStatus.txnClaimed,
      );
      expect(statusOf(result), 'completed');
    });

    test('transaction claimed without a preimage does not complete', () {
      expect(
        map(
          lnSend(status: 'paid', sendTxid: 'tx'),
          boltz.SwapStatus.txnClaimed,
        ),
        isA<SwapUnchanged>(),
      );
      expect(
        map(
          lnSend(status: 'canCoop', sendTxid: 'tx'),
          boltz.SwapStatus.txnClaimed,
        ),
        isA<SwapUnchanged>(),
      );
    });

    test('failed invoice with locked funds becomes refundable', () {
      final result = map(
        lnSend(status: 'paid', sendTxid: 'tx'),
        boltz.SwapStatus.invoiceFailedToPay,
      );
      expect(statusOf(result), 'refundable');
    });

    test('failed invoice already refunded becomes refunded', () {
      final result = map(
        lnSend(status: 'refundable', sendTxid: 'tx', refundTxid: 'rtx'),
        boltz.SwapStatus.invoiceFailedToPay,
      );
      expect(statusOf(result), 'refunded');
    });

    test('failed invoice without lockup fails outright', () {
      final result = map(lnSend(), boltz.SwapStatus.invoiceFailedToPay);
      expect(statusOf(result), 'failed');
    });

    test('expiry with locked funds becomes refundable, not expired', () {
      final result = map(
        lnSend(status: 'paid', sendTxid: 'tx'),
        boltz.SwapStatus.swapExpired,
      );
      expect(statusOf(result), 'refundable');
    });

    test('expiry without funds becomes expired', () {
      final result = map(lnSend(), boltz.SwapStatus.swapExpired);
      expect(statusOf(result), 'expired');
    });
  });

  group('chain swap lifecycle', () {
    for (final status in [
      boltz.SwapStatus.swapExpired,
      boltz.SwapStatus.txnRefunded,
      boltz.SwapStatus.txnFailed,
      boltz.SwapStatus.txnLockupFailed,
    ]) {
      test('a chain swap whose preimage may be out keeps its claim on '
          '${status.name}', () {
        final result = map(
          chain(status: 'claimable', sendTxid: 'tx', preimageSent: true),
          status,
        );
        expect(result, isA<SwapUnchanged>());
      });
    }

    test('an unmarked chain swap with funds locked still becomes '
        'refundable', () {
      final result = map(
        chain(status: 'claimable', sendTxid: 'tx'),
        boltz.SwapStatus.swapExpired,
      );
      expect(statusOf(result), 'refundable');
    });

    test('a marked chain swap already refunded is no longer held', () {
      final result = map(
        chain(
          status: 'refundable',
          sendTxid: 'tx',
          refundTxid: 'refund',
          preimageSent: true,
        ),
        boltz.SwapStatus.swapExpired,
      );
      expect(statusOf(result), 'refunded');
    });

    test('Boltz claiming our lockup marks the preimage as out', () {
      final result = map(
        chain(status: 'refundable', sendTxid: 'tx'),
        boltz.SwapStatus.txnClaimed,
      );
      final updated = (result as SwapUpdated).swap as ChainSwapModel;
      expect(updated.status, 'claimable');
      expect(updated.preimageSent, isTrue);
    });

    test('server lockup mempool is claimable when receiving liquid', () {
      final result = map(
        chain(type: 'bitcoinToLiquid', status: 'paid', sendTxid: 'tx'),
        boltz.SwapStatus.txnServerMempool,
      );
      expect(statusOf(result), 'claimable');
    });

    test('server lockup mempool is only paid when receiving bitcoin', () {
      final result = map(
        chain(status: 'paid', sendTxid: 'tx'),
        boltz.SwapStatus.txnServerMempool,
      );
      final updated = (result as SwapUpdated).swap as ChainSwapModel;
      expect(updated.status, 'paid');
      expect(updated.serverLockupSeen, isTrue);
      expect(updated.sendTxid, 'tx');
      expect(updated.receiveTxid, isNull);
    });

    test('a bitcoin server lockup in mempool is claimable once the user '
        'accepts zero-conf on bitcoin', () {
      final result = map(
        chain(status: 'paid', sendTxid: 'tx'),
        boltz.SwapStatus.txnServerMempool,
        zeroConf: const ZeroConfPolicy(bitcoin: true),
      );
      expect(statusOf(result), 'claimable');
    });

    test('a liquid server lockup in mempool stays paid once the user '
        'refuses zero-conf on liquid', () {
      final result = map(
        chain(type: 'bitcoinToLiquid', status: 'paid', sendTxid: 'tx'),
        boltz.SwapStatus.txnServerMempool,
        zeroConf: const ZeroConfPolicy(liquid: false),
      );
      final updated = (result as SwapUpdated).swap as ChainSwapModel;
      expect(updated.status, 'paid');
      expect(updated.serverLockupSeen, isTrue);
      expect(updated.sendTxid, 'tx');
      expect(updated.receiveTxid, isNull);
    });

    test('server lockup confirmed is claimable when receiving bitcoin', () {
      final result = map(
        chain(status: 'paid', sendTxid: 'tx'),
        boltz.SwapStatus.txnServerConfirmed,
      );
      expect(statusOf(result), 'claimable');
    });

    test('lockup failed with funds becomes refundable', () {
      final result = map(
        chain(status: 'paid', sendTxid: 'tx'),
        boltz.SwapStatus.txnLockupFailed,
      );
      expect(statusOf(result), 'refundable');
    });

    test('boltz claimed but no local claim txid reopens claimable', () {
      final result = map(
        chain(status: 'paid', sendTxid: 'tx'),
        boltz.SwapStatus.txnClaimed,
      );
      expect(statusOf(result), 'claimable');
    });

    // claimable and refundable are both action states (rank 2): a chain swap
    // reopened to claimable can still self-correct to refundable when Boltz
    // reports the lockup failed, so the refund path is never blocked.
    test('claimable chain swap reroutes to refundable on lockup failure', () {
      final result = map(
        chain(status: 'claimable', sendTxid: 'tx'),
        boltz.SwapStatus.txnLockupFailed,
      );
      expect(statusOf(result), 'refundable');
    });
  });

  group('stranded funds recovery', () {
    test('locally expired swap with locked funds can become refundable', () {
      final result = map(
        lnSend(status: 'expired', sendTxid: 'tx'),
        boltz.SwapStatus.txnLockupFailed,
      );
      expect(statusOf(result), 'refundable');
    });

    test('locally failed chain swap with locked funds can refund', () {
      final result = map(
        chain(status: 'failed', sendTxid: 'tx'),
        boltz.SwapStatus.swapExpired,
      );
      expect(statusOf(result), 'refundable');
    });
  });

  group('monotonicity', () {
    test('completed send swap ignores late lockup events', () {
      final result = map(
        lnSend(status: 'completed', sendTxid: 'tx'),
        boltz.SwapStatus.txnMempool,
      );
      expect(result, isA<SwapUnchanged>());
    });

    test('refunded swap ignores everything', () {
      final result = map(
        lnSend(status: 'refunded', sendTxid: 'tx', refundTxid: 'rtx'),
        boltz.SwapStatus.txnMempool,
      );
      expect(result, isA<SwapUnchanged>());
    });

    test('claimable does not regress to paid on replayed mempool event', () {
      final result = map(
        lnReceive(status: 'claimable', type: 'lightningToBitcoin'),
        boltz.SwapStatus.txnMempool,
      );
      expect(result, isA<SwapUnchanged>());
    });

    test('completed LnReceive without claim txid reopens to claimable', () {
      final result = map(
        lnReceive(status: 'completed'),
        boltz.SwapStatus.invoiceSettled,
      );
      expect(statusOf(result), 'claimable');
    });

    test('completed chain swap without claim txid reopens to claimable', () {
      final result = map(
        chain(status: 'completed', sendTxid: 'tx'),
        boltz.SwapStatus.txnClaimed,
      );
      expect(statusOf(result), 'claimable');
    });

    test('completed chain swap with claim txid is not reopened', () {
      final result = map(
        chain(status: 'completed', sendTxid: 'tx', receiveTxid: 'rtx'),
        boltz.SwapStatus.txnClaimed,
      );
      expect(statusOf(result), 'completed');
    });

    // A completed submarine swap means Boltz claimed the user's lockup — the
    // success outcome. There is no user claim txid to be "missing", and a
    // successful submarine swap never has a refundTxid, so completed must stay
    // terminal: it must never be reopened to refundable.
    test('completed submarine swap is never reopened to refundable', () {
      final result = map(
        lnSend(status: 'completed', sendTxid: 'tx'),
        boltz.SwapStatus.invoiceFailedToPay,
      );
      expect(result, isA<SwapUnchanged>());
    });
  });

  group('expired pending retention', () {
    test('old pending swap without a recorded payin keeps recovery data', () {
      final result = map(
        lnSend(creationTime: ancient),
        boltz.SwapStatus.swapExpired,
      );
      expect(result, isA<SwapUpdated>());
      expect(statusOf(result), 'expired');
    });

    test('old pending swap WITH locked funds is never deleted', () {
      final result = map(
        lnSend(creationTime: ancient, sendTxid: 'tx'),
        boltz.SwapStatus.swapExpired,
      );
      expect(result, isA<SwapUpdated>());
      expect(statusOf(result), 'refundable');
    });

    test('old pending swap is not deleted on non-expiry events', () {
      final result = map(
        lnSend(creationTime: ancient),
        boltz.SwapStatus.txnMempool,
      );
      expect(result, isA<SwapUpdated>());
      expect(statusOf(result), 'paid');
    });

    test('young pending swap is not deleted on expiry', () {
      final result = map(lnSend(), boltz.SwapStatus.swapExpired);
      expect(statusOf(result), 'expired');
    });
  });

  group('no-op events', () {
    test('swap.created and invoice.set change nothing', () {
      expect(map(lnSend(), boltz.SwapStatus.swapCreated), isA<SwapUnchanged>());
      expect(map(lnSend(), boltz.SwapStatus.invoiceSet), isA<SwapUnchanged>());
    });
  });

  group('a websocket error is not a swap status', () {
    test('a claimable receive stays claimable', () {
      expect(
        map(lnReceive(status: 'claimable'), boltz.SwapStatus.swapError),
        isA<SwapUnchanged>(),
      );
    });

    test('a paid chain swap stays paid', () {
      expect(
        map(
          chain(status: 'paid', sendTxid: 'lockup'),
          boltz.SwapStatus.swapError,
        ),
        isA<SwapUnchanged>(),
      );
    });
  });
}
