import 'package:primitives/primitives.dart';
import 'package:rust_bindings/boltz.dart' as boltz;
import 'package:swaps/src/data/models/swap_model.dart';
import 'package:swaps/src/domain/entities/zero_conf_policy.dart';
import 'package:swaps/src/data/swap_status_mapper.dart';
import 'package:swaps/src/domain/entities/swap.dart';
import 'package:swaps/src/data/models/swap_network.dart';
import 'package:test/test.dart';

void main() {
  const mapper = SwapStatusMapper();
  final now = DateTime(2026, 9, 9);

  LnSendSwapModel submarine({String? sendTxid, String status = 'pending'}) =>
      SwapModel.lnSend(
        id: 'sub-1',
        type: SwapType.liquidToLightning.name,
        status: status,
        network: swapNetworkForType(
          SwapType.liquidToLightning,
          NetworkEnv.mainnet,
        ).persistenceCode,
        keyIndex: 0,
        creationTime: DateTime(2026, 9).millisecondsSinceEpoch,
        sendWalletId: 'w-liquid',
        invoice: 'lnbc1',
        paymentAddress: 'lq1lockup',
        paymentAmount: 100000,
        sendTxid: sendTxid,
      ) as LnSendSwapModel;

  ChainSwapModel chain({String status = 'paid'}) => SwapModel.chain(
    id: 'chain-1',
    type: SwapType.liquidToBitcoin.name,
    status: status,
    network: swapNetworkForType(
      SwapType.liquidToBitcoin,
      NetworkEnv.mainnet,
    ).persistenceCode,
    keyIndex: 0,
    creationTime: DateTime(2026, 9).millisecondsSinceEpoch,
    sendWalletId: 'w-liquid',
    paymentAddress: 'lq1lockup',
    paymentAmount: 100000,
    sendTxid: 'our-lockup',
  ) as ChainSwapModel;

  for (final (event, claimable) in [
    (boltz.SwapStatus.txnServerMempool, false),
    (boltz.SwapStatus.txnServerConfirmed, true),
  ]) {
    test('$event on a Bitcoin claim without zero-conf records that Boltz '
        'has sent its side', () {
      expect(chain().serverLockupSeen, isFalse);
      final mapping = mapper.map(
        swap: chain(),
        boltzStatus: event,
        now: now,
        zeroConf: const ZeroConfPolicy(),
      );

      final updated = (mapping as SwapUpdated).swap as ChainSwapModel;
      expect(
        updated.status,
        claimable ? SwapStatus.claimable.name : SwapStatus.paid.name,
      );
      expect(updated.serverLockupSeen, isTrue);
    });
  }

  test('txnMempool records the Boltz-reported lockup txid when none is '
      'stored — the row must never read as "no funds moved"', () {
    final mapping = mapper.map(
      swap: submarine(),
      boltzStatus: boltz.SwapStatus.txnMempool,
      transactionId: 'boltz-saw-lockup',
      now: now,
      zeroConf: const ZeroConfPolicy(),
    );

    final updated = (mapping as SwapUpdated).swap as LnSendSwapModel;
    expect(updated.status, SwapStatus.paid.name);
    expect(updated.sendTxid, 'boltz-saw-lockup');
  });

  test('the app-recorded broadcast txid stays authoritative', () {
    final mapping = mapper.map(
      swap: submarine(sendTxid: 'app-recorded'),
      boltzStatus: boltz.SwapStatus.txnConfirmed,
      transactionId: 'boltz-saw-different',
      now: now,
      zeroConf: const ZeroConfPolicy(),
    );

    final updated = (mapping as SwapUpdated).swap as LnSendSwapModel;
    expect(updated.sendTxid, 'app-recorded');
  });

  test('a later failure event routes a lockup recorded only via events to '
      'refundable, not terminal', () {
    final withTxid = mapper.map(
      swap: submarine(),
      boltzStatus: boltz.SwapStatus.txnMempool,
      transactionId: 'boltz-saw-lockup',
      now: now,
      zeroConf: const ZeroConfPolicy(),
    );
    final paid = (withTxid as SwapUpdated).swap as LnSendSwapModel;

    final failure = mapper.map(
      swap: paid,
      boltzStatus: boltz.SwapStatus.txnLockupFailed,
      now: now,
      zeroConf: const ZeroConfPolicy(),
    );

    final outcome = (failure as SwapUpdated).swap as LnSendSwapModel;
    expect(outcome.status, SwapStatus.refundable.name);
  });

  test('a stale status is refused but the lockup txid it carries is kept', () {
    final mapping = mapper.map(
      swap: submarine(status: SwapStatus.refundable.name),
      boltzStatus: boltz.SwapStatus.txnMempool,
      transactionId: 'boltz-saw-lockup',
      now: now,
      zeroConf: const ZeroConfPolicy(),
    );

    final updated = (mapping as SwapUpdated).swap as LnSendSwapModel;
    expect(updated.status, SwapStatus.refundable.name);
    expect(updated.sendTxid, 'boltz-saw-lockup');
  });

  test('a stale status with nothing new stays unchanged', () {
    final mapping = mapper.map(
      swap: submarine(
        status: SwapStatus.refundable.name,
        sendTxid: 'app-recorded',
      ),
      boltzStatus: boltz.SwapStatus.txnMempool,
      transactionId: 'boltz-saw-lockup',
      now: now,
      zeroConf: const ZeroConfPolicy(),
    );

    expect(mapping, isA<SwapUnchanged>());
  });

  group('with our signed lockup stored', () {
    LnSendSwapModel pendingSubmarine({String? pendingTxid}) =>
        submarine().copyWith(
          pendingLockupTx: 'signed-pset',
          pendingLockupTxid: pendingTxid,
        );

    test('Boltz\'s lockup txid is only a candidate, never the record', () {
      final mapping = mapper.map(
        swap: pendingSubmarine(),
        boltzStatus: boltz.SwapStatus.txnMempool,
        transactionId: 'boltz-saw-lockup',
        now: now,
        zeroConf: const ZeroConfPolicy(),
      );

      final updated = (mapping as SwapUpdated).swap as LnSendSwapModel;
      expect(updated.sendTxid, isNull);
      expect(updated.pendingLockupTxid, 'boltz-saw-lockup');
      expect(updated.pendingLockupTx, 'signed-pset');
    });

    test('our own txid is never replaced by Boltz\'s', () {
      final mapping = mapper.map(
        swap: pendingSubmarine(pendingTxid: 'our-txid'),
        boltzStatus: boltz.SwapStatus.txnMempool,
        transactionId: 'boltz-saw-other',
        now: now,
        zeroConf: const ZeroConfPolicy(),
      );

      final updated = (mapping as SwapUpdated).swap as LnSendSwapModel;
      expect(updated.sendTxid, isNull);
      expect(updated.pendingLockupTxid, 'our-txid');
    });
  });
}
