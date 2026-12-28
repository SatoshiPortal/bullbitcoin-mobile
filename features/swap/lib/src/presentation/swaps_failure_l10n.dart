import '../swap_l10n.dart';

import 'package:flutter/widgets.dart';
import 'package:swaps/swaps.dart';

extension SwapsFailureL10n on SwapsFailure {
  String toTranslated(BuildContext context) => switch (this) {
    SwapsMasterKeyUnavailableFailure() =>
      context.loc.swapsFailureMasterKeyUnavailable,
    SwapsNotRestorableFailure() => context.loc.swapsFailureNotRestorable,
    SwapsRefundNotFinalFailure() => context.loc.swapsFailureRefundNotFinal,
    SwapsNetworkFailure() ||
    SwapsBoltzUnavailableFailure() => context.loc.swapsFailureNetwork,
    SwapsBoltzCreationUnconfirmedFailure() ||
    SwapsBoltzRejectedFailure() ||
    SwapsAmountOutOfLimitsFailure() => context.loc.swapsFailureUnexpected,

    // Never `logMessage`: the raw reason is logged at the boundary and is
    // never fit to show a user.
    SwapsBusyFailure() ||
    SwapsLockupNotVisibleFailure() ||
    SwapsServerLockupSpentFailure() ||
    SwapsAuthorizationFailure() ||
    SwapsUnsupportedNetworkFailure() ||
    SwapsInvalidServerFailure() ||
    SwapsInvalidAutoSwapSettingsFailure() ||
    SwapsInvalidLockupFailure() ||
    SwapsStorageFailure() ||
    SwapsUnexpectedFailure() ||
    AutoswapFailure() => context.loc.swapsFailureUnexpected,
  };
}
