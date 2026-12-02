import 'package:meta/meta.dart';
import 'package:bip39_mnemonic/bip39_mnemonic.dart' show MnemonicException;
import 'package:bull_logger/bull_logger.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/src/crypto/crypto.dart' show InvalidVault;
import 'package:secrets/src/data/exceptions.dart';
import 'package:secrets/src/domain/domain.dart';

/// The package's one `try/catch`: an exception becomes a [SecretFailure] here and nowhere else.
///
/// Called by data-layer repositories and the owner keychain transport, so `public/` never catches. Two rules live in the table: a sealed keystore is never an absence, and no foreign message travels — anything this package did not raise is reported by type ([describeSafely]).
///
/// [orElse] names the failure an unrecognised `Exception` becomes; it is the repository method's category — a read, a write, a delete, a derivation — not a message.
Future<Result<T, SecretFailure>> boundary<T>(
  Future<T> Function() body, {
  required SecretFailure Function(String) orElse,
  // Owner keychain consumers retain their own diagnostic and deduplication policy.
  bool reportFailure = true,
}) async {
  try {
    return Ok(await body());
  } on InventorySessionEnded {
    // A write reached its commit after the lock: rolled back, not a failure to report.
    return const Err(inventorySessionChangedFailure);
  } on SecretAlreadyExistsException catch (e) {
    return Err(SecretAlreadyExistsFailure(e.id));
  } on KeystoreLockedException catch (e) {
    // Must not collapse into not-found: callers read that as "the seed is gone" and may offer destructive recovery.
    if (reportFailure) log.warning('Keystore locked: ${e.message}');
    return Err(KeystoreLockedFailure(e.message));
  } on ModuleKeyCorruptException catch (e, st) {
    // Names the storage key, never a value. Nothing was overwritten.
    log.severe(
      message: 'Corrupt module key: ${e.message}',
      error: describeSafely(e),
      trace: st,
    );
    return Err(DatabaseKeyCorruptFailure(e.message));
  } on FingerprintMismatchException catch (e) {
    return Err(FingerprintMismatchFailure(e.message));
  } on VaultIdentityMismatchException {
    return const Err(VaultIdentityMismatchFailure());
  } on FingerprintConflictException catch (e) {
    return Err(StoreSecretFailure(e.message));
  } on InvalidVault catch (e) {
    return Err(InvalidVaultFailure(e.message));
  } on MnemonicException catch (e) {
    // bip39 quotes the offending word, so only the type travels — enough to tell unknown word, bad checksum and wrong count apart.
    return Err(InvalidMnemonicFailure(describeSafely(e)));
  } on Exception catch (e, st) {
    // An unrecognised `Exception` becomes the caller's category. Only the type travels.
    final safe = describeSafely(e);
    if (reportFailure) {
      log.severe(message: 'secrets: operation failed', error: safe, trace: st);
    }
    return Err(orElse(safe));
  } on Error catch (e, st) {
    // An `Error` is a programmer bug and keeps propagating to the crash report (AGENTS.md, rule 11) — but not with a message this package did not write: a library's Error can quote its input. The type and the stack trace leave; the text does not.
    final safe = describeSafely(e);
    log.severe(message: 'secrets: $safe', error: safe, trace: st);
    Error.throwWithStackTrace(StateError('secrets: $safe'), st);
  } catch (e, st) {
    // Neither an `Exception` nor an `Error`: a generated binding can throw a plain class (bull_sdk's `BoltzError`) that carries a foreign message. Treated like an unrecognised `Exception`: the caller's category, by type.
    final safe = describeSafely(e);
    if (reportFailure) {
      log.severe(message: 'secrets: operation failed', error: safe, trace: st);
    }
    return Err(orElse(safe));
  }
}

const inventorySessionChangedFailure = UseSecretFailure('access changed');
const inventoryCredentialRequiredFailure = UseSecretFailure(
  'credential required',
);
const inventoryLockedFailure = UseSecretFailure('inventory locked');
const viewNotOpenFailure = ViewNotOpenFailure();
const viewInUseFailure = ViewInUseFailure();

/// A seed outside the view in use is reported as absent: nothing tells it
/// from a seed that does not exist.
const secretNotInViewFailure = SecretNotFoundFailure('not in this view');

const unreadableBip85RecordFailure = FetchSecretFailure(
  'Unreadable BIP85 record',
);
const invalidBip85HexLengthFailure = UseSecretFailure(
  'Invalid BIP85 HEX length',
);
const metadataBackupTooLargeFailure = UseSecretFailure(
  'metadata backup exceeds the envelope size limit',
);
const incompatibleBip85ArchiveFailure = UseSecretFailure(
  'Incompatible BIP85 archive',
);

/// Thrown inside a transaction whose session ended before its commit. Drift
/// rolls the transaction back, so an operation either committed while its
/// session was live or left nothing behind.
final class InventorySessionEnded implements Exception {
  @internal
  const InventorySessionEnded();
}
