import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:meta/meta.dart';

/// The existing keystore and preference layout for both seed/DEK and owner
/// entries. Leave the namespace and prefix unset, and never let the plugin
/// reset or migrate this store in response to a read failure.
@internal
const androidStorageOptions = AndroidOptions(
  resetOnError: false,
  migrateOnAlgorithmChange: false,
  keyCipherAlgorithm: KeyCipherAlgorithm.RSA_ECB_OAEPwithSHA_256andMGF1Padding,
  storageCipherAlgorithm: StorageCipherAlgorithm.AES_GCM_NoPadding,
);
