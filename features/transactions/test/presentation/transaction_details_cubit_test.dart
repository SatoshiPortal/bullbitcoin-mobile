import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/testing.dart';
import 'package:swaps/swaps.dart';
import 'package:transactions/testing.dart';

import 'animation_fixtures.dart';

class _Wallets extends Mock implements GetTransactionWalletUsecase {}

class _ByTxId extends Mock implements GetTransactionsByTxIdUsecase {}

class _WalletTx extends Mock implements GetWalletTransactionUsecase {}

class _OrderSwap extends Mock implements GetTransactionOrderSwapUsecase {}

class _WatchTx extends Mock implements WatchWalletTransactionByTxIdUsecase {}

class _Swap extends Mock implements GetTransactionSwapUsecase {}

class _Payjoin extends Mock implements GetPayjoinByIdUsecase {}

class _PayjoinByTx extends Mock implements GetPayjoinByTxIdUsecase {}

class _Order extends Mock implements GetTransactionOrderUsecase {}

class _WatchSwap extends Mock implements WatchTransactionSwapUsecase {}

class _WatchPayjoin extends Mock implements WatchPayjoinUsecase {}

class _WatchOrderSwap extends Mock
    implements WatchTransactionOrderSwapUsecase {}

class _SaveNote extends Mock implements SaveTransactionNoteUsecase {}

class _DeleteNote extends Mock implements DeleteTransactionNoteUsecase {}

class _Suggestions extends Mock
    implements GetTransactionNoteSuggestionsUsecase {}

class _Broadcast extends Mock implements BroadcastOriginalTransactionUsecase {}

class _RetryPayjoin extends Mock implements RetryPayjoinProposalUsecase {}

class _RetrySwap extends Mock implements RetrySwapUsecase {}

void main() {
  late _Wallets wallets;
  late _WalletTx walletTxs;
  late _Swap swaps;
  late _WatchSwap swapEvents;
  late TransactionDetailsCubit cubit;

  final sent = Transaction(walletTransaction: walletTx('tx'));
  final wallet = walletRegistrationForTesting(
    id: 'wallet',
    network: BitcoinNetwork.testnet,
  );

  setUp(() {
    wallets = _Wallets();
    walletTxs = _WalletTx();
    swaps = _Swap();
    swapEvents = _WatchSwap();
    cubit = TransactionDetailsCubit(
      getTransactionWalletUsecase: wallets,
      getTransactionsByTxIdUsecase: _ByTxId(),
      getWalletTransactionUsecase: walletTxs,
      getTransactionOrderSwapUsecase: _OrderSwap(),
      watchWalletTransactionByTxIdUsecase: _WatchTx(),
      getTransactionSwapUsecase: swaps,
      getPayjoinByIdUsecase: _Payjoin(),
      getPayjoinByTxIdUsecase: _PayjoinByTx(),
      getTransactionOrderUsecase: _Order(),
      watchTransactionSwapUsecase: swapEvents,
      watchPayjoinUsecase: _WatchPayjoin(),
      watchTransactionOrderSwapUsecase: _WatchOrderSwap(),
      saveTransactionNoteUsecase: _SaveNote(),
      deleteTransactionNoteUsecase: _DeleteNote(),
      getTransactionNoteSuggestionsUsecase: _Suggestions(),
      broadcastOriginalTransactionUsecase: _Broadcast(),
      retryPayjoinProposalUsecase: _RetryPayjoin(),
      retrySwapUsecase: _RetrySwap(),
    );
    addTearDown(cubit.close);
  });

  for (final incoming in [true, false]) {
    test(
      'a refund needs an incoming credit in the source wallet ($incoming)',
      () async {
        final swap = Swap.lnSend(
          id: 'swap',
          keyIndex: 0,
          type: SwapType.bitcoinToLightning,
          status: SwapStatus.refunded,
          network: BitcoinNetwork.testnet,
          creationTime: DateTime.utc(2026),
          sendWalletId: 'wallet',
          invoice: '',
          paymentAddress: 'lockup-address',
          paymentAmount: 100000,
          refundTxid: 'refund',
        );
        final refund = walletTx(
          'refund',
          incoming: incoming,
        ).copyWith(amountSat: 99240);
        when(() => swaps.execute('swap')).thenAnswer((_) async => Ok(swap));
        when(() => swapEvents.execute('swap')).thenAnswer(
          (_) => const Stream<Result<Swap, TransactionFailure>>.empty(),
        );
        when(() => wallets.execute('wallet'))
            .thenAnswer((_) async => Ok(wallet));
        when(() => walletTxs.execute(txId: 'refund', walletId: 'wallet'))
            .thenAnswer((_) async => Ok(refund));

        await cubit.initBySwapId('swap', walletId: 'wallet');

        expect(cubit.state.swapRefundTransaction, incoming ? refund : isNull);
        verify(() => walletTxs.execute(txId: 'refund', walletId: 'wallet'))
            .called(1);
      },
    );
  }

  group('showTransaction', () {
    test('shows the transaction at once, then its wallet', () async {
      when(() => wallets.execute('wallet')).thenAnswer((_) async => Ok(wallet));

      cubit.showTransaction(sent, walletId: 'wallet');

      // Before any read returns: nothing left to wait for on screen.
      expect(cubit.state.transaction, sent);
      expect(cubit.state.isLoading, isFalse);
      expect(cubit.state.wallet, isNull);
      await pumpEventQueue();
      expect(cubit.state.wallet, wallet);
      expect(cubit.state.transaction, sent);
    });

    test('a wallet that cannot be read leaves the transaction shown', () async {
      when(() => wallets.execute('wallet')).thenAnswer(
        (_) async => const Err(TransactionUnexpectedFailure('wallet read')),
      );

      cubit.showTransaction(sent, walletId: 'wallet');
      await pumpEventQueue();

      expect(cubit.state.transaction, sent);
      expect(cubit.state.wallet, isNull);
      expect(cubit.state.failure, isNull);
    });

    test('without a wallet id nothing is read', () async {
      cubit.showTransaction(sent);
      await pumpEventQueue();

      expect(cubit.state.transaction, sent);
      verifyNever(() => wallets.execute(any()));
    });

    test('a recovered swap waits for its load', () async {
      // Its received amount is on the counterpart leg, which only the load
      // resolves: shown early, the lockup would headline as what was received.
      final recovered = Transaction(
        walletTransaction: walletTx('lockup'),
        swap: Swap.chain(
          id: 'chain',
          keyIndex: 0,
          type: SwapType.bitcoinToLiquid,
          status: SwapStatus.completed,
          network: BitcoinNetwork.testnet,
          creationTime: DateTime.utc(2026),
          sendWalletId: 'wallet',
          sendTxid: 'lockup',
          paymentAddress: 'address',
          paymentAmount: 1000,
          recovered: true,
        ),
      );

      cubit.showTransaction(recovered, walletId: 'wallet');
      await pumpEventQueue();

      expect(cubit.state.transaction, isNull);
      expect(cubit.state.isLoading, isTrue);
      verifyNever(() => wallets.execute(any()));
    });

    test('never replaces a transaction already on screen', () async {
      when(() => wallets.execute('wallet')).thenAnswer((_) async => Ok(wallet));
      cubit.showTransaction(sent, walletId: 'wallet');
      await pumpEventQueue();

      cubit.showTransaction(
        Transaction(walletTransaction: walletTx('other')),
        walletId: 'other',
      );
      await pumpEventQueue();

      expect(cubit.state.transaction, sent);
      expect(cubit.state.wallet, wallet);
      verifyNever(() => wallets.execute('other'));
    });
  });
}
