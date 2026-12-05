/// Construction of the package's writer, reader and spend gate, and the
/// Electrum sync engine. The foreground opens with [openForeground];
/// background code with [openExisting], which never creates or migrates a store.
library;

export 'src/data/write/writer_stores.dart'
    show ForegroundStores, ExistingStores, openForeground, openExisting;
export 'src/data/datasources/revision_store_datasource.dart'
    show RevisionStoreUnavailable;
export 'src/data/native_store_paths.dart' show nativeWalletStoragePath;
export 'src/data/write/bitcoin_spend_gate.dart';
export 'src/data/write/sync/electrum_sync.dart' show ElectrumSync;

export 'src/public/sync.dart'
    show
        SyncChanges,
        annotatePayjoinProposal,
        committedCoins,
        committedOwnership,
        committedSpendable,
        committedSpendableCapture;
export 'src/data/runtime/wallet_native_runtime.dart'
    show WalletNativeRuntime, WalletNativeLifecycle;
export 'src/data/runtime/authorized_wallet_access.dart'
    show AuthorizedWalletAccess;
export 'src/data/runtime/broadcast_observation_follow_up.dart'
    show BroadcastObservationFollowUp, BroadcastSpend;

export 'src/data/runtime/foreground_wallet_synchronization.dart'
    show ForegroundWalletSynchronization;
