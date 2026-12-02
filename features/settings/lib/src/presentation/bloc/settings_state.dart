part of 'settings_cubit.dart';

@freezed
sealed class SettingsState with _$SettingsState {
  const factory SettingsState({
    SettingsEntity? storedSettings,
    PayjoinPolicy? payjoinPolicy,
    String? appVersion,
    // Whether the Silent Payments wallet is set up (gated + sentinel-aware),
    // read through the SP facade. Drives the wallet-settings SP setup/settings
    // entry, so the screen reads it here instead of the WalletBloc.
    @Default(false) bool isSpWalletSetup,
    // Held by Exchange, not by the stored settings; null until the read ends.
    String? exchangeTestnetBasicAuthUsername,
    String? exchangeTestnetBasicAuthPassword,
    SettingsFailure? failure,
  }) = _SettingsState;
  const SettingsState._();

  Environment? get environment => storedSettings?.environment;
  BitcoinUnit? get bitcoinUnit => storedSettings?.bitcoinUnit;
  Language? get language => storedSettings?.language;
  String? get currencyCode => storedSettings?.currencyCode;
  bool? get hideAmounts => storedSettings?.hideAmounts;
  bool? get isSuperuser => storedSettings?.isSuperuser;
  bool? get isDevModeEnabled => storedSettings?.isDevModeEnabled;
  bool get isErrorReportingEnabled =>
      storedSettings?.isErrorReportingEnabled ?? false;
  bool get screenCaptureProtectionEnabled =>
      storedSettings?.screenCaptureProtectionEnabled ?? true;
  bool get showPaymentAnimations =>
      storedSettings?.showPaymentAnimations ?? true;

  /// Off until the policy loads, as the payjoin gates treat a missing policy.
  bool isPayjoinEnabled(PayjoinAction action) =>
      payjoinPolicy?.allows(action) ?? false;

  /// Whether any switch keeps payjoin in use, which is when its advanced
  /// settings matter.
  bool get isAnyPayjoinEnabled => payjoinPolicy?.anyEnabled ?? false;
  int get payjoinMinAmountSat =>
      payjoinPolicy?.minimumAmount.value.toInt() ??
      PayjoinPolicy.defaults().minimumAmount.value.toInt();
  int get payjoinExpireAfterSec =>
      payjoinPolicy?.sessionLifetime.inSeconds ??
      PayjoinPolicy.defaults().sessionLifetime.inSeconds;
}
