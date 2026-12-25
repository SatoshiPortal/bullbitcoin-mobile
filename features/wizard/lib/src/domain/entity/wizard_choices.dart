import 'package:preferences/preferences.dart';
import 'package:wizard/src/domain/entity/wizard_server_choice.dart';

/// One per user-controllable wizard field. Used as the membership type
/// of [WizardChoices.touched] so that `ApplyPendingWizardChoicesUsecase`
/// only commits choices made by the user or defaulted on a fresh install. Fields
/// the wizard merely *displayed* (e.g. brightness-detected theme,
/// keyboard-detected language) stay out of the touched set and never
/// clobber existing user values when `kCurrentWizardVersion` bumps.
enum WizardField {
  language,
  themeMode,
  defaultCurrency,
  reportingConsent,
  statisticsConsent,
  exchangeAccess,
  backgroundTasks,
  network,
  screenPrivacy,
  electrumServer,
  mempoolServer,
  dataBackup,
}

/// Tagged variant for the `reportingConsent` parameter of
/// [WizardChoices.copyWith].
///
/// `null` is itself a valid [WizardChoices.reportingConsent] value
/// ("user has not yet answered"), so the usual nullable-named-arg
/// pattern can't distinguish "caller didn't supply a value" from
/// "caller wants to reset to null". This sealed type makes the two
/// cases statically distinguishable without resorting to `Object?` and
/// runtime casts.
sealed class ConsentArg {
  const ConsentArg();
}

class _ConsentUnset extends ConsentArg {
  const _ConsentUnset();
}

class ConsentValue extends ConsentArg {
  const ConsentValue(this.value);
  final bool? value;
}

const ConsentArg _consentUnset = _ConsentUnset();

class WizardChoices {
  const WizardChoices({
    this.language = Language.unitedStatesEnglish,
    this.themeMode = AppThemeMode.system,
    this.defaultCurrency = 'USD',
    this.reportingConsent,
    this.statisticsConsent = false,
    this.exchangeAccess = true,
    this.backgroundTasks = true,
    this.network,
    this.screenPrivacy = true,
    this.electrumServer,
    this.mempoolServer,
    this.dataBackup = false,
    this.touched = const <WizardField>{},
  });

  final Language language;
  final AppThemeMode themeMode;
  final String defaultCurrency;

  /// Null when a pending payload contains no reporting preference.
  final bool? reportingConsent;
  final bool statisticsConsent;
  final bool exchangeAccess;

  /// Shown from the stored interval until the user picks it.
  final bool backgroundTasks;

  /// Explicitly confirmed developer-network choice, or null when untouched.
  final Environment? network;
  final bool screenPrivacy;

  /// Custom servers staged in the wizard and applied after initialization.
  final WizardServerChoice? electrumServer;
  final WizardServerChoice? mempoolServer;

  /// The Data backup switch of the developer options, applied after startup
  /// to the module that owns it. Only offered to a superuser on a developer
  /// network.
  final bool dataBackup;

  /// Tracks which fields the user explicitly picked via the wizard's UI
  /// controls (theme/language/currency pickers, consent switches).
  /// Auto-detected values (e.g. `WizardView.initState` brightness +
  /// keyboard probes) update the corresponding field via [copyWithSilent]
  /// without joining this set, so they update the wizard's display
  /// without committing to user settings.
  final Set<WizardField> touched;

