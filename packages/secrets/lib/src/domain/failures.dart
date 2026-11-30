import 'package:primitives/primitives.dart';

/// Import refused an existing secret without changing its stored value.
final class SecretAlreadyExistsFailure extends SecretFailure {
  final Fingerprint id;

  const SecretAlreadyExistsFailure(this.id) : super('secret already exists');
}

/// The inventory already has a registration for this native wallet ID.
final class WalletAlreadyRegisteredFailure extends SecretFailure {
  const WalletAlreadyRegisteredFailure() : super('wallet already registered');
}

/// The secret already belongs to another view. A view takes a secret only from
/// the view that holds it; a fingerprint naming it is not a right to it.
final class SecretOwnedByAnotherViewFailure extends SecretFailure {
  const SecretOwnedByAnotherViewFailure()
    : super('secret owned by another view');
}

/// The view was not opened by the authentication that is asking: it may not
/// exist, or it may belong to a credential this session did not present. The
/// two are not told apart.
final class ViewNotOpenFailure extends SecretFailure {
  const ViewNotOpenFailure() : super('view not open');
}

/// A view is the last one, and an installation always keeps one.
final class LastViewFailure extends SecretFailure {
  const LastViewFailure() : super('last view');
}

/// The view holds a seed no other view holds. Deleting the view or detaching
/// the seed would leave it in no view; move it first.
final class ViewHoldsSecretsFailure extends SecretFailure {
  const ViewHoldsSecretsFailure() : super('view holds secrets');
}

/// Another view still refers to what the wallet is made of, so deleting its
/// row would reach into that view. Detach the member from this view instead.
final class SharedWithOtherViewFailure extends SecretFailure {
  const SharedWithOtherViewFailure() : super('shared with another view');
}

/// A view name must be a non-empty single line of at most 64 characters.
final class InvalidViewNameFailure extends SecretFailure {
  const InvalidViewNameFailure() : super('invalid view name');
}

/// The view is the one in use: switch to another before deleting it.
final class ViewInUseFailure extends SecretFailure {
  const ViewInUseFailure() : super('view in use');
}

/// This build supports one view only. Nothing was written.
final class ViewsUnsupportedFailure extends SecretFailure {
  const ViewsUnsupportedFailure() : super('views unsupported');
}

sealed class SecretFailure extends Failure {
  const SecretFailure([super.logMessage]);
}

/// Protecting a view, or adding a secret to a protected view, needs a tested
/// backup of every secret in [missing]. Nothing was changed.
final class BackupRequiredFailure extends SecretFailure {
  final List<Fingerprint> missing;

  BackupRequiredFailure(Iterable<Fingerprint> missing)
    : missing = List.unmodifiable(missing),
      super('backup required');
}

/// No store could prove a backup and at least one could not be read. Distinct
/// from [BackupRequiredFailure]: the state is unknown, not absent.
final class BackupStateUnavailableFailure extends SecretFailure {
  const BackupStateUnavailableFailure() : super('backup state unavailable');
}

/// The inventory was opened without a backup verifier, so it cannot judge a
/// backup. A composition error: it refuses instead of assuming a proof.
final class BackupVerifierUnboundFailure extends SecretFailure {
  const BackupVerifierUnboundFailure() : super('backup verifier unbound');
}

final class SecretNotFoundFailure extends SecretFailure {
  const SecretNotFoundFailure([super.logMessage]);
}

/// The keystore is locked; the secret is intact. Callers must surface a
/// "unlock your device and retry" state, never a recovery flow.
final class KeystoreLockedFailure extends SecretFailure {
  const KeystoreLockedFailure([super.logMessage]);
}

final class FetchSecretFailure extends SecretFailure {
  const FetchSecretFailure([super.logMessage]);
}

/// No wallet with this ID is visible to the current session.
final class WalletRegistrationNotFoundFailure extends SecretFailure {
  const WalletRegistrationNotFoundFailure() : super('wallet not found');
}

/// The visible wallet data could not be interpreted, but storage responded.
final class UnreadableWalletFailure extends SecretFailure {
  const UnreadableWalletFailure() : super('wallet data unreadable');
}

final class StoreSecretFailure extends SecretFailure {
  const StoreSecretFailure([super.logMessage]);
}

final class TrashSecretFailure extends SecretFailure {
  const TrashSecretFailure([super.logMessage]);
}

/// The database key stored for a module is present but unusable, and was
/// deliberately **not** replaced.
///
/// Its own variant because the remedy is not the caller's usual one:
/// there is no retry that helps and no regeneration that is safe — a new
/// key would not open the database the old one encrypted. The only real
/// remedy is discarding that database together with its key, which only
/// the module owning the database can decide.
final class DatabaseKeyCorruptFailure extends SecretFailure {
  const DatabaseKeyCorruptFailure([super.logMessage]);
}

/// The operation needs BIP39 words and the secret has none.
final class MnemonicRequiredFailure extends SecretFailure {
  const MnemonicRequiredFailure([super.logMessage]);
}

/// The requested network exists in `primitives` but the operation cannot
/// represent it. An operation refuses it rather than substituting another chain.
final class UnsupportedNetworkFailure extends SecretFailure {
  const UnsupportedNetworkFailure([super.logMessage]);
}

/// The words given are not a BIP39 mnemonic: an unknown word, a bad
/// checksum or an undefined count. The message names the kind of
/// problem, never the word.
final class InvalidMnemonicFailure extends SecretFailure {
  const InvalidMnemonicFailure([super.logMessage]);
}

