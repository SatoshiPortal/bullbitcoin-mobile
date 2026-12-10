/// Composition root and background opening for `package:sync`.
///
/// Opens foreground [Sync] via [openSync] and background [BackgroundSync] via
/// [openBackgroundSync], wires the Electrum sync engine and Secrets-backed
/// wallet catalog, and exposes lifecycle/provisioning extensions on [Sync].
library;

export 'src/public/setup.dart'
    show
        BackgroundRevision,
        BackgroundSync,
        SyncSetup,
        WalletRevisionDiagnostics,
        foregroundRevisionProof,
        openBackgroundSync,
        openSync;
export 'src/data/runtime/foreground_wallet_synchronization.dart'
    show ForegroundWalletSynchronization;
export 'src/data/write/sync/electrum_sync.dart' show ElectrumSync;
export 'src/data/secrets_wallet_catalog.dart' show SecretsWalletCatalog;
export 'src/data/runtime/authorized_wallet_access.dart'
    show AuthorizedWalletAccess;
export 'src/data/write/writer_stores.dart'
    show ForegroundStores, ExistingStores, openForeground, openExisting;
export 'src/data/datasources/revision_store_datasource.dart'
    show RevisionStoreUnavailable;
export 'src/data/native_store_paths.dart' show nativeWalletStoragePath;
export 'src/domain/wallet_revision.dart'
    show
        ReceiveAddressIssued,
        WalletLifecycle,
        WalletRevisionState,
        WriterCommitted,
        WriterOutcome,
        WriterUnchanged;
export 'src/domain/repositories/wallet_writer_repository.dart'
    show WalletWriterRepository;
export 'src/domain/ports/freeze_store_port.dart';
export 'src/domain/ports/funding_reservation_port.dart';
export 'src/domain/ports/input_reservation_port.dart';
export 'src/domain/ports/read_admission_port.dart';
export 'src/domain/ports/reserved_address_port.dart';
export 'src/domain/ports/wallet_catalog_port.dart';
export 'src/domain/ports/wallet_connection_port.dart';
export 'src/domain/ports/wallet_read_readiness_port.dart';
export 'src/domain/ports/wallet_revision_reader_port.dart';
