import 'package:meta/meta.dart';

/// Whether one reveal's handles may still be painted.
///
/// The rescue revokes its scope when it closes, so a handle it handed out stops
/// rendering without the widget needing to know which rescue produced it.
@internal
final class LegacySeedScope {
  bool _live = true;

  @internal
  LegacySeedScope();

  bool get isCurrent => _live;

  @internal
  void revoke() => _live = false;
}

/// One wallet of the previous install, held by this package.
///
/// Only a BIP39 mnemonic is carried: the words and whether the wallet also
/// needs a passphrase. The passphrase itself is not kept — a wallet that has
/// one is reported so the card can say the words alone are not enough, and its
/// value never enters this type.
///
/// There is no getter for the words. As with `Secret`, the phrase reaches a
/// screen through the sealed view and never through the host's own code. A
/// handle belongs to the rescue that produced it and stops rendering once that
/// rescue closes.
final class LegacySeed {
  /// The eight-hex-digit fingerprint the previous install filed this seed
  /// under. Identity only: it is never displayed, and it is not a hint about
  /// the words.
  final String fingerprint;

  /// Whether restoring this wallet also needs a passphrase.
  ///
  /// The words alone are not enough in that case; the flag says so without
  /// carrying the passphrase or any part of it.
  final bool hasPassphrase;

  final List<String> _words;
  final LegacySeedScope _scope;

  @internal
  const LegacySeed.legacy(
    this.fingerprint,
    this.hasPassphrase,
    this._words,
    this._scope,
  );

  /// Whether the rescue that produced this handle is still open.
  bool get isCurrent => _scope.isCurrent;
}

/// The words of [seed], for this package's sealed view only.
///
/// There is deliberately no getter on [LegacySeed] itself: a member is part of
/// the class wherever the class is exported, so a host holding a handle would
/// hold the words. This extension is exported only through the package's
/// internal domain barrel, and it answers `null` for a handle whose rescue
/// closed, so the one read of the words is also the liveness check.
@internal
extension LegacySeedSeal on LegacySeed {
  @internal
  List<String>? get sealedWords => isCurrent ? _words : null;
}

/// What one accepted reveal found in the previous install's storage.
///
/// A wallet that could not be read is never a [LegacySeed]: it is counted in
/// [unreadableWallets], and a store whose entries could not all be named sets
/// [mayMissWallets], so a partial list cannot be taken for the whole one.
final class LegacySeedInventory {
  final List<LegacySeed> seeds;

  /// Wallets the store names whose recovery phrase could not be read.
  final int unreadableWallets;

  /// Whether part of the store could not be opened at all, so it may hold
  /// wallets this inventory does not even count.
  final bool mayMissWallets;

  @internal
  const LegacySeedInventory({
    required this.seeds,
    this.unreadableWallets = 0,
    this.mayMissWallets = false,
  });
}
