/// Which rule a set of autoswap settings breaks, in the order they are checked.
enum ArkAutoswapViolation { targetTooLow, triggerTooLow, feeInvalid }

/// The user's choice for moving a large Ark balance to Bitcoin. The amounts and rules are those of the Liquid autoswap; the two are stored and changed separately.
final class ArkAutoswapSettings {
  /// Below this a transfer would move less than it is worth in fees. With a trigger of at least twice the target, the excess over the target is never smaller.
  static const minimumTransferSats = 50000;
  static const maximumFeePercent = 10.0;

  /// Only VTXOs this close to expiry are moved: leaving Ark costs less the closer they are. About seven days.
  static const expiryWindowBlocks = 1008;

  final bool enabled;

  /// The spendable balance from which a transfer is made.
  final int triggerSats;

  /// The balance a transfer never goes below.
  final int targetSats;

  /// The most a transfer may cost, in percent of what arrives.
  final double maxFeePercent;

  /// The receiving Bitcoin wallet; null is the Secure Bitcoin wallet the Ark account belongs to.
  final String? recipientWalletId;

  const ArkAutoswapSettings({
    required this.enabled,
    this.triggerSats = 500000,
    this.targetSats = 250000,
    this.maxFeePercent = 3,
    this.recipientWalletId,
  });

  ArkAutoswapViolation? get violation {
    if (targetSats < minimumTransferSats) {
      return ArkAutoswapViolation.targetTooLow;
    }
    if (triggerSats < 2 * targetSats) return ArkAutoswapViolation.triggerTooLow;
    if (!(maxFeePercent > 0 && maxFeePercent <= maximumFeePercent)) {
      return ArkAutoswapViolation.feeInvalid;
    }
    return null;
  }

  bool get active => enabled && violation == null;

  bool allowsFee({required BigInt fee, required BigInt net}) =>
      fee * BigInt.from(10000) <=
      net * BigInt.from((maxFeePercent * 100).round());

  ArkAutoswapSettings withEnabled(bool enabled) => ArkAutoswapSettings(
    enabled: enabled,
    triggerSats: triggerSats,
    targetSats: targetSats,
    maxFeePercent: maxFeePercent,
    recipientWalletId: recipientWalletId,
  );
}

/// The one receiving address in use. Kept across passes so that a refused transfer does not use up a new address each time.
final class ArkAutoswapTransfer {
  final String walletId;
  final String address;

  /// Set before the transfer is submitted, cleared once its outcome is known.
  final String? operationId;
  const ArkAutoswapTransfer({
    required this.walletId,
    required this.address,
    this.operationId,
  });
}

/// A Bitcoin wallet offered as the receiving wallet. A null [name] is the Secure Bitcoin wallet.
typedef ArkAutoswapWallet = ({String id, String? name});
