/// Composition contracts for the foreground flow.
library;

export 'src/backup_metadata_feature.dart'
    show BackupMetadataFeature, BackupMetadataTrigger;
export 'src/domain/entities/backup_content.dart' show BackupHashcoverState;
export 'src/backup_metadata_locator.dart' show BackupMetadataLocator;
export 'src/data/backup_metadata_store.dart'
    show BackupMetadataKey, BackupMetadataStore;
// Composition supplies only how the alert resolves the user's language; the
// adapter itself stays internal to the member.
export 'src/data/local_backup_attention.dart' show BackupAlertLocale;
export 'src/data/metadata_backup_inventory.dart' show MetadataBackupInventory;
export 'src/data/seed_backup_metadata_codec.dart' show SeedBackupMetadataCodec;
export 'src/data/metadata_backup_labels.dart' show MetadataBackupLabels;
export 'src/data/metadata_backup_secrets.dart' show MetadataBackupSecrets;
export 'src/domain/ports/backup_attention_port.dart' show BackupAttentionPort;
export 'src/domain/ports/backup_hashcover_source.dart'
    show BackupHashcoverSource;
export 'src/domain/ports/backup_inventory_port.dart' show BackupInventoryPort;
export 'src/domain/ports/backup_labels_port.dart' show BackupLabelsPort;
export 'src/domain/ports/backup_secrets_port.dart'
    show
        BackupSecretsPort,
        BackupSessionRef,
        OpenedBackup,
        SecretsRestoreReport;
export 'src/domain/repositories/backup_metadata_codec.dart'
    show BackupMetadataCodec, PreparedBackup;
