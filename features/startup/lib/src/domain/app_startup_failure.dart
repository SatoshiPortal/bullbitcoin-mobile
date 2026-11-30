import 'package:primitives/primitives.dart' show Failure;

/// Deliberately has no `AppStartupUnexpectedFailure` catch-all. Every
/// collaborator this feature calls is wrapped by one of its own use-cases, so
/// there is no unmapped path left for one to land on and an unconstructed
/// variant would just be dead code. A new startup step gets its own variant
/// here — not an untyped escape hatch on the state.
sealed class AppStartupFailure extends Failure {
  const AppStartupFailure([super.logMessage]);
}

final class AppStartupKeychainLockedFailure extends AppStartupFailure {
  const AppStartupKeychainLockedFailure([super.logMessage]);
}

/// The default wallets could not be read, or their seeds are missing.
final class AppStartupWalletCheckFailure extends AppStartupFailure {
  const AppStartupWalletCheckFailure([super.logMessage]);
}

/// A default wallet's metadata exists but the keystore, read in full, has no
/// seed under its fingerprint. Never a locked keystore: that one is
/// [AppStartupKeychainLockedFailure], transient, and waited out.
///
/// The way back is the user's backup: the failure screen offers to enter the
/// recovery phrase again, which is checked against [masterFingerprint].
final class AppStartupMissingDefaultSecretFailure extends AppStartupFailure {
  /// The wallet whose seed is gone. A fingerprint, never material.
  final String masterFingerprint;

  /// Bitcoin default selected in the active environment, when known.
  final String? walletId;

  const AppStartupMissingDefaultSecretFailure(
    this.masterFingerprint, {
    this.walletId,
  }) : super(masterFingerprint);
}

/// The recovery phrase entered to restore a missing default secret belongs to
/// another wallet.
final class AppStartupRestoreMismatchFailure extends AppStartupFailure {
  const AppStartupRestoreMismatchFailure([super.logMessage]);
}

/// The recovery phrase could not be stored again.
final class AppStartupRestoreFailure extends AppStartupFailure {
  const AppStartupRestoreFailure([super.logMessage]);
}

/// Clearing data left behind by a previous install failed.
final class AppStartupResetFailure extends AppStartupFailure {
  const AppStartupResetFailure([super.logMessage]);
}

/// The PIN state could not be read. Lifted from the app_unlock feature's
/// failure at the boundary, so this feature never holds a foreign type.
final class AppStartupPinCheckFailure extends AppStartupFailure {
  const AppStartupPinCheckFailure([super.logMessage]);
}

/// Why the wallet storage cannot be read. Only conditions of the stored data
/// itself; a locked keystore, contention or an unsupported schema never reach
/// this type.
enum InventoryRecoveryCause { unreadable, keyLost, missingAfterAdmission }

/// The storage that holds the wallets was admitted before but can no longer be
/// read. Blocks startup: nothing is opened, replaced or erased, and the user
/// can retry, reach support or quit.
final class InventoryRecoveryRequired extends AppStartupFailure {
  final InventoryRecoveryCause cause;

  const InventoryRecoveryRequired(this.cause)
    : super('inventory storage unreadable');
}

/// Everything the terminal, pre-initialization legacy rescue can fail with.
///
/// A branch of this feature's single sealed family, not a second root: the
/// startup switches that must stay exhaustive cover it once, while
/// `LegacyRescueFailureL10n` switches over this branch alone. The ports the
/// rescue receives from composition map another member's failures into these
/// variants at the boundary, so no foreign type reaches this feature.
///
/// It carries the one catch-all the rest of this file deliberately avoids: the
/// rescue ports are cross-member adapters supplied by composition, and an
/// exception they throw must become the support state, never an unhandled
/// crash on the only screen a cohort with unreadable storage can reach.
sealed class LegacyRescueFailure extends AppStartupFailure {
  const LegacyRescueFailure([super.logMessage]);
}

/// The saved legacy store could not be read at all. Terminal: support and a
/// physical re-inspection only, never a first-install or restore offer.
final class LegacyRescueStoreUnreadableFailure extends LegacyRescueFailure {
  const LegacyRescueStoreUnreadableFailure() : super('legacy store unreadable');
}

