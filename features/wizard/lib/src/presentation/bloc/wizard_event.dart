part of 'wizard_bloc.dart';

@freezed
sealed class WizardEvent with _$WizardEvent {
  const factory WizardEvent.themePicked(AppThemeMode mode) = _WizardThemePicked;
  const factory WizardEvent.languagePicked(Language language) =
      _WizardLanguagePicked;
  const factory WizardEvent.currencyPicked(String code) = _WizardCurrencyPicked;
  const factory WizardEvent.networkPicked(Environment? network) =
      _WizardNetworkPicked;
  const factory WizardEvent.screenPrivacyPicked(bool? enabled) =
      _WizardScreenPrivacyPicked;
  const factory WizardEvent.dataBackupPicked(bool? enabled) =
      _WizardDataBackupPicked;
  const factory WizardEvent.consentPicked(bool consent) = _WizardConsentPicked;
  const factory WizardEvent.statisticsConsentPicked(bool enabled) =
      _WizardStatisticsConsentPicked;
  const factory WizardEvent.electrumServerPicked(String url, bool enableSsl) =
      _WizardElectrumServerPicked;
  const factory WizardEvent.mempoolServerPicked(String url, bool enableSsl) =
      _WizardMempoolServerPicked;
  const factory WizardEvent.themeDetected(AppThemeMode mode) =
      _WizardThemeDetected;
  const factory WizardEvent.exchangeConfirmed() = _WizardExchangeConfirmed;
  const factory WizardEvent.started() = _WizardStarted;
  const factory WizardEvent.backgroundTasksPicked(bool enabled) =
      _WizardBackgroundTasksPicked;
  const factory WizardEvent.notificationsPicked(bool enabled) =
      _WizardNotificationsPicked;
  const factory WizardEvent.notificationsRefreshed() =
      _WizardNotificationsRefreshed;

  /// [requestNotifications] asks the system for the notification permission
  /// before the choices are saved (the setup page's Continue).
  const factory WizardEvent.completed({
    @Default(false) bool requestNotifications,
  }) = _WizardCompleted;
  const WizardEvent._();
}
