import 'dart:io';

import 'package:background_tasks/background_tasks.dart';
import 'package:bull_logger/bull_logger.dart';
import 'package:electrum/electrum.dart';
import 'package:electrum/setup.dart';
import 'package:fees/fees.dart';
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
  if (openedPreferences case Err()) return _retry;
  final settings =
      (openedPreferences as Ok<Preferences, PreferencesFailure>).value;
  resources.onClose(settings.close);
  final preferences = switch (await settings.fetch()) {
    Ok(:final value) => value,
    Err() => null,
  };
  if (preferences == null) return _retry;
  if (preferences.useTorProxy) return _skipTorRequired;

  final support = await getApplicationSupportDirectory();
  final openedElectrum = await Electrum.open(
    file: File(p.join(support.path, 'databases', 'electrum.sqlite')),
    admission: admission,
    readPreferences: settings.readConnectionPreferences,
    tor: null,
  );
  if (openedElectrum is! Ok<Electrum, ElectrumFailure>) return _retry;
  final electrum = openedElectrum.value;
  resources.onClose(electrum.close);
  final environment = preferences.environment.networkEnv;
  if (environment == NetworkEnv.signet) return _done;
  for (final isLiquid in [false, true]) {
    final network = ElectrumServerNetwork.fromNetworkEnv(
      environment,
      isLiquid: isLiquid,
    );
    switch (await electrum.servers.hasActiveOnionServer(network: network)) {
      case Ok(value: true):
        return _skipTorRequired;
      case Ok():
        break;
      case Err():
        return _retry;
    }
    switch (await electrum.servers.options.fetch(network: network)) {
      case Ok(:final value) when value.socks5?.trim().isNotEmpty ?? false:
        return _skipTorRequired;
      case Ok():
        break;
      case Err():
        return _retry;
    }
  }

  final openedSwaps = await swapsCutover(support, documents).open(admission);
  if (openedSwaps case Err()) return _retry;
  final swaps =
      (openedSwaps
              as Ok<OwnerDatabase<BoltzSwapsDatabase>, LegacyImportFailure>)
          .value;
  resources.onClose(swaps.handle.close);

  await _initRustBridge();
  final connections = electrum.walletConnections;
  final opened = await BackgroundSwapClaims.open(
    database: swaps.database,
    keychain: backgroundSwapKeychain(),
    preferences: settings,
    electrum: electrum.integrationRunner,
    fastestFee:
        ({required txSize, required isLiquid, required environment}) async {
          final Network network = isLiquid
              ? LiquidNetwork.fromName(environment.name)
              : BitcoinNetwork.fromName(environment.name);
          return switch (await Fees.estimateWithElectrum(
            connections,
            network,
          )) {
            Ok(:final value) => value.toAbsolute(txSize).fastest.value.toInt(),
            Err() => throw SwapsException('Fee estimation unavailable'),
          };
        },
  );
  final BackgroundSwapClaims claims;
  switch (opened) {
    case Ok(value: final value?):
      claims = value;
    case Ok():
      // Regtest, or a Boltz server only reachable over Tor.
      log.fine('background.swaps.skipped.no_server');
      return _done;
    case Err():
      return _retry;
  }
  resources.onClose(claims.close);
  return () async => switch (await claims.run(
    mayContinue: () => resources.mayAdmitNextStage,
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

// A background engine may run this task again in the same isolate, and the
// bridge throws when initialized twice.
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

Future<BackgroundTaskExecutionResult> _skipTorRequired() async {
  log.fine('background.swaps.skipped.tor_required');
  return const BackgroundTaskExecutionResult.success();
}