/// The vault could not be opened: the file is not a RecoverBull vault,
/// the key does not open it, or its plaintext carries no mnemonic.
/// Nothing was stored. Distinct from [StoreSecretFailure] so a wrong
/// key can be told apart from a keystore that refused a write.
final class InvalidVaultFailure extends SecretFailure {
  const InvalidVaultFailure([super.logMessage]);
}

/// The candidate secret does not derive the key that opened the vault.
final class VaultIdentityMismatchFailure extends SecretFailure {
  const VaultIdentityMismatchFailure([super.logMessage]);
}

/// The stored value does not derive to the fingerprint it is filed under, so it was not served; or imported words derive to a fingerprint the caller did not accept, so they were not stored.
///
/// Distinct from an unreadable or absent entry: a stored value is kept, and the caller must resolve which wallet it belongs to.
final class FingerprintMismatchFailure extends SecretFailure {
  const FingerprintMismatchFailure([super.logMessage]);
}

/// The secret was read but the engine refused the operation: a PSBT that does not parse, a descriptor it cannot build.
///
/// Kept apart from [FetchSecretFailure] so a bad input never reads as an unreadable seed.
final class UseSecretFailure extends SecretFailure {
  const UseSecretFailure([super.logMessage]);
}

/// What an unrecognised exception is allowed to say.
///
/// Libraries this package calls put their input in their error messages.
/// `bip39_mnemonic` is the clearest case — `MnemonicWordNotFoundException`
/// reads `Mnemonic word "<word>" does not exist`, and
/// `MnemonicInvalidChecksumException` names the last word — so an
/// exception raised on a user's mnemonic carries a word out with it.
/// `jsonDecode` quotes its source, and the source is the stored secret.
///
/// That matters because failures here do not stay put: they are logged,
/// which reaches crash reporting, and their text is folded into a
/// [Failure.logMessage], which callers print.
///
/// So the presumption is reversed for anything this package did not
/// raise itself: report the type, never the message. A type is enough to
/// tell a keystore failure from a parse failure, and it cannot carry a
/// secret.
///
/// Lives beside the failures rather than in the boundary that applies it
/// because both layers that report — the error boundary and the
/// datasource's own logging — need it, and both may depend on the
/// failure vocabulary.
String describeSafely(Object error) {
  // Raised by this package, with messages this package wrote.
  if (error is FormatException) return 'FormatException';
  return error.runtimeType.toString();
}

/// The terminal legacy rescue's slice of the failure vocabulary.
///
/// A nested branch of [SecretFailure], not a second root: a rescue failure is
/// still one of this package's recoverable values, and callers that already
/// switch over [SecretFailure] keep one family to handle. It is sealed on its
/// own so a rescue screen's switch over it is exhaustive and a new rescue
/// failure is a compile error there.
sealed class LegacyRescueFailure extends SecretFailure {
  const LegacyRescueFailure([super.logMessage]);
}

/// Why the previous install's encrypted store could not be read.
///
/// [locked] is the device keystore asking for an unlock, never an absence.
/// [changed] means the files moved while they were being read; the read is
/// retryable and nothing is concluded. [inconsistent] means the store is not
/// a shape this build understands: a backup file, a symlink, a duplicate
/// entry. [unsupported] means the cipher layout is one the rescue does not
/// implement. Every one of them refuses; none of them means "no seed".
enum LegacyStoreProblem {
  locked,
  unreadable,
  changed,
  inconsistent,
  unsupported,
}

final class LegacyStoreUnavailableFailure extends LegacyRescueFailure {
  final LegacyStoreProblem problem;

  const LegacyStoreUnavailableFailure(this.problem)
    : super('legacy store unavailable');
}

/// A stored seed entry could not be honoured: its value is not a legacy seed
/// record, or it does not derive the fingerprint it is filed under. Nothing
/// was skipped and nothing was served.
final class LegacySeedUnreadableFailure extends LegacyRescueFailure {
  const LegacySeedUnreadableFailure() : super('legacy seed unreadable');
}

/// The submitted PIN was compared and refused. The attempt was counted.
final class LegacyPinRejectedFailure extends LegacyRescueFailure {
  const LegacyPinRejectedFailure() : super('legacy pin rejected');
}

/// The historical attempt budget is exhausted. The guess was not compared.
final class LegacyPinLockedFailure extends LegacyRescueFailure {
  final Duration retryAfter;

  const LegacyPinLockedFailure(this.retryAfter) : super('legacy pin locked');
}

/// The attempt budget could not be read or committed, so no comparison was
/// allowed. Retryable; never a reason to treat the PIN as absent.
final class LegacyRescueThrottleUnavailableFailure extends LegacyRescueFailure {
  const LegacyRescueThrottleUnavailableFailure()
    : super('legacy throttle unavailable');
}

/// No grant, or none this rescue still holds: the PIN was never accepted, the
/// rescue was closed, or the native grant was revoked by its engine.
final class LegacyRescueNotAuthorizedFailure extends LegacyRescueFailure {
  const LegacyRescueNotAuthorizedFailure()
    : super('legacy rescue not authorized');
}

/// The engine that owns the previous install's storage already has a live
/// rescue session.
///
/// One engine holds one grant. A second open would prepare over the first
/// session's grant, and its close would revoke that grant, so it is refused
/// before anything native runs. Close the live session first; nothing here
/// inspected, prepared or replaced it.
final class LegacyRescueInUseFailure extends LegacyRescueFailure {
  const LegacyRescueInUseFailure() : super('legacy rescue in use');
}

/// The native rescue is not present in this build or platform, or its engine
/// went away between calls. Nothing was read.
final class LegacyRescueUnavailableFailure extends LegacyRescueFailure {
  const LegacyRescueUnavailableFailure() : super('legacy rescue unavailable');
}