/// The store was read but is not in a state this build can interpret safely:
/// a mixed format, a contradictory marker, an unsupported schema, or an
/// expected inventory that changed under the session. Terminal, like
/// [LegacyRescueStoreUnreadableFailure].
final class LegacyRescueStoreAmbiguousFailure extends LegacyRescueFailure {
  const LegacyRescueStoreAmbiguousFailure() : super('legacy store ambiguous');
}

/// The historical PIN was refused.
///
/// The native check reports no attempt count, so the adapter must not invent
/// one; the screen shows a fixed retry message and any real cooldown arrives
/// through [LegacyRescuePinLockedFailure].
final class LegacyRescuePinRejectedFailure extends LegacyRescueFailure {
  const LegacyRescuePinRejectedFailure() : super('rescue pin rejected');
}

/// The historical PIN check is in its cooldown. [remainingSeconds] is the
/// native throttle's remaining time, displayed as reported and never timed
/// here.
final class LegacyRescuePinLockedFailure extends LegacyRescueFailure {
  final int remainingSeconds;

  const LegacyRescuePinLockedFailure(this.remainingSeconds)
    : super('rescue pin locked');
}

/// The PIN check itself could not run: a detached engine, a locked keychain or
/// a native reader that refused. Not evidence about the PIN or the data.
final class LegacyRescuePinUnavailableFailure extends LegacyRescueFailure {
  const LegacyRescuePinUnavailableFailure() : super('rescue pin unavailable');
}

/// One sealed secret could not be read after the store was admitted and the
/// session authorized. Bounded to that wallet.
final class LegacyRescueSecretUnreadableFailure extends LegacyRescueFailure {
  const LegacyRescueSecretUnreadableFailure()
    : super('rescue secret unreadable');
}

/// The user dismissed the save picker, so no file was written.
final class LegacyRescueLabelsSaveCancelledFailure extends LegacyRescueFailure {
  const LegacyRescueLabelsSaveCancelledFailure()
    : super('rescue labels save cancelled');
}

/// The annotations-only export could not be built or written.
final class LegacyRescueLabelsUnavailableFailure extends LegacyRescueFailure {
  const LegacyRescueLabelsUnavailableFailure()
    : super('rescue labels unavailable');
}

/// The authoritative legacy labels snapshot could not be read. The seed rescue
/// stays usable: this failure is bounded to the labels section.
final class LegacyRescueLabelsSnapshotUnavailableFailure
    extends LegacyRescueFailure {
  const LegacyRescueLabelsSnapshotUnavailableFailure()
    : super('rescue labels snapshot unavailable');
}

/// The user dismissed the readback picker.
final class LegacyRescueLabelsVerifyCancelledFailure
    extends LegacyRescueFailure {
  const LegacyRescueLabelsVerifyCancelledFailure()
    : super('rescue labels verify cancelled');
}

/// The reselected file is not the exported labels file.
final class LegacyRescueLabelsWrongFileFailure extends LegacyRescueFailure {
  const LegacyRescueLabelsWrongFileFailure()
    : super('rescue labels wrong file');
}

/// The reselected file exists but could not be read.
final class LegacyRescueLabelsFileUnreadableFailure
    extends LegacyRescueFailure {
  const LegacyRescueLabelsFileUnreadableFailure()
    : super('rescue labels file unreadable');
}

/// The reselected file is truncated or otherwise incomplete.
final class LegacyRescueLabelsPartialFileFailure extends LegacyRescueFailure {
  const LegacyRescueLabelsPartialFileFailure()
    : super('rescue labels partial file');
}

/// The labels changed on the device after a verified export, so the earlier
/// readback no longer covers what is stored.
final class LegacyRescueLabelsOutdatedFailure extends LegacyRescueFailure {
  const LegacyRescueLabelsOutdatedFailure() : super('rescue labels outdated');
}

/// An adapter threw. The screen shows its generic localized message and the
/// support action; the raw exception never reaches the UI or a log line.
final class LegacyRescueUnexpectedFailure extends LegacyRescueFailure {
  const LegacyRescueUnexpectedFailure() : super('rescue unexpected');
}
