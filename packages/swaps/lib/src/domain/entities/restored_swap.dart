import 'package:primitives/primitives.dart' show NetworkEnv;
import 'package:swaps/src/domain/entities/swap.dart';

enum RestoredSwapKind { lightningSend, lightningReceive, crossChain }

/// A swap returned by the Boltz restore endpoints, identified by its Boltz id.
class RestoredSwap {
  final NetworkEnv? environment;
  final String id;
  final RestoredSwapKind kind;

  /// Boltz swap status mapped to the app's status, for display.
  final SwapStatus status;

  /// True when on-chain funds are locked and not yet claimed/refunded — i.e. the
  /// swap can still be rescued (claimed or refunded). Drives whether the row is
  /// actionable; resolved/never-funded swaps are not. Boltz's verdict, with a
  /// safety floor: a chain swap in a `*.refunded` status stays rescuable
  /// because that status only proves Boltz refunded its own lockup.
  final bool recoverable;

  /// On-chain amount locked in the swap, in sats.
  final int amountSat;
  final DateTime createdAt;

  /// Boltz asset symbols, e.g. "BTC" / "L-BTC". Drive which chain a rescue
  /// claims/refunds onto.
  final String fromAsset;
  final String toAsset;

  const RestoredSwap({
    this.environment,
    required this.id,
    required this.kind,
    required this.status,
    required this.recoverable,
    required this.amountSat,
    required this.createdAt,
    required this.fromAsset,
    required this.toAsset,
  });

  /// Whether the on-chain side this rescue acts on is Liquid (vs Bitcoin).
  /// Lightning swaps act on their on-chain leg; a chain claim lands on [toAsset],
  /// a chain refund returns on [fromAsset].
  bool get actsOnLiquid => switch (kind) {
    RestoredSwapKind.lightningSend => fromAsset == 'L-BTC',
    RestoredSwapKind.lightningReceive => toAsset == 'L-BTC',
    RestoredSwapKind.crossChain =>
      isRefundAction ? fromAsset == 'L-BTC' : toAsset == 'L-BTC',
  };

  /// A swap whose funds come back to us (refund) vs are claimed forward.
  ///
  /// Refund vs claim is a state property, not an asset one: the same chain-swap
  /// pair claims forward while the swap is live and refunds once it can no
  /// longer complete. Failed, expired and refunded are all possible refund
  /// cases — the last because `transaction.refunded` means boltz refunded its
  /// OWN lockup, signalling us to refund ours. We let the user attempt the
  /// refund to a wallet on the chain their lockup is on; if the lockup is
  /// already gone the on-chain refund fails (no UTXO), which is how we learn it
  /// was resolved.
  bool get isRefundAction =>
      status == SwapStatus.failed ||
      status == SwapStatus.expired ||
      status == SwapStatus.refunded;

  /// Whether rescuing this swap claims the provider's lockup, which needs an
  /// amount the user confirmed.
  bool get claimsProviderLockup =>
      kind != RestoredSwapKind.lightningSend && !isRefundAction;

  /// The provider lockup a rescue claims against: the amount seen on the
  /// user's own chain server when one was read, or else the amount the
  /// provider reported. Null when the rescue claims nothing or neither is
  /// known.
  int? expectedLockupSat({required int? seenOnChainSat}) {
    if (!claimsProviderLockup) return null;
    return seenOnChainSat ?? (amountSat > 0 ? amountSat : null);
  }
}

enum RescueAmountCheck { ok, short, unverified }

/// What the user's own chain server shows locked for a swap being rescued.
class RescueLockupAmounts {
  /// The provider's lockup, the output the rescue would claim.
  final int? providerLockupSat;

  /// Our own lockup of a chain swap.
  final int? ownLockupSat;

  const RescueLockupAmounts({this.providerLockupSat, this.ownLockupSat});

  /// Judges the amount a rescue would claim against: the provider lockup
  /// seen on chain, or else [statedSat], what the provider reported. A chain
  /// swap is compared with our own lockup and cannot be judged without it; a
  /// Lightning receive has only [statedSat] to compare with.
  RescueAmountCheck check({required int statedSat, required bool isChainSwap}) {
    final claimed = providerLockupSat ?? (statedSat > 0 ? statedSat : null);
    if (claimed == null) return RescueAmountCheck.ok;
    final own = ownLockupSat;
    if (own != null) {
      return (own - claimed) * 100 > own * SwapFeePercent.highTotalFeePercent
          ? RescueAmountCheck.short
          : RescueAmountCheck.ok;
    }
    if (isChainSwap) return RescueAmountCheck.unverified;
    return claimed < statedSat ? RescueAmountCheck.short : RescueAmountCheck.ok;
  }
}

/// A restored swap paired with whether it is already stored locally.
class RestorableSwap {
  final RestoredSwap swap;
  final bool existsLocally;

  /// True when the local row exists but records no on-chain resolution we
  /// can trust (no proven claim/refund txid): the swap is stored yet stuck,
  /// so a rescue must still be offered. A local row can lie about being
  /// settled — the old vout-0 outspend recovery stamped Boltz's own refund
  /// as our claim and wedged swaps as `completed` — so "exists locally"
  /// alone must not hide the rescue.
  final bool locallyUnresolved;

  const RestorableSwap({
    required this.swap,
    required this.existsLocally,
    this.locallyUnresolved = false,
  });

  /// Actionable here: on-chain funds locked & unresolved
  /// ([RestoredSwap.recoverable]) and either not imported locally or
  /// imported but stuck ([locallyUnresolved]). Drives the
  /// pending-vs-completed display and whether a rescue can be attempted.
  bool get isRescuable =>
      swap.recoverable && (!existsLocally || locallyUnresolved);
}
