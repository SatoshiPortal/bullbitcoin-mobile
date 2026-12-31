import 'package:bull_payjoin/bull_payjoin.dart';
import 'package:exchange/exchange.dart';
import 'package:mocktail/mocktail.dart';
import 'package:swaps/swaps.dart';
import 'package:transactions/testing.dart';

class _ByTxId extends Mock implements GetTransactionsByTxIdUsecase {}

class _WalletTx extends Mock implements GetWalletTransactionUsecase {}

class _OrderSwap extends Mock implements GetTransactionOrderSwapUsecase {}

class _WatchTx extends Mock implements WatchWalletTransactionByTxIdUsecase {}

class _Swap extends Mock implements GetTransactionSwapUsecase {}

class _Payjoin extends Mock implements GetPayjoinByIdUsecase {}

class _PayjoinByTx extends Mock implements GetPayjoinByTxIdUsecase {}

class _Order extends Mock implements GetTransactionOrderUsecase {}

class _RefreshOrder extends Mock implements RefreshTransactionOrderUsecase {}

class _CancelOrder extends Mock implements CancelTransactionOrderUsecase {}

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

TransactionDetailsCubit detailsCubitFixture({
  required GetTransactionWalletUsecase wallets,
  PayjoinSessions? sessions,
  Future<void> Function()? untilReopened,
  GetWalletTransactionUsecase? walletTxs,
  WatchWalletTransactionByTxIdUsecase? walletEvents,
  GetTransactionsByTxIdUsecase? byTxId,
  GetTransactionSwapUsecase? swaps,
  WatchTransactionSwapUsecase? swapEvents,
  GetTransactionOrderUsecase? orders,
  RefreshTransactionOrderUsecase? refreshOrder,
  CancelTransactionOrderUsecase? cancelOrder,
  ExchangeSession? Function()? exchangeSession,
}) => TransactionDetailsCubit(
  getTransactionWalletUsecase: wallets,
  getTransactionsByTxIdUsecase: byTxId ?? _ByTxId(),
  getWalletTransactionUsecase: walletTxs ?? _WalletTx(),
  getTransactionOrderSwapUsecase: _OrderSwap(),
  watchWalletTransactionByTxIdUsecase: walletEvents ?? _WatchTx(),
  getTransactionSwapUsecase: swaps ?? _Swap(),
  getPayjoinByIdUsecase: sessions == null
      ? _Payjoin()
      : GetPayjoinByIdUsecase(sessions),
  getPayjoinByTxIdUsecase: sessions == null
      ? _PayjoinByTx()
      : GetPayjoinByTxIdUsecase(sessions),
  waitForPayjoinStorageUsecase: WaitForPayjoinStorageUsecase(
    untilReopened ?? () async {},
  ),
  getTransactionOrderUsecase: orders ?? _Order(),
  refreshTransactionOrderUsecase: refreshOrder ?? _RefreshOrder(),
  cancelTransactionOrderUsecase: cancelOrder ?? _CancelOrder(),
  watchTransactionSwapUsecase: swapEvents ?? _WatchSwap(),
  watchPayjoinUsecase: sessions == null
      ? _WatchPayjoin()
      : WatchPayjoinUsecase(sessions),
  watchTransactionOrderSwapUsecase: _WatchOrderSwap(),
  saveTransactionNoteUsecase: _SaveNote(),
  deleteTransactionNoteUsecase: _DeleteNote(),
  getTransactionNoteSuggestionsUsecase: _Suggestions(),
  broadcastOriginalTransactionUsecase: _Broadcast(),
  retryPayjoinProposalUsecase: _RetryPayjoin(),
  retrySwapUsecase: _RetrySwap(),
  currentExchangeSession: exchangeSession,
);
