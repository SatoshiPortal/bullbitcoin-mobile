import 'package:swaps/src/util.dart';
import 'package:primitives/primitives.dart';

import 'auto_swap.dart';

part 'autoswap_failure.dart';

/// The swap engine's modeled failures — one sealed family, per the
/// project-wide error convention: variants carry typed data, the catch-all
/// carries only a `logMessage` that is logged at the boundary and never
/// shown to a user; translation lives in an app-side presentation
/// extension.
sealed class SwapsFailure extends Failure {
  const SwapsFailure([super.logMessage]);
}

/// Existing work still owns the resolver; no competing action was admitted.
final class SwapsBusyFailure extends SwapsFailure {
  const SwapsBusyFailure([super.logMessage]);
}

/// Current application policy refused a recovery broadcast.
final class SwapsAuthorizationFailure extends SwapsFailure {
  const SwapsAuthorizationFailure([super.logMessage]);
}

final class SwapsUnsupportedNetworkFailure extends SwapsFailure {
  const SwapsUnsupportedNetworkFailure();
}

final class SwapsInvalidServerFailure extends SwapsFailure {
  const SwapsInvalidServerFailure(super.logMessage);
}

final class SwapsInvalidAutoSwapSettingsFailure extends SwapsFailure {
  const SwapsInvalidAutoSwapSettingsFailure();
}

final class SwapsStorageFailure extends SwapsFailure {
  const SwapsStorageFailure([super.logMessage]);
}

enum SwapLockupIssue { receiveSwap, amountMismatch, unreadable }

final class SwapsInvalidLockupFailure extends SwapsFailure {
  final SwapLockupIssue issue;

  const SwapsInvalidLockupFailure(this.issue, [super.logMessage]);
}

/// No default bitcoin wallet seed is available to derive the swap master
/// key (watch-only, hardware-only or pre-onboarding wallet) — restore and
/// rescue cannot run.
final class SwapsMasterKeyUnavailableFailure extends SwapsFailure {
  const SwapsMasterKeyUnavailableFailure([super.logMessage]);
}

/// The backend knows the swap but could not rebuild it (skipped during
/// restore, or beyond the key gap limit).
final class SwapsNotRestorableFailure extends SwapsFailure {
  const SwapsNotRestorableFailure([super.logMessage]);
}

/// The refund's timelock has not passed yet; retrying later succeeds.
final class SwapsRefundNotFinalFailure extends SwapsFailure {
  const SwapsRefundNotFinalFailure([super.logMessage]);
}

/// The user's own chain server does not list Boltz's lockup yet, or lists it
/// unconfirmed when the claim waits for a confirmation: nothing was signed,
/// and the claim is tried again.
final class SwapsLockupNotVisibleFailure extends SwapsFailure {
  final bool awaitingConfirmation;

  const SwapsLockupNotVisibleFailure([super.logMessage])
    : awaitingConfirmation = false;

  const SwapsLockupNotVisibleFailure.awaitingConfirmation([super.logMessage])
    : awaitingConfirmation = true;
}

/// Boltz's lockup is spent by a confirmed transaction that is not our claim:
/// the claim can no longer be made and the swap was ended.
final class SwapsServerLockupSpentFailure extends SwapsFailure {
  const SwapsServerLockupSpentFailure([super.logMessage]);
}

/// No configured server (electrum or the swap backend) was reachable.
final class SwapsNetworkFailure extends SwapsFailure {
  const SwapsNetworkFailure([super.logMessage]);
}

/// The Boltz creation request itself failed: it got no answer, or Boltz
/// answered with a 5xx. The accepted fallback rule lets another provider take
/// the payment even though Boltz may have served the request. Only a failure
/// explicitly classified as a request outage during creation maps here; a raw
/// transport or server error raised anywhere else stays a
/// [SwapsNetworkFailure].
final class SwapsBoltzUnavailableFailure extends SwapsFailure {
  const SwapsBoltzUnavailableFailure([super.logMessage]);
}

/// Boltz may hold a swap for this payment: a non-outage creation failure left
/// its outcome unknown, or Boltz created the swap and the quote re-check or
/// local record that follows failed. A retry elsewhere could create a second
/// swap for the same payment, so this never falls back to another provider.
final class SwapsBoltzCreationUnconfirmedFailure extends SwapsFailure {
  const SwapsBoltzCreationUnconfirmedFailure([super.logMessage]);
}

