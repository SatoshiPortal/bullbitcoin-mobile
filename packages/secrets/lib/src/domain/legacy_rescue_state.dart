/// What the rescue knows before it is authorized.
///
/// It says whether the previous install had a PIN and how long a cooldown has
/// left, never the PIN, its length or a hint about it.
library;

final class LegacyRescueState {
  /// Whether the previous install configured a PIN. A rescue with no PIN
  /// authorizes without a comparison; it is never a state the caller infers
  /// from a failure.
  final bool pinRequired;

  /// How many seed entries the previous store holds. A count only.
  final int seedCount;

  /// How long the historical attempt budget still refuses a comparison.
  final Duration retryAfter;

  const LegacyRescueState({
    required this.pinRequired,
    required this.seedCount,
    required this.retryAfter,
  });
}
