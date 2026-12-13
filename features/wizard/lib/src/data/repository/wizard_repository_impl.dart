import 'package:preferences/preferences.dart';
import 'package:wizard/src/data/datasource/wizard_local_datasource.dart';
import 'package:wizard/src/domain/entity/wizard_choices.dart';
import 'package:wizard/src/domain/entity/wizard_server_choice.dart';
import 'package:wizard/src/domain/repository/wizard_repository.dart';

/// Bump this integer whenever the wizard gains new mandatory questions.
/// Users whose stored version is lower will see the wizard again on
/// next launch — fresh installs and existing users alike, since the
/// wizard always runs pre-init.
///
/// WARNING: bumping this re-shows the wizard. The bloc stages choices
/// in prefs on completion; `ApplyPendingWizardChoicesUsecase` flushes
/// them to SQLite via `setLanguage` / `setThemeMode` / `setCurrency` /
/// `setErrorReportingEnabled` — but only for fields marked as touched
/// (see [WizardChoices.touched]). Skip on an existing install does not
/// rewrite stored consents; fresh-install defaults count as choices.
const int kCurrentWizardVersion = 1;

class WizardRepositoryImpl implements WizardRepository {
  WizardRepositoryImpl(this._datasource);

  final WizardLocalDatasource _datasource;

  @override
  Future<bool> isComplete() async {
    final stored = await _datasource.readCompletedVersion() ?? 0;
    return stored >= kCurrentWizardVersion;
  }

  @override
  Future<void> markComplete() =>
      _datasource.writeCompletedVersion(kCurrentWizardVersion);

  @override
  Future<void> savePending(WizardChoices choices) async {
    await clearPending();
    // Statistics is committed directly to its owning marker on completion.
    if (choices.touched.difference({WizardField.statisticsConsent}).isEmpty) {
      return;
    }
    await _datasource.writePendingVersion(kCurrentWizardVersion);
    if (choices.touched.contains(WizardField.screenPrivacy)) {
      await _datasource.writePendingScreenPrivacy(choices.screenPrivacy);
    }
    if (choices.touched.contains(WizardField.network)) {
      if (choices.network case final network?) {
        await _datasource.writePendingNetwork(network.name);
      }
    }
    if (choices.touched.contains(WizardField.language)) {
      await _datasource.writePendingLanguage(choices.language.name);
    }
    if (choices.touched.contains(WizardField.themeMode)) {
      await _datasource.writePendingThemeMode(choices.themeMode.name);
    }
    if (choices.touched.contains(WizardField.defaultCurrency)) {
      await _datasource.writePendingCurrency(choices.defaultCurrency);
    }
    if (choices.touched.contains(WizardField.exchangeAccess)) {
      await _datasource.writePendingExchangeAccess(choices.exchangeAccess);
    }
    if (choices.touched.contains(WizardField.backgroundTasks)) {
      await _datasource.writePendingBackgroundTasks(choices.backgroundTasks);
    }
    if (choices.touched.contains(WizardField.electrumServer)) {
      if (choices.electrumServer case final server?) {
        await _datasource.writePendingElectrumServer(
          server.url,
          server.enableSsl,
        );
      }
    }
    if (choices.touched.contains(WizardField.mempoolServer)) {
      if (choices.mempoolServer case final server?) {
        await _datasource.writePendingMempoolServer(
          server.url,
          server.enableSsl,
        );
      }
    }
    final consent = choices.reportingConsent;
    if (choices.touched.contains(WizardField.reportingConsent) &&
        consent != null) {
      await _datasource.writePendingErrorReporting(consent);
    }
  }

  /// Returns `null` when nothing is staged OR when the staged blob was
  /// written by a different `kCurrentWizardVersion` (also wiped as a
  /// side effect — those values belong to a previous wizard schema and
  /// must not leak into the new one).
  @override
  Future<WizardChoices?> readPending() async {
    final languageName = await _datasource.readPendingLanguage();
    final themeName = await _datasource.readPendingThemeMode();
    final currency = await _datasource.readPendingCurrency();
    final errorReporting = await _datasource.readPendingErrorReporting();
    final exchangeAccess = await _datasource.readPendingExchangeAccess();
    final backgroundTasks = await _datasource.readPendingBackgroundTasks();
    final network = await _datasource.readPendingNetwork();
    final screenPrivacy = await _datasource.readPendingScreenPrivacy();
    // Read only current fields. Any legacy staged Tor value is ignored
    // regardless of its contents or type.
    final electrumUrl = await _datasource.readPendingElectrumUrl();
    final electrumSsl = await _datasource.readPendingElectrumSsl();
    final mempoolUrl = await _datasource.readPendingMempoolUrl();
    final mempoolSsl = await _datasource.readPendingMempoolSsl();
    if (languageName == null &&
        themeName == null &&
        currency == null &&
        errorReporting == null &&
        exchangeAccess == null &&
        backgroundTasks == null &&
        network == null &&
        screenPrivacy == null &&
        electrumUrl == null &&
        mempoolUrl == null) {
      return null;
    }
    final pendingVersion = await _datasource.readPendingVersion() ?? 0;
    if (pendingVersion != kCurrentWizardVersion) {
      if (network != null || screenPrivacy != null) {
        throw const FormatException(
          'Pending advanced options version is unsupported',
        );
      }
      await clearPending();
      return null;
    }
    final touched = <WizardField>{};
    if (languageName != null) touched.add(WizardField.language);
    if (themeName != null) touched.add(WizardField.themeMode);
    if (currency != null) touched.add(WizardField.defaultCurrency);
    if (errorReporting != null) touched.add(WizardField.reportingConsent);
    if (exchangeAccess != null) touched.add(WizardField.exchangeAccess);
    if (backgroundTasks != null) touched.add(WizardField.backgroundTasks);
    if (network != null) touched.add(WizardField.network);
    if (screenPrivacy != null) touched.add(WizardField.screenPrivacy);
    if (electrumUrl != null) touched.add(WizardField.electrumServer);
    if (mempoolUrl != null) touched.add(WizardField.mempoolServer);
    return WizardChoices(
      exchangeAccess: exchangeAccess ?? true,
      backgroundTasks: backgroundTasks ?? true,
      network: network == null ? null : Environment.fromName(network),
      screenPrivacy: screenPrivacy ?? true,
      electrumServer: electrumUrl == null
          ? null
          : WizardServerChoice.tryCreate(
              electrumUrl,
              enableSsl: electrumSsl ?? true,
            ),
      mempoolServer: mempoolUrl == null
          ? null
          : WizardServerChoice.tryCreate(
              mempoolUrl,
              enableSsl: mempoolSsl ?? true,
            ),
      language: languageName == null
          ? Language.unitedStatesEnglish
          : Language.fromName(languageName),
      themeMode: themeName == null
          ? AppThemeMode.system
          : AppThemeMode.fromName(themeName),
      defaultCurrency: currency ?? 'USD',
      reportingConsent: errorReporting,
      touched: touched,
    );
  }

  @override
  Future<void> clearPending() => _datasource.clearAllPending();

  @override
  Future<void> clearPendingNetwork() => _datasource.clearPendingNetwork();
}
