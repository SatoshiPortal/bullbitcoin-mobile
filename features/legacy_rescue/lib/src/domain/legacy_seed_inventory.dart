import 'package:meta/meta.dart';

import 'package:legacy_rescue/src/domain/legacy_seed.dart';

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
