/// Construction of the package's writer, reader and the Electrum sync engine.
/// The foreground opens with [openForeground]; background code with
/// [openExisting], which never creates or migrates a store.
library;

export 'src/data/write/writer_stores.dart'
    show ForegroundStores, ExistingStores, openForeground, openExisting;
export 'src/data/datasources/revision_store_datasource.dart'
    show RevisionStoreUnavailable;
export 'src/data/native_store_paths.dart' show nativeWalletStoragePath;
export 'src/data/write/sync/electrum_sync.dart' show ElectrumSync;

export 'src/data/revision_storage_v1.dart' show WalletRevisionStorageV1;
export 'src/data/write/spend/spend_writer.dart' show RevisionAdmission;
export 'src/public/sync.dart' show SyncChanges;
export 'src/data/runtime/wallet_native_runtime.dart'
    show WalletNativeRuntime, WalletNativeLifecycle;
export 'src/data/runtime/authorized_wallet_access.dart'
    show AuthorizedWalletAccess;

export 'src/data/runtime/foreground_wallet_synchronization.dart'
    show ForegroundWalletSynchronization;
