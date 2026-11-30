import 'package:secrets/migration.dart' show SecretsImport;
import 'package:secrets/secrets.dart'
    show LegacyRescueFailure, LegacyRescuePresence, LegacyRescueProbe;

import 'dart:io';

import 'package:electrum/migration.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:legacy_storage/coordination.dart';
import 'package:primitives/primitives.dart';
import 'package:legacy_storage/app_database.dart' show SqliteDatabase;
import 'package:bb_mobile/storage_owner_manifest.dart';
import 'package:background_tasks/background_tasks.dart';
import 'package:background_tasks/wallet_jobs.dart';
import 'package:settings/settings.dart' show LanguageExtension;
import 'package:notifications/payment_store.dart' show PaymentNotifications;
import 'package:bull_ark/ark_background_setup.dart';
import 'package:bull_recoverbull/bull_recoverbull.dart'
    show recoverBullDefaultServerUrl;
import 'package:path_provider/path_provider.dart';
import 'package:preferences/migration.dart';

/// Task-specific composition; deliberately never constructs the app locator.
Future<BackgroundTaskRunner> bootstrapBackgroundRunner(
  BackgroundTask task, {
  required Stopwatch clock,
}) async {
  if (!backgroundSyncAvailable && task != BackgroundTask.arkRenewal) {
    return BackgroundTaskRunner(
      logger: LoggerBackgroundTaskLogger.current,
      handlers: const {},
    );
  }
  return bootstrapAdmittedBackgroundRunner(task, clock: clock);
}

/// The background-safe legacy-store classification. Production passes
/// [LegacyRescueProbe.inspect]; tests script it without a MethodChannel.
typedef LegacyRescueInspect =
    Future<Result<LegacyRescuePresence, LegacyRescueFailure>> Function();

/// Runs storage admission after the platform rollout decision.
@visibleForTesting
Future<BackgroundTaskRunner> bootstrapAdmittedBackgroundRunner(
  BackgroundTask task, {
  required Stopwatch clock,
  LegacyRescueInspect? inspect,
  bool? isAndroid,
}) async {
  // The native inspection exists only on Android. Every other platform keeps
  // the admitted path exactly as it was: an unsupported platform is not
  // evidence about the user's seeds.
  if (isAndroid ?? Platform.isAndroid) {
    final inspection = await (inspect ?? LegacyRescueProbe.inspect)();
    final normal = switch (inspection) {
      Ok(value: LegacyRescuePresence.normal) => true,
      Ok() || Err() => false,
    };
    // A normal store is the only classification that lets this headless engine
    // open platform paths, databases or secrets. A candidate, a blocked store
    // and a failed inspection all defer to the foreground rescue, and retry
    // instead of acknowledging work that is not ours to complete.
    if (!normal) return _deferredBackgroundRunner(task);
  }
  final documents = await getApplicationDocumentsDirectory();
  final logger = await LoggerBackgroundTaskLogger.open(documents);
  const intervals = SharedPreferencesBackgroundSyncIntervalRepository();
  final support = await getApplicationSupportDirectory();
  final preferencesFile = File('${support.path}/databases/preferences.sqlite');
  final cutover = StorageCutover(
    directory: Directory('${support.path}/storage-coordination'),
    legacy: LegacySourceStore(
      source: LegacySource(
        File('${documents.path}/bullbitcoin_sqlite.sqlite'),
        SqliteDatabase.currentSchemaVersion,
      ),
      create: SqliteDatabase.new,
    ),
    expectedOwners: storageOwnerManifest,
    participants: [
      if (task == BackgroundTask.walletsSync)
        SecretsImport(file: File('${support.path}/databases/secrets.sqlite')),
      if (task == BackgroundTask.walletsSync)
        ElectrumImport(file: File('${support.path}/databases/electrum.sqlite')),
      if (task == BackgroundTask.arkRenewal ||
          task == BackgroundTask.walletsSync)
        PreferencesImport(
          file: preferencesFile,
          defaultRecoverBullServerUrl: recoverBullDefaultServerUrl,
        ),
    ],
  );
  final admitted = await cutover.admit();
  if (admitted case Err()) {
    return BackgroundTaskRunner(
      logger: logger,
      handlers: {task: () async => const BackgroundTaskExecutionResult.retry()},
    );
  }
  final admission = (admitted as Ok<RuntimeAdmission, Failure>).value;
  return BackgroundTaskRunner.forTask(
    admission: admission,
    task: task,
    logger: logger,
    intervals: intervals,
    tasks: {
      BackgroundTask.arkRenewal: (resources) => setupArkBackgroundTask(
        resources,
        documents,
        preferencesFile: preferencesFile,
      ),
      BackgroundTask.logsPrune: (_) async => logger.prune,
      BackgroundTask.walletsSync: (resources) async {
        return setupBackgroundWalletTask(
          resources,
          documents,
          clock,
          intervals: intervals,
          preferencesFile: preferencesFile,
          openNotifications: (documents, language, resources) =>
              PaymentNotifications.initializeBackground(
                documents,
                language?.locale,
                resources.onClose,
              ),
          paymentCopy: (language) =>
              PaymentNotifications.copy(language?.locale),
        );
      },
    },
  );
}

/// Defers a task whose previous install's store is not classified as normal.
///
/// No platform path, database, secret or log file is opened: the existing
/// process logger is reused, only a fixed category is written, and the run
/// retries so WorkManager never acknowledges work that may still need the
/// foreground rescue.
BackgroundTaskRunner _deferredBackgroundRunner(BackgroundTask task) {
  final logger = LoggerBackgroundTaskLogger.current;
  try {
    logger.write(
      BackgroundLogLevel.fine,
      'Background admission deferred: category=legacy_rescue',
    );
  } catch (_) {
    // Diagnostics never change the admission decision.
  }
  return BackgroundTaskRunner(
    logger: logger,
    handlers: {task: () async => const BackgroundTaskExecutionResult.retry()},
  );
}
