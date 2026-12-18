import 'dart:io';

import 'package:background_tasks/background_tasks.dart';
import 'package:bull_logger/bull_logger.dart';
import 'package:electrum/electrum.dart';
import 'package:legacy_storage/app_database.dart' show SqliteDatabase;
import 'package:legacy_storage/legacy_storage.dart';
import 'package:legacy_storage/owner_database.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:preferences/preferences.dart'
    show Preferences, PreferencesFailure;
import 'package:primitives/primitives.dart';
import 'package:rust_bindings/rust_bindings.dart' show BullSdk;
import 'package:secrets/secrets.dart' show Secrets;
import 'package:secrets/storage.dart' show backgroundSwapKeychain;
import 'package:swaps/migration.dart' show BoltzCutover;
import 'package:swaps/swaps.dart';

/// Claims the swaps that pay us while the app is closed.
///
/// Opens only what the foreground created. Skips without Tor when the user
/// routes through Tor or any server it would reach needs it: this task has
/// no Tor. Never builds a [Secrets]: it reads each swap's own stored secret
/// through a background swap keychain, never a seed or the swap master key.
Future<BackgroundTaskHandler> setupSwapClaimsBackgroundTask(
  BackgroundTaskResources resources,
  Directory documents, {
  required File preferencesFile,
}) async {
  final admission = resources.storageAdmission;
  if (admission == null) return _retry;
  if (!await SqliteDatabase.isAtCurrentSchema()) return _retry;
  final openedPreferences = await Preferences.open(
    file: preferencesFile,
    admission: admission,
  );
  if (openedPreferences is! Ok<Preferences, PreferencesFailure>) return _retry;
  final settings = openedPreferences.value;
  resources.onClose(settings.close);

  Future<Directory>? support;
  Future<Directory> supportDirectory() =>
      support ??= getApplicationSupportDirectory();
  final opened = await BackgroundSwapClaims.open(
    keychain: backgroundSwapKeychain(),
    preferences: settings,
    openElectrum: () async {
      final support = await supportDirectory();
      final opened = await Electrum.open(
        file: File(p.join(support.path, 'databases', 'electrum.sqlite')),
        admission: admission,
        readPreferences: settings.readConnectionPreferences,
        tor: null,
      );
      if (opened is! Ok<Electrum, ElectrumFailure>) return null;
      resources.onClose(opened.value.close);
      return opened.value;
    },
    openDatabase: () async {
      final opened = await swapsCutover(
        await supportDirectory(),
        documents,
      ).open(admission);
      if (opened
          is! Ok<OwnerDatabase<BoltzSwapsDatabase>, LegacyImportFailure>) {
        return null;
      }
      resources.onClose(opened.value.handle.close);
      await _initRustBridge();
      return opened.value.database;
    },
  );
  final BackgroundSwapClaims claims;
  switch (opened) {
    case Ok(value: final value?):
      claims = value;
    case Ok():
      return _done;
    case Err(failure: SwapsUnsupportedNetworkFailure()):
      return _done;
    case Err():
      return _retry;
  }
  resources.onClose(claims.close);
  return () async => switch (await claims.run(
    remaining: () =>
        resources.mayAdmitNextStage ? resources.remainingBudget : Duration.zero,
  )) {
    BackgroundSwapClaimsOutcome.done =>
      const BackgroundTaskExecutionResult.success(),
    BackgroundSwapClaimsOutcome.retry =>
      const BackgroundTaskExecutionResult.retry(),
  };
}

/// The swaps owner as the foreground created it; the bootstrap admits the
/// task only once this owner is imported.
BoltzCutover swapsCutover(Directory support, Directory documents) {
  final database = File(p.join(support.path, 'databases', 'swaps.sqlite'));
  return BoltzCutover(
    file: database,
    standalone: File(p.join(documents.path, 'boltz_swaps.sqlite')),
    warning: log.warning,
    executor: Secrets.databaseOpener<LegacyImportFailure>(
      file: database,
      module: 'swaps',
      name: 'main',
      schema: BoltzCutover.schema,
      deferred: const LegacyImportDeferred(),
      unavailable: const LegacyImportUnavailable(),
    ),
  );
}

// BullSdk rejects repeated initialization in the same isolate.
Future<void>? _rustBridge;
Future<void> _initRustBridge() =>
    _rustBridge ??= BullSdk.init().catchError((Object error) {
      _rustBridge = null;
      throw error;
    });

Future<BackgroundTaskExecutionResult> _retry() async =>
    const BackgroundTaskExecutionResult.retry();

Future<BackgroundTaskExecutionResult> _done() async =>
    const BackgroundTaskExecutionResult.success();
