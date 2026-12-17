import 'dart:async';
import 'dart:io';

import 'package:background_tasks/background_tasks.dart';
import 'package:bull_reporting/bull_reporting.dart' show Report;
import 'package:bull_reporting/statistics.dart';
import 'package:bull_logger/bull_logger.dart';
import 'package:exchange/exchange.dart';
import 'package:flutter/widgets.dart';
import 'package:preferences/preferences.dart';
import 'package:primitives/primitives.dart';
import 'package:wizard/src/data/datasource/wizard_local_datasource.dart';
import 'package:wizard/src/data/repository/wizard_repository_impl.dart';
import 'package:wizard/src/domain/entity/wizard_choices.dart';
import 'package:wizard/src/domain/entity/wizard_server_choice.dart';
import 'package:wizard/src/domain/repository/wizard_repository.dart';
import 'package:wizard/src/domain/usecase/apply_pending_data_backup_usecase.dart';
import 'package:wizard/src/domain/usecase/apply_pending_network_privacy_usecase.dart';
import 'package:wizard/src/domain/usecase/apply_pending_wizard_choices_usecase.dart';
import 'package:wizard/src/domain/usecase/is_wizard_complete_usecase.dart';
import 'package:wizard/src/domain/usecase/read_pending_wizard_choices_usecase.dart';
import 'package:wizard/src/domain/wizard_failure.dart';
import 'package:wizard/src/wizard_app.dart';
import 'package:wizard/src/wizard_branding.dart';

enum WizardRun { skipped, completed }

/// Collects choices before app initialization and applies them once their
/// owning capabilities are available. Mounting does not touch storage.
final class WizardFeature {
  final WizardRepository _repository;

  WizardFeature.mount()
    : _repository = WizardRepositoryImpl(WizardLocalDatasourceImpl());

  /// Conservatively hides first-install controls when any prior app storage
  /// is visible. Custody is checked again after its inventory is opened.
  static Future<bool> mayOfferInitialNetwork({
    required Directory documents,
    required Directory support,
  }) async {
    try {
      if (await WizardLocalDatasourceImpl().readCompletedVersion() != null) {
        return false;
      }
      final legacy = Directory(documents.path);
      await for (final entry in legacy.list(followLinks: false)) {
        final name = entry.uri.pathSegments
            .where((part) => part.isNotEmpty)
            .last;
        if ([
          'bullbitcoin_sqlite.sqlite',
          'recoverbull',
          'boltz_swaps',
          'payjoin',
          'ark',
        ].any(name.startsWith)) {
          return false;
        }
      }
      for (final name in ['databases', 'storage-coordination']) {
        final directory = Directory('${support.path}/$name');
        final type = await FileSystemEntity.type(
          directory.path,
          followLinks: false,
        );
        if (type == FileSystemEntityType.notFound) continue;
        if (type != FileSystemEntityType.directory) return false;
        await for (final _ in directory.list(followLinks: false)) {
          return false;
        }
      }
      return true;
    } on Exception {
      return false;
    }
  }

  /// Shows the standalone wizard before migrations or networking can run.
  Future<Result<WizardRun, WizardFailure>> runIfNeeded({
    required String notificationChannelId,
    required bool exchangeAllowed,
    required WizardBranding branding,
    bool allowDeveloperNetwork = false,
    bool mayDefaultConsent = false,
  }) async {
    final bool initialReportingConsent;
    final bool defaultConsentToOn;
    final WizardChoices? pending;
    try {
      if (await IsWizardCompleteUsecase(repository: _repository).execute()) {
        return const Ok(WizardRun.skipped);
      }
      pending = await _repository.readPending();
      initialReportingConsent = await Report.readStartupConsent();
      defaultConsentToOn =
          pending == null && await _shouldDefaultConsent(mayDefaultConsent);
    } on Exception {
      log.warning('Wizard could not read its startup preferences');
      return const Err(WizardStorageFailure());
    }
    final initialStatisticsConsent = await Statistics.instance.initialize();
    final completer = Completer<void>();
    runApp(
      WizardApp(
        notificationChannelId: notificationChannelId,
        exchangeAllowed: exchangeAllowed,
        branding: branding,
        allowDeveloperNetwork: allowDeveloperNetwork,
        initialReportingConsent: initialReportingConsent,
        initialStatisticsConsent: initialStatisticsConsent,
        pendingChoices: pending,
        defaultConsentToOn: defaultConsentToOn && !initialStatisticsConsent,
        onDone: (_) => completer.complete(),
      ),
    );
    await completer.future;
    return const Ok(WizardRun.completed);
  }

  Future<bool> _shouldDefaultConsent(bool mayDefaultConsent) async {
    if (!mayDefaultConsent) return false;
    try {
      return !await WizardLocalDatasourceImpl().hasStoredPreferences() &&
          !await Statistics.instance.hasStoredConsentMarker();
    } on Exception {
      // Unknown or unreadable installation evidence must not opt anyone in.
      return false;
    }
  }

