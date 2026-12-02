import 'package:primitives/primitives.dart';

/// Everything the terminal legacy rescue can fail with.
///
/// One sealed family for the whole member: the reader that cannot open the
/// previous install's encrypted store and the terminal screen that shows the
/// result are two halves of the same rescue, and a caller that switches over
/// [LegacyRescueFailure] has one vocabulary to handle.
///
/// Two groups live inside it, and the adapter between them is the only place
/// they meet:
///
/// * the **reader** variants ([LegacyStoreUnavailableFailure],
///   [LegacySeedUnreadableFailure], [LegacyPinRejectedFailure],
///   [LegacyPinLockedFailure], [LegacyRescueThrottleUnavailableFailure],
///   [LegacyRescueNotAuthorizedFailure], [LegacyRescueUnavailableFailure]) are
///   raised below the native channel and describe what happened to the store;
/// * the **screen** variants ([LegacyRescueStoreUnreadableFailure],
///   [LegacyRescueStoreAmbiguousFailure], [LegacyRescuePinRejectedFailure],
///   [LegacyRescuePinLockedFailure], [LegacyRescuePinUnavailableFailure],
///   [LegacyRescueUnexpectedFailure]) are what the terminal flow models, with
///   the cooldown already converted to whole seconds.
///
/// A reader variant never reaches the screen: `LegacyRescueRepositoryImpl` maps it at
/// its own boundary. The presentation extension still answers for them, so the
/// sealed switch stays exhaustive and a misuse shows the generic support
/// message instead of a developer string.
sealed class LegacyRescueFailure extends Failure {
  const LegacyRescueFailure([super.logMessage]);
}

// ------------------------------------------------------------------- reader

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

/// A stored seed entry could not be honoured: its value is not a BIP39
/// mnemonic, or it does not derive the fingerprint it is filed under.
///
/// The whole reveal is refused rather than dropping that wallet: a list that
/// silently omitted a seed would look like a complete backup.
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

/// The native rescue is not present in this build or platform, or its engine
/// went away between calls. Nothing was read.
final class LegacyRescueUnavailableFailure extends LegacyRescueFailure {
  const LegacyRescueUnavailableFailure() : super('legacy rescue unavailable');
}

// ------------------------------------------------------------------- screen

/// The saved legacy store could not be read at all. Terminal: the two safety
/// sentences and support, never a first-install or restore offer.
final class LegacyRescueStoreUnreadableFailure extends LegacyRescueFailure {
  const LegacyRescueStoreUnreadableFailure() : super('legacy store unreadable');
}

/// The store was read but is not in a state this build can interpret safely: a
/// cipher layout it does not read, a mixed format, a changed snapshot or a
/// recovery phrase that is not one this rescue may serve. Terminal, like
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
/// an attempt budget that could not be read or committed. Not evidence about
/// the PIN or the data.
final class LegacyRescuePinUnavailableFailure extends LegacyRescueFailure {
  const LegacyRescuePinUnavailableFailure() : super('rescue pin unavailable');
}

/// An adapter threw. The screen shows its generic localized message and the
/// support action; the raw exception never reaches the UI or a log line.
final class LegacyRescueUnexpectedFailure extends LegacyRescueFailure {
  const LegacyRescueUnexpectedFailure() : super('rescue unexpected');
}
