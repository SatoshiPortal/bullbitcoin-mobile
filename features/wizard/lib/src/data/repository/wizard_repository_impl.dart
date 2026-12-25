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

  final WizardLocalDatasourceImpl _datasource;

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
    final touched = choices.touched;
    final record = <String, Object?>{
      if (touched.contains(WizardField.screenPrivacy))
        'screenPrivacy': choices.screenPrivacy,
      if (touched.contains(WizardField.dataBackup))
        'dataBackup': choices.dataBackup,
      if (touched.contains(WizardField.network))
        'network': choices.network?.name,
      if (touched.contains(WizardField.language))
        'language': choices.language.name,
      if (touched.contains(WizardField.themeMode))
        'themeMode': choices.themeMode.name,
      if (touched.contains(WizardField.defaultCurrency))
        'currency': choices.defaultCurrency,
      if (touched.contains(WizardField.exchangeAccess))
        'exchange': choices.exchangeAccess,
      if (touched.contains(WizardField.backgroundTasks))
        'background': choices.backgroundTasks,
      if (touched.contains(WizardField.electrumServer)) ...{
        'electrumUrl': choices.electrumServer?.url,
        'electrumSsl': choices.electrumServer?.enableSsl,
      },
      if (touched.contains(WizardField.mempoolServer)) ...{
        'mempoolUrl': choices.mempoolServer?.url,
        'mempoolSsl': choices.mempoolServer?.enableSsl,
      },
      if (touched.contains(WizardField.reportingConsent))
        'reporting': choices.reportingConsent,
    }..removeWhere((_, value) => value == null);
    if (record.isNotEmpty) record['version'] = kCurrentWizardVersion;
    // Statistics is committed directly to its owning marker on completion.
    await _datasource.writePendingRecord(record);
  }

  /// Returns `null` when nothing is staged OR when the staged blob was
  /// written by a different `kCurrentWizardVersion`. An old refusal
  /// of crash reporting is retained until it lands in Preferences.
  @override
  Future<WizardChoices?> readPending() async {
    final record = await _datasource.readPendingRecord();
    T? field<T extends Object>(String key) {
      final value = record[key];
      if (value == null) return null;
      if (value case final T typed) return typed;
      throw const FormatException('Invalid pending wizard choice');
    }

    final languageName = field<String>('language');
    final themeName = field<String>('themeMode');
    final currency = field<String>('currency');
    final errorReporting = field<bool>('reporting');
    final exchangeAccess = field<bool>('exchange');
    final backgroundTasks = field<bool>('background');
    final network = field<String>('network');
    final screenPrivacy = field<bool>('screenPrivacy');
    final dataBackup = field<bool>('dataBackup');
    final electrumUrl = field<String>('electrumUrl');
    final electrumSsl = field<bool>('electrumSsl');
    final mempoolUrl = field<String>('mempoolUrl');
    final mempoolSsl = field<bool>('mempoolSsl');
    if (languageName == null &&
        themeName == null &&
        currency == null &&
        errorReporting == null &&
        exchangeAccess == null &&
        backgroundTasks == null &&
        network == null &&
        screenPrivacy == null &&
        dataBackup == null &&
        electrumUrl == null &&
        mempoolUrl == null) {
      return null;
    }
    final pendingVersion = field<int>('version') ?? 0;
    if (pendingVersion != kCurrentWizardVersion) {
      if (network != null || screenPrivacy != null || dataBackup != null) {
        throw const FormatException(
          'Pending advanced options version is unsupported',
        );
      }
      if (errorReporting == false) {
        return const WizardChoices(
          reportingConsent: false,
          touched: {WizardField.reportingConsent},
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
    if (dataBackup != null) touched.add(WizardField.dataBackup);
    if (electrumUrl != null) touched.add(WizardField.electrumServer);
    if (mempoolUrl != null) touched.add(WizardField.mempoolServer);
    return WizardChoices(
      exchangeAccess: exchangeAccess ?? true,
      backgroundTasks: backgroundTasks ?? true,
      network: network == null ? null : Environment.fromName(network),
      screenPrivacy: screenPrivacy ?? true,
      dataBackup: dataBackup ?? false,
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
  Future<void> clearPending() => _datasource.writePendingRecord(const {});

  @override
  Future<void> clearPendingNetwork() async {
    if (await readPending() case final choices?) {
      await savePending(choices.copyWith(clearNetwork: true));
    }
  }
}
