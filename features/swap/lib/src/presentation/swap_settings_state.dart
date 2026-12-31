part of 'swap_settings_cubit.dart';

@freezed
abstract class SwapSettingsState with _$SwapSettingsState {
  const factory SwapSettingsState({
    @Default(false) bool loaded,
    @Default(SwapRouteOverride.boltz) SwapRouteOverride routeOverride,
    @Default(SwapServer.mainnetDefault) SwapServer swapServer,
    NetworkEnv? swapServerEnvironment,
    @Default(ZeroConfPolicy()) ZeroConfPolicy zeroConf,
    @Default(false) bool saving,
    @Default(false) bool developerMode,
    SwapsFailure? failure,
  }) = _SwapSettingsState;
  const SwapSettingsState._();

  bool get canEditSwapServer =>
      loaded &&
      (swapServerEnvironment == NetworkEnv.mainnet ||
          swapServerEnvironment == NetworkEnv.testnet);

  bool get isDefaultSwapServer => switch (swapServerEnvironment) {
    NetworkEnv.mainnet => swapServer.host == SwapServer.mainnetDefault.host,
    NetworkEnv.testnet => swapServer.host == SwapServer.testnetDefault.host,
    _ => false,
  };
}
