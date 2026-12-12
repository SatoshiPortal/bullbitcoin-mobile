import 'package:backup_storage/backup_storage.dart' show StorageAccount;

import 'encrypted_vault.dart';

/// The account comes from the session that read these exact vault bytes.
typedef DriveVaultReadReceipt = ({
  EncryptedVault vault,
  StorageAccount account,
});
