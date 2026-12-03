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

  /// Whether the reveal named no wallet at all, which is a read that failed
  /// and never a backup to act on.
  bool get isEmpty => phrases.isEmpty && unreadableWallets == 0;

  /// Whether every wallet of the previous install is among [phrases].
  bool get isComplete =>
      phrases.isNotEmpty && unreadableWallets == 0 && !mayMissWallets;

  /// Whether the user may be told to uninstall, once [phrasesShown] of the
  /// phrases have been on screen.
  bool allowsReinstall({required int phrasesShown}) =>
      isComplete && phrasesShown >= phrases.length;
}
