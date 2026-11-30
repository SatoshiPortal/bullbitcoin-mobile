import 'package:meta/meta.dart';
import 'package:primitives/primitives.dart';
import 'package:startup/src/domain/app_startup_failure.dart';

/// One expected wallet of the previous install.
///
/// [id] is a safe identifier the rescue adapter chooses to tell two wallets
/// apart. Prefer a locally allocated ordinal (`'wallet-1'`); a fingerprint is
/// accepted only because it stays inside this in-memory session. Either way it
/// is never rendered, never announced, never logged and never persisted: the
/// screen numbers the wallets on its own. The id must stay stable for the whole
/// terminal session; a re-inspection that returns a different id is treated as
/// a different inventory and fails closed.
final class LegacyRescueWalletRef {
  final String id;

  const LegacyRescueWalletRef(this.id);

  @override
  bool operator ==(Object other) =>
      other is LegacyRescueWalletRef && other.id == id;

  @override
  int get hashCode => id.hashCode;
}

/// What this build can prove about restoring one expected wallet.
///
/// The kind is derived from the stored entry, never from its material: no
/// words, passphrase or bytes cross this boundary. It stays `null` until an
/// authorized read has seen the entry, because the pre-authorization inventory
/// reports a count only.
enum LegacyRescueRecoveryKind {
  /// Stored BIP39 words, which this app can restore from a recovery phrase.
  mnemonic,

  /// Stored raw seed bytes, which this app can display but has no verified
  /// path to restore. The final instructions stay unavailable.
  bytesOnly,
}

/// The adapter's verdict for one expected wallet.
///
/// The native reader returns every entry, including the ones it could not
/// decode, so an unreadable wallet keeps its place in the numbered list instead
/// of disappearing or turning the whole store into a failure. A store-level
/// read failure is still an [Err] from [LegacyRescuePort.inspect].
final class LegacyRescueWallet {
  final LegacyRescueWalletRef ref;

  /// Whether the adapter read a seed entry this rescue can reveal. An
  /// unreadable entry is independent of the others and cannot be read; its
  /// card offers support and a retry only.
  final bool isReadable;

  /// The safe recovery kind of a readable entry, or `null` while the entry has
  /// not been read yet. Never carries the seed itself.
  final LegacyRescueRecoveryKind? recovery;

  const LegacyRescueWallet({
    required this.ref,
    this.isReadable = true,
    this.recovery,
  });
}

/// A readable legacy seed, held by the adapter that produced it.
///
/// The handle has no getter for words, passphrase or bytes: a screen paints it
/// through [LegacyRescueSecretViewer], which the composition supplies from the
/// member that owns the sealed widget. The handle stops rendering once the
/// rescue adapter revokes the session it belongs to.
abstract interface class LegacyRescueSecret {
  /// Whether the adapter still considers this handle readable.
  bool get isCurrent;

  /// The safe recovery kind of this entry. Raw bytes are viewable but have no
  /// proven restore path in this app.
  LegacyRescueRecoveryKind get recovery;
}

/// What the previous install's storage means for this screen.
///
/// Exclusive, like the admission it stands for: only [LegacyRescueReady] opens
/// the PIN or backup view. Everything else is terminal on this screen.
sealed class LegacyRescueAdmission {
  const LegacyRescueAdmission();
}

enum LegacyRescueNotApplicableReason {
  /// No store and no trace of a previous install.
  freshInstall,

  /// A store in the current format; the normal upgrade path owns it.
  modernStore,
}

/// The rescue must not run. The shell routes out of it; a screen that still
/// receives this value fails closed to the ambiguous terminal state.
final class LegacyRescueNotApplicable extends LegacyRescueAdmission {
  final LegacyRescueNotApplicableReason reason;

  const LegacyRescueNotApplicable(this.reason);
}

enum LegacyRescueBlockedCause {
  /// A previous install left data but no readable secure store.
  storeMissing,

  /// The store mixes formats or holds markers this build cannot own.
  storeAmbiguous,
}

/// The rescue must not run and nothing may be deleted or uninstalled. Support
/// and a physical re-inspection only.
final class LegacyRescueBlocked extends LegacyRescueAdmission {
  final LegacyRescueBlockedCause cause;

  const LegacyRescueBlocked(this.cause);
}

/// A legacy store this rescue can read.
final class LegacyRescueReady extends LegacyRescueAdmission {
  /// Whether the previous install configured a PIN. A store without one is
  /// authorized without a comparison, never inferred from a failure.
  final bool pinRequired;

