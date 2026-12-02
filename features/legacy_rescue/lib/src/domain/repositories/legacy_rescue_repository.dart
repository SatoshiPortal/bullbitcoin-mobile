import 'package:meta/meta.dart';
import 'package:primitives/primitives.dart';
import 'package:legacy_rescue/src/domain/legacy_rescue_failure.dart';

/// What the previous install's storage means for this screen.
///
/// Exclusive, like the admission it stands for: only [LegacyRescueReady] shows
/// a PIN gate or a wallet card, and [LegacyRescueBlocked] is terminal. A read
/// that failed is neither: it is a failure, which the user may retry.
sealed class LegacyRescueAdmission {
  const LegacyRescueAdmission();
}

/// A legacy store this build can read.
final class LegacyRescueReady extends LegacyRescueAdmission {
  /// Whether the previous install configured a PIN. A store without one is
  /// revealed without a comparison, never inferred from a failure.
  final bool pinRequired;

  /// How many recovery phrases the previous store holds. A count only.
  final int seedCount;

  /// How long the historical attempt budget still refuses a comparison, as
  /// reported by the reader. Displayed as-is; this feature never times it.
  final Duration pinLockout;

  const LegacyRescueReady({
    required this.pinRequired,
    required this.seedCount,
    this.pinLockout = Duration.zero,
  });
}

/// The store was read and holds nothing this rescue can show. Terminal: the
/// two safety sentences and the support action, never a restore or a delete
/// offer.
final class LegacyRescueBlocked extends LegacyRescueAdmission {
  const LegacyRescueBlocked();
}

/// One recovery phrase of the previous install, held by the adapter.
///
/// There is no getter for the words. The composition paints the handle through
/// the sealed view the member that owns it supplies, and the host can place
/// that view but cannot read its text. [hasPassphrase] says the words alone are
/// not enough without carrying the passphrase or any part of it.
///
/// A handle belongs to the rescue that produced it and stops being current as
/// soon as that rescue closes, so a card rebuilt after the lock renders nothing.
abstract interface class LegacyRescuePhrase {
  /// Whether restoring this wallet also needs a passphrase.
  bool get hasPassphrase;

  /// Whether the rescue that produced this handle is still open.
  bool get isCurrent;
}

/// Everything one accepted reveal found, and what it could not read.
///
/// The rule that decides whether the user may be told to uninstall lives here:
/// it needs every wallet of the previous install read and every phrase shown.
final class LegacyRescueBackup {
  /// The recovery phrases that were read, in display order.
  final List<LegacyRescuePhrase> phrases;

  /// Wallets the store names whose recovery phrase could not be read.
  final int unreadableWallets;

  /// Whether part of the store could not be opened at all, so it may hold
  /// wallets that are not even counted.
  final bool mayMissWallets;

  const LegacyRescueBackup({
    required this.phrases,
    this.unreadableWallets = 0,
    this.mayMissWallets = false,
  });

  const LegacyRescueBackup.none() : this(phrases: const []);

  /// Whether the reveal found nothing at all, which is a read that failed and
  /// never a backup to act on.
  bool get isEmpty =>
      phrases.isEmpty && unreadableWallets == 0 && !mayMissWallets;

  /// Whether every wallet of the previous install is among [phrases].
  bool get isComplete =>
      phrases.isNotEmpty && unreadableWallets == 0 && !mayMissWallets;

  /// Whether the user may be told to uninstall, once [phrasesShown] of the
  /// phrases have been on screen.
  bool allowsReinstall({required int phrasesShown}) =>
      isComplete && phrasesShown >= phrases.length;
}

/// Reads the previous install's recovery phrases behind the historical PIN.
///
/// The composition implements this over the member that owns the native
/// reader, mapping its failures into [LegacyRescueFailure] at this boundary.
/// Implementations must not let a stored PIN reach Dart: [reveal] receives the
/// entered value only for the duration of the call.
abstract interface class LegacyRescueRepository {
  /// Classifies the store and prepares its historical attempt budget once.
  ///
  /// The count and the PIN requirement come back without decrypting a seed. A
  /// store that cannot be read is never reported as blocked with no data, and
  /// an unreadable previous install is never reported as a fresh one.
  @useResult
  Future<Result<LegacyRescueAdmission, LegacyRescueFailure>> open();

  /// Submits the historical PIN and returns the recovery phrases it protects.
  ///
  /// Every call needs the PIN again; there is no grant to replay. A wrong or
  /// locked PIN is a failure, never stored state, and a store without a PIN is
  /// revealed with an empty one. The entered value is ephemeral.
  @useResult
  Future<Result<LegacyRescueBackup, LegacyRescueFailure>> reveal(String pin);

  /// Ends the rescue session. Idempotent; handles stop being current on the
  /// first call, whether or not the native side answers.
  @useResult
  Future<Result<void, LegacyRescueFailure>> close();
}