/// Boltz answered and refused the request (any other 4xx). Nothing was
/// created and no funds moved.
final class SwapsBoltzRejectedFailure extends SwapsFailure {
  const SwapsBoltzRejectedFailure([super.logMessage]);
}

/// Boltz requires more time before the invoice expires.
final class SwapsInvoiceExpiryTooShortFailure
    extends SwapsBoltzRejectedFailure {
  const SwapsInvoiceExpiryTooShortFailure();
}

/// The amount is outside what Boltz currently accepts for this swap type.
final class SwapsAmountOutOfLimitsFailure extends SwapsFailure {
  final int minSat;
  final int maxSat;

  const SwapsAmountOutOfLimitsFailure({
    required this.minSat,
    required this.maxSat,
  });

  bool isBelowMinimum(int amountSat) => amountSat < minSat;
}

/// The catch-all. The raw reason lives in `logMessage` for diagnosis only.
final class SwapsUnexpectedFailure extends SwapsFailure {
  const SwapsUnexpectedFailure([super.logMessage]);
}

/// Maps a raw engine error to its modeled failure. The raw text goes into
/// `logMessage`; the boundary logs it, the UI never sees it.
SwapsFailure classifySwapsFailure(Object error) {
  if (error is SwapsFailure) return error;
  if (error is SwapAmbiguousIdentityException) {
    return const SwapsStorageFailure('swap id exists on both chains');
  }
  final message = error.toString();
  if (error is BoltzApiException && error.failedWith(lockupTimeoutKinds)) {
    return SwapsUnexpectedFailure(message);
  }
  if (error is BoltzApiException && error.failedWith(lockupUnderfundedKinds)) {
    return SwapsInvalidLockupFailure(SwapLockupIssue.amountMismatch, message);
  }
  final lower = message.toLowerCase();
  if (lower.contains('no default bitcoin wallet seed')) {
    return SwapsMasterKeyUnavailableFailure(message);
  }
  if (lower.contains('not returned by boltz restore') ||
      lower.contains('could not be rebuilt from restore')) {
    return SwapsNotRestorableFailure(message);
  }
  if (lower.contains('not yet final') || lower.contains('timelock')) {
    return SwapsRefundNotFinalFailure(message);
  }
  if (lower.contains('timed out') ||
      lower.contains('timeout') ||
      lower.contains('connection') ||
      lower.contains('refused') ||
      lower.contains('lookup') ||
      lower.contains('socket') ||
      lower.contains('electrum servers')) {
    return SwapsNetworkFailure(message);
  }
  return SwapsUnexpectedFailure(message);
}

/// Maps an error raised while creating a swap. Only an explicitly classified
/// [SwapCreationUnavailableException] earns [SwapsBoltzUnavailableFailure]; a
/// raw transport or server error seen outside that wrapper is a
/// [SwapsNetworkFailure], because it may have come from a preflight call that
/// never sent the creation request. Refusals, invoice expiry and amount limits
/// keep their own meaning; anything else goes through [classifySwapsFailure].
SwapsFailure classifySwapCreationFailure(Object error) {
  if (error is SwapCreationUnavailableException) {
    return SwapsBoltzUnavailableFailure(error.message);
  }
  if (error is SwapsAmountOutOfLimitsException) {
    return SwapsAmountOutOfLimitsFailure(
      minSat: error.minSat,
      maxSat: error.maxSat,
    );
  }
  if (error is SwapCreationUnconfirmedException) {
    return SwapsBoltzCreationUnconfirmedFailure(error.message);
  }
  if (error is SwapInProgressException) {
    return const SwapsBoltzRejectedFailure(
      'a swap for this payment is in progress',
    );
  }
  if (error is BoltzApiException) {
    if (error.isInvoiceExpiryTooShort) {
      return const SwapsInvoiceExpiryTooShortFailure();
    }
    if (isSwapCreationRefusal(error)) {
      return SwapsBoltzRejectedFailure(error.message);
    }
    if (error.isUnreachable) return SwapsNetworkFailure(error.message);
    return SwapsBoltzRejectedFailure(error.message);
  }
  return classifySwapsFailure(error);
}