  /// User-initiated change — marks the touched field so the bloc's
  /// `SavePendingWizardChoicesUsecase` (on completion) stages it for
  /// `ApplyPendingWizardChoicesUsecase` to flush post-locator.
  WizardChoices copyWith({
    Language? language,
    AppThemeMode? themeMode,
    String? defaultCurrency,
    ConsentArg reportingConsent = _consentUnset,
    bool? statisticsConsent,
    bool confirmExchange = false,
    bool? backgroundTasks,
    Environment? network,
    bool clearNetwork = false,
    bool? screenPrivacy,
    bool clearScreenPrivacy = false,
    WizardServerChoice? electrumServer,
    WizardServerChoice? mempoolServer,
    bool clearServers = false,
    bool clearElectrumServer = false,
    bool clearMempoolServer = false,
    bool? dataBackup,
    bool clearDataBackup = false,
  }) {
    final t = Set<WizardField>.from(touched);
    if (language != null) t.add(WizardField.language);
    if (themeMode != null) t.add(WizardField.themeMode);
    if (defaultCurrency != null) t.add(WizardField.defaultCurrency);
    if (reportingConsent is ConsentValue) {
      t.add(WizardField.reportingConsent);
    }
    if (statisticsConsent != null) t.add(WizardField.statisticsConsent);
    if (confirmExchange) t.add(WizardField.exchangeAccess);
    if (backgroundTasks != null) t.add(WizardField.backgroundTasks);
    if (network != null) t.add(WizardField.network);
    if (clearNetwork) t.remove(WizardField.network);
    if (screenPrivacy != null) t.add(WizardField.screenPrivacy);
    if (clearScreenPrivacy) t.remove(WizardField.screenPrivacy);
    if (electrumServer != null) t.add(WizardField.electrumServer);
    if (mempoolServer != null) t.add(WizardField.mempoolServer);
    if (clearElectrumServer) t.remove(WizardField.electrumServer);
    if (clearMempoolServer) t.remove(WizardField.mempoolServer);
    if (dataBackup != null) t.add(WizardField.dataBackup);
    if (clearDataBackup) t.remove(WizardField.dataBackup);
    if (clearServers) {
      t.removeAll({WizardField.electrumServer, WizardField.mempoolServer});
    }
    return WizardChoices(
      exchangeAccess: exchangeAccess,
      backgroundTasks: backgroundTasks ?? this.backgroundTasks,
      network: clearNetwork ? null : network ?? this.network,
      screenPrivacy: clearScreenPrivacy
          ? true
          : screenPrivacy ?? this.screenPrivacy,
      electrumServer: clearServers || clearElectrumServer
          ? null
          : electrumServer ?? this.electrumServer,
      mempoolServer: clearServers || clearMempoolServer
          ? null
          : mempoolServer ?? this.mempoolServer,
      dataBackup: clearDataBackup ? false : dataBackup ?? this.dataBackup,
      language: language ?? this.language,
      themeMode: themeMode ?? this.themeMode,
      defaultCurrency: defaultCurrency ?? this.defaultCurrency,
      statisticsConsent: statisticsConsent ?? this.statisticsConsent,
      reportingConsent: switch (reportingConsent) {
        ConsentValue(:final value) => value,
        _ConsentUnset() => this.reportingConsent,
      },
      touched: t,
    );
  }

  /// System-initiated update (brightness detection, stored background
  /// interval). Updates the value for display purposes only — does NOT mark the field as
  /// touched, so it won't be committed to settings unless the user
  /// later confirms via the theme picker.
  WizardChoices copyWithSilent({
    AppThemeMode? themeMode,
    bool? backgroundTasks,
    bool? reportingConsent,
    bool? statisticsConsent,
    bool forgetReportingOptIn = false,
  }) {
    return WizardChoices(
      exchangeAccess: exchangeAccess,
      backgroundTasks: backgroundTasks ?? this.backgroundTasks,
      network: network,
      screenPrivacy: screenPrivacy,
      electrumServer: electrumServer,
      mempoolServer: mempoolServer,
      dataBackup: dataBackup,
      language: language,
      themeMode: themeMode ?? this.themeMode,
      defaultCurrency: defaultCurrency,
      reportingConsent: reportingConsent ?? this.reportingConsent,
      statisticsConsent: statisticsConsent ?? this.statisticsConsent,
      touched: forgetReportingOptIn && this.reportingConsent == true
          ? touched.difference(const {WizardField.reportingConsent})
          : touched,
    );
  }
}