  /// The expected wallets, in display order, each with its own readability.
  /// No name, fingerprint or address is rendered: the screen numbers them.
  final List<LegacyRescueWallet> wallets;

  /// The native historical attempt budget's remaining cooldown as reported by
  /// the adapter. Displayed as-is; this feature never times it.
  final Duration pinLockout;

  const LegacyRescueReady({
    required this.pinRequired,
    required this.wallets,
    this.pinLockout = Duration.zero,
  });
}

/// Reads the previous install's seed storage and holds the rescue session.
///
/// The composition implements this over the member that owns the native
/// reader, mapping its failures into [LegacyRescueFailure] at this boundary.
/// Implementations must not let a stored PIN reach Dart: [authorize] receives
/// the entered value only for the duration of the call, and a wrong or locked
/// result is reported as a failure, never as stored state.
abstract interface class LegacyRescuePort {
  /// Classifies the previous install's storage without writing anything.
  ///
  /// Retryable: an [Err] leaves the store untouched and the user can ask
  /// again. A store that cannot be read is never reported as empty.
  @useResult
  Future<Result<LegacyRescueAdmission, LegacyRescueFailure>> inspect();

  /// Compares [pin] against the historical PIN inside the adapter.
  ///
  /// The value is ephemeral: implementations must not store it, log it or
  /// copy it into a failure. An accepted PIN authorizes reads until [revoke].
  @useResult
  Future<Result<void, LegacyRescueFailure>> authorize(String pin);

  /// Reads one readable wallet's stored secret after authorization.
  ///
  /// The adapter returns the sealed handle built from its `LegacySeedEntry`
  /// (words, passphrase and raw bytes). A failure is bounded to this wallet;
  /// missing raw bytes are not a failure, because the sealed viewer reveals
  /// them too. The handle never crosses the presentation boundary except into
  /// the sealed viewer.
  @useResult
  Future<Result<LegacyRescueSecret, LegacyRescueFailure>> readSecret(
    LegacyRescueWalletRef wallet,
  );

  /// Revokes the rescue session. Called when the app leaves the foreground and
  /// when the screen is disposed. Idempotent.
  @useResult
  Future<Result<void, LegacyRescueFailure>> revoke();
}

/// One authoritative reading of the legacy labels snapshot.
///
/// Only two safe values cross this boundary. [revision] is an opaque, locally
/// allocated token the adapter changes if and only if the validated BIP329
/// bytes differ from the previously captured snapshot. It is never a content
/// digest, a file path, label text or a count of attempts; a failed capture
/// leaves the last successful revision in place.
final class LegacyLabelsSnapshotStatus {
  /// How many annotations the snapshot holds. Zero resolves the labels gate
  /// without a file; a non-zero count is the only input to the save/verify
  /// flow. No label text.
  final int count;

  /// The adapter's opaque revision of the validated bytes.
  final int revision;

  const LegacyLabelsSnapshotStatus({
    required this.count,
    required this.revision,
  });

  @override
  bool operator ==(Object other) =>
      other is LegacyLabelsSnapshotStatus &&
      other.count == count &&
      other.revision == revision;

  @override
  int get hashCode => Object.hash(count, revision);
}

/// The authoritative annotations-only legacy labels snapshot.
///
/// A separate capability from the seed rescue on purpose: labels in the
/// plaintext legacy store are not protected by the historical PIN, and a
/// labels failure must never revoke seed access or its attestation.
abstract interface class LegacyLabelsSnapshotPort {
  /// Captures the snapshot's safe status: its annotation count and the opaque
  /// revision of its validated bytes.
  ///
  /// The adapter reads and validates the authoritative snapshot internally,
  /// compares the exact bytes with its previous successful capture, and keeps
  /// the previous revision when they are identical. A first capture gets a new
  /// revision. No content, digest or path crosses this boundary.
  @useResult
  Future<Result<LegacyLabelsSnapshotStatus, LegacyRescueFailure>> capture();
}

/// Writes the validated annotations-only export to a user-chosen file.
abstract interface class LegacyLabelsSavePort {
  /// `Ok` only when a file was written by the save picker. A dismissed picker
  /// is [LegacyRescueLabelsSaveCancelledFailure], never success.
  @useResult
  Future<Result<void, LegacyRescueFailure>> save();
}

/// Proves the user can reselect the exact saved labels document.
abstract interface class LegacyLabelsVerifyPort {
  /// `Ok` only after a byte-identical readback. Wrong, partial, cancelled and
  /// unreadable selections are retryable failures.
  @useResult
  Future<Result<void, LegacyRescueFailure>> verify();
}
