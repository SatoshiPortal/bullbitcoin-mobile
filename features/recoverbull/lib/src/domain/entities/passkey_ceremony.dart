import 'passkey_server_keys.dart';
import 'vault_passkey.dart';

/// Raw material returned by a successful registration ceremony.
///
/// [credentialId] is the decoded `rawId`, which is exactly the metadata that
/// must be persisted with the vault. [prfOutput] is transient: the caller owns
/// these bytes and must wipe them once the server keys are derived. The plugin
/// strings they came from are never mutated.
final class PasskeyRegistration {
  final List<int> credentialId;
  final List<int> prfOutput;

  const PasskeyRegistration({
    required this.credentialId,
    required this.prfOutput,
  });
}

/// Raw material returned by a successful assertion ceremony.
///
/// [credentialId] and [userHandle] are decoded from the returned Base64URL
/// text exactly once, without normalization, so they can be compared as bytes.
/// [prfOutput] carries the same transient ownership as [PasskeyRegistration].
final class PasskeyAssertion {
  final List<int> credentialId;
  final List<int> userHandle;
  final List<int> prfOutput;

  const PasskeyAssertion({
    required this.credentialId,
    required this.userHandle,
    required this.prfOutput,
  });
}

/// A completed registration: the metadata to persist and the transient server
/// keys derived from the same ceremony.
final class PasskeyBackupRegistration {
  final VaultPasskey passkey;
  final PasskeyServerKeys keys;

  const PasskeyBackupRegistration({required this.passkey, required this.keys});
}
