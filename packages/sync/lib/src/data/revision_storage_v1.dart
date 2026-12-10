import '../domain/wallet_key.dart';
import '../domain/wallet_revision.dart';

/// Sync-owned v1 persistence codec for opaque [WalletRevision] and
/// [WalletLifecycleToken] values.
///
/// Decoded values represent unverified expectations that must still be checked
/// under writer admission; decoding never grants authorization.
abstract final class WalletRevisionStorageV1 {
  static ({int generation, int revision}) encode(WalletRevision revision) =>
      internalWalletRevisionNumbers(revision);

  static WalletRevision decode({
    required WalletKey key,
    required int generation,
    required int revision,
  }) {
    if (generation < 0) {
      throw ArgumentError.value(
        generation,
        'generation',
        'Generation must be non-negative',
      );
    }
    if (revision < 0) {
      throw ArgumentError.value(
        revision,
        'revision',
        'Revision must be non-negative',
      );
    }
    return internalWalletRevision(
      key: key,
      generation: generation,
      revision: revision,
    );
  }

  static int encodeLifecycle(WalletLifecycleToken token) =>
      internalWalletLifecycleGeneration(token);

  static WalletLifecycleToken decodeLifecycle({
    required WalletKey key,
    required int generation,
  }) {
    if (generation < 0) {
      throw ArgumentError.value(
        generation,
        'generation',
        'Generation must be non-negative',
      );
    }
    return internalWalletLifecycleToken(key: key, generation: generation);
  }

  /// Canonical `'generation:revision'` string token for background queue storage.
  static String token(WalletRevision revision) {
    final numbers = internalWalletRevisionNumbers(revision);
    return '${numbers.generation}:${numbers.revision}';
  }
}