  /// Returns null when the user has not staged a choice, and false when
  /// the user explicitly declined reporting.
  Future<Result<bool?, WizardFailure>> readReportingConsent() async {
    try {
      final pending = await ReadPendingWizardChoicesUsecase(
        repository: _repository,
      ).execute();
      return Ok(pending?.reportingConsent);
    } on Exception {
      log.warning('Wizard could not read pending reporting consent');
      return const Err(WizardStorageFailure());
    }
  }

  Future<Result<Environment?, WizardFailure>> readPendingNetwork() async {
    try {
      final pending = await _repository.readPending();
      return Ok(pending?.network);
    } on Exception {
      return const Err(WizardStorageFailure());
    }
  }

  Future<Result<void, WizardFailure>> clearPendingNetwork() async {
    try {
      await _repository.clearPendingNetwork();
      return const Ok(null);
    } on Exception {
      return const Err(WizardStorageFailure());
    }
  }

  /// Applies only touched choices; writes that fail stay pending for retry.
  Future<Result<void, WizardFailure>> applyPendingChoices({
    required Preferences preferences,
    required Exchange exchange,
  }) async {
    try {
      final result = await ApplyPendingWizardChoicesUsecase(
        wizardRepository: _repository,
        settingsRepository: preferences,
        intervals: const SharedPreferencesBackgroundSyncIntervalRepository(),
        applyExchangeAccess: exchange.applyInitialChoice,
      ).execute();
      if (result case Err(:final failure)) {
        log.warning(
          'Wizard could not apply screen privacy: ${failure.runtimeType}',
        );
        return const Err(WizardStorageFailure());
      }
      return const Ok(null);
    } on Exception {
      log.warning('Wizard could not apply its pending choices');
      return const Err(WizardStorageFailure());
    }
  }

  /// Applies the Data backup switch staged in the wizard, once the module that
  /// owns it is open. [apply] stores it and says whether it did; a choice that
  /// could not be stored stays pending for the next launch.
  Future<Result<void, WizardFailure>> applyPendingDataBackup({
    required Future<bool> Function(bool enabled) apply,
  }) async {
    try {
      await ApplyPendingDataBackupUsecase(
        wizardRepository: _repository,
        apply: apply,
      ).execute();
      return const Ok(null);
    } on Exception {
      log.warning('Wizard could not apply its pending data backup');
      return const Err(WizardStorageFailure());
    }
  }

  /// Applies the custom servers staged in the wizard.
  ///
  /// Probes run off the startup critical path. A field that fails stays pending and is retried on the next launch.
  Future<Result<void, WizardFailure>> applyPendingNetworkPrivacy({
    required WizardServerApplier applyElectrumServer,
    required WizardServerApplier applyMempoolServer,
    bool skipOnion = false,
  }) async {
    try {
      final failed = await ApplyPendingNetworkPrivacyUsecase(
        wizardRepository: _repository,
        applyElectrumServer: applyElectrumServer,
        applyMempoolServer: applyMempoolServer,
      ).execute(skipOnion: skipOnion);
      if (failed.isNotEmpty) {
        // Kept for the next launch; nothing to show yet, the app is starting.
        log.warning(
          'Wizard network privacy choices left pending: '
          '${failed.map((field) => field.name).join(', ')}',
        );
      }
      return const Ok(null);
    } on Exception {
      log.warning('Wizard could not apply its pending network privacy');
      return const Err(WizardStorageFailure());
    }
  }

  Future<
    Result<
      ({WizardServerChoice? electrum, WizardServerChoice? mempool}),
      WizardFailure
    >
  >
  readPendingOnions() async {
    try {
      final choices = await _repository.readPending();
      WizardServerChoice? onion(
        WizardField field,
        WizardServerChoice? server,
      ) => choices?.touched.contains(field) == true && server?.isOnion == true
          ? server
          : null;
      return Ok((
        electrum: onion(WizardField.electrumServer, choices?.electrumServer),
        mempool: onion(WizardField.mempoolServer, choices?.mempoolServer),
      ));
    } on Exception {
      return const Err(WizardStorageFailure());
    }
  }

  /// Updates just one staged server, or removes its receipt after verification
  /// or explicit abandonment. Other failed wizard writes remain pending.
  Future<bool> updatePendingServer({
    required bool electrum,
    required WizardServerChoice? choice,
  }) async {
    try {
      final choices = await _repository.readPending() ?? const WizardChoices();
      final updated = choices.copyWith(
        electrumServer: electrum ? choice : null,
        mempoolServer: electrum ? null : choice,
        clearElectrumServer: electrum && choice == null,
        clearMempoolServer: !electrum && choice == null,
      );
      if (updated.touched.isEmpty) {
        await _repository.clearPending();
      } else {
        await _repository.savePending(updated);
      }
      return true;
    } on Exception {
      return false;
    }
  }
}
