import 'package:sync/sync.dart';

import 'src/domain/usecases/wallet_history_events.dart';

export 'transactions.dart';
export 'src/data/payjoin_blockchain_adapter.dart'
    show AppPayjoinBlockchainAdapter;
export 'src/data/payjoin_broadcast_wallet.dart' show payjoinBroadcastWallet;
export 'src/data/payjoin_transaction_adapter.dart'
    show AppPayjoinTransactionAdapter;
export 'src/data/payjoin_wallet_adapter.dart'
    show PayjoinWalletAdapter, payjoinInputAdmission;
export 'src/data/csv_transaction_export_formatter.dart';
export 'src/data/models/wallet_transaction_model.dart';
export 'src/data/wallet_history_datasource.dart';
export 'src/data/wallet_transaction_repository_impl.dart';
export 'src/domain/entities/transaction.dart';
export 'src/domain/entities/transaction_history.dart';
export 'src/domain/entities/transaction_output.dart';
export 'src/domain/entities/wallet_transaction.dart';
export 'src/domain/repositories/wallet_transaction_repository.dart';
export 'src/domain/transaction_failure.dart';
export 'src/domain/transaction_settlement.dart';
export 'src/domain/transaction_label_policy.dart';
export 'src/domain/payjoin_receiver_outcome.dart';
export 'src/domain/usecases/broadcast_original_transaction_usecase.dart';
export 'src/domain/usecases/cancel_transaction_order_usecase.dart';
export 'src/domain/usecases/delete_transaction_note_usecase.dart';
export 'src/domain/usecases/export_transactions_csv_usecase.dart';
export 'src/domain/usecases/get_payjoin_by_id_usecase.dart';
export 'src/domain/usecases/get_payjoin_by_tx_id_usecase.dart';
export 'src/domain/usecases/get_transaction_note_suggestions_usecase.dart';
export 'src/domain/usecases/get_transaction_order_swap_usecase.dart';
export 'src/domain/usecases/get_transaction_order_swaps_usecase.dart';
export 'src/domain/usecases/get_transaction_order_usecase.dart';
export 'src/domain/usecases/get_transaction_swap_usecase.dart';
export 'src/domain/usecases/get_transaction_wallet_usecase.dart';
export 'src/domain/usecases/get_transactions_by_tx_id_usecase.dart';
export 'src/domain/usecases/get_transactions_usecase.dart';
export 'src/domain/usecases/get_wallet_transaction_usecase.dart';
export 'src/domain/usecases/label_exchange_orders_usecase.dart';
export 'src/domain/usecases/read_transaction_payment_animations_usecase.dart';
export 'src/domain/usecases/refresh_transaction_labels_usecase.dart';
export 'src/domain/usecases/refresh_transaction_order_usecase.dart';
export 'src/domain/usecases/retry_payjoin_proposal_usecase.dart';
export 'src/domain/usecases/save_transaction_note_usecase.dart';
export 'src/domain/usecases/save_transactions_csv_usecase.dart';
export 'src/domain/usecases/wait_for_payjoin_storage_usecase.dart';
export 'src/domain/usecases/watch_payjoin_usecase.dart';
export 'src/domain/usecases/watch_settlement_transaction_usecase.dart';
export 'src/domain/usecases/watch_transaction_order_swap_usecase.dart';
export 'src/domain/usecases/watch_transaction_reloads_usecase.dart';
export 'src/domain/usecases/watch_transaction_swap_usecase.dart';
export 'src/domain/usecases/watch_wallet_revisions_usecase.dart';
export 'src/domain/usecases/watch_wallet_transaction_by_address_usecase.dart';
export 'src/domain/usecases/watch_wallet_transaction_by_tx_id_usecase.dart';
export 'src/presentation/blocs/export/export_transactions_cubit.dart';
export 'src/presentation/blocs/export/export_transactions_state.dart';
export 'src/presentation/blocs/transaction_details/transaction_details_cubit.dart';
export 'src/presentation/blocs/transaction_status/transaction_status_cubit.dart';
export 'src/presentation/blocs/transactions_cubit.dart';
export 'src/presentation/order_l10n.dart';
export 'src/presentation/order_payment_method_l10n.dart';
export 'src/presentation/order_swap_status_l10n.dart';
export 'src/presentation/transaction_payment_animation.dart';
export 'src/presentation/transaction_failure_l10n.dart';
export 'src/views/transaction_details_view.dart';
export 'src/widgets/payjoin_fallback_builder.dart';
export 'src/widgets/payjoin_status_notes.dart';
export 'src/widgets/transaction_details_table.dart';

WalletHistoryEvents walletHistoryEvents(
  Stream<WalletRevision> revisions, {
  Stream<void> syncFinished = const Stream.empty(),
  Stream<bool> syncPassActivity = const Stream.empty(),
  bool Function()? isSyncPassActive,
}) => WalletHistoryEvents(
  watchRevisions: ({walletId}) =>
      revisions.where((event) => walletId == null || event.key.id == walletId),
  watchSyncPassActivity: () => syncPassActivity,
  watchSyncFinished: () => syncFinished,
  isSyncPassActive: isSyncPassActive ?? () => false,
);
