import 'package:meta/meta.dart';

import 'package:secrets/src/domain/session_authority.dart';

/// What a legacy seed was, as stored by the previous install.
///
/// The older build stored either BIP39 words with an optional passphrase or
/// raw seed bytes under `seed_<fingerprint>`. The rescue preserves the kind:
/// words are restored as words, and bytes are shown as their hex rather than
/// turned into a phrase.
enum LegacySeedKind { mnemonic, bytes }

/// One entry of the previous install's seed inventory.
///
/// The inventory is reported per wallet: a single entry the rescue cannot
/// honour does not hide the others, so its fingerprint is always known and a
/// readable seed beside it is still served.
sealed class LegacySeedEntry {
  /// The eight-hex-digit fingerprint the previous install filed this seed
  /// under. Display-only identity, as everywhere in this package.
  final String fingerprint;

  const LegacySeedEntry(this.fingerprint);
}

/// A seed the previous install stored, held by the package and never read out
/// through the capability.
///
/// The handle carries the material for this package's sealed view only. There
/// is no getter: as with `Secret`, the words reach a screen through the sealed
/// widget and never through the host's own code. A handle belongs to the
/// rescue that produced it and stops rendering once that rescue closes — the
/// scope it captured is no longer current.
final class LegacySeed extends LegacySeedEntry {
  final LegacySeedKind kind;

  final LegacySeedMaterial _material;
  final SessionScope _scope;

  @internal
  const LegacySeed.legacy(
    super.fingerprint,
    this.kind,
    this._material,
    this._scope,
  );

  /// Whether the rescue that produced this handle is still authorized.
  bool get isCurrent => _scope.isCurrent;
}

/// The stored value of [seed], for this package's sealed view only.
///
/// There is deliberately no getter on [LegacySeed] itself: a member is part of
/// the class wherever the class is exported, so a host holding a handle would
/// hold the words. This extension is exported only through the package's
/// internal domain barrel, and it answers `null` for a handle whose rescue
/// closed, so the one read of the material is also the liveness check.
@internal
extension LegacySeedSeal on LegacySeed {
  @internal
  LegacySeedMaterial? get sealedMaterial => isCurrent ? _material : null;
}

/// A seed-named entry the rescue could not honour.
///
/// Its stored value is not a legacy seed record, or it does not derive the
/// fingerprint it is filed under. The value is never kept, never shown and
/// never returned; only the fingerprint says which wallet needs another path.
final class UnreadableLegacySeed extends LegacySeedEntry {
  const UnreadableLegacySeed(super.fingerprint);
}

/// The stored value of one legacy seed, kept inside the package.
@internal
sealed class LegacySeedMaterial {
  const LegacySeedMaterial();
}

@internal
final class LegacyMnemonicMaterial extends LegacySeedMaterial {
  final List<String> words;
  final String? passphrase;

  @internal
  const LegacyMnemonicMaterial(this.words, this.passphrase);
}

@internal
final class LegacyBytesMaterial extends LegacySeedMaterial {
  final List<int> bytes;

  @internal
  const LegacyBytesMaterial(this.bytes);
}
