import 'package:swaps/swaps.dart';
import 'package:primitives/primitives.dart';
import 'package:meta/meta.dart';

class SaveAutoswapSettingsUsecase {
  final AutoSwapSettings _autoSwapSettings;

  const SaveAutoswapSettingsUsecase(this._autoSwapSettings);

  /// Refuses settings the entity rejects, then writes them to [network].
  ///
  /// The network is required and never re-read from the environment: the caller
  /// writes the settings of the form it showed, so a switch between loading and
  /// saving cannot store one network's thresholds or recipient wallet under
  /// another's network.
  ///
  /// Validating here rather than in the caller means no future caller can
  /// persist settings that break the rules.
  @useResult
  Future<Result<void, AutoswapFailure>> execute(
    AutoSwap settings, {
    required LiquidNetwork network,
  }) async {
    final violation = settings.violation;
    if (violation != null) return Err(_failureFor(violation));

    return (await _autoSwapSettings.saveAutoSwap(
      settings,
      network: network,
    )).mapErr(
      (failure) => switch (failure) {
        SwapsUnsupportedNetworkFailure() =>
          const AutoswapUnsupportedNetworkFailure(),
        _ => AutoswapSettingsSaveFailure(failure.logMessage),
      },
    );
  }

  AutoswapFailure _failureFor(AutoSwapSettingsViolation violation) =>
      switch (violation) {
        AutoSwapSettingsViolation.recipientWalletMissing =>
          const AutoswapRecipientWalletRequiredFailure(),
        AutoSwapSettingsViolation.balanceThresholdTooLow =>
          const AutoswapBalanceThresholdTooLowFailure(
            AutoSwap.minimumBalanceThresholdSats,
          ),
        AutoSwapSettingsViolation.triggerBalanceTooLow =>
          const AutoswapTriggerBalanceTooLowFailure(),
        AutoSwapSettingsViolation.feeThresholdTooHigh =>
          const AutoswapFeeThresholdTooHighFailure(
            AutoSwap.maximumFeeThresholdPercent,
          ),
      };
}
