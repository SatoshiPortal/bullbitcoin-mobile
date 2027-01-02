import 'package:silent/src/domain/usecases/get_sp_feature_gate_usecase.dart';
import 'package:bull_logger/bull_logger.dart';
import 'package:silent/src/domain/repositories/sp_account_repository.dart';
import 'package:silent/src/domain/ports/sp_account_files_port.dart';
import 'package:silent/src/domain/repositories/sp_backend_config_repository.dart';
import 'package:silent/src/domain/usecases/get_sp_secret_usecase.dart';
import 'package:silent/src/domain/usecases/ensure_sp_session_usecase.dart';
import 'package:primitives/primitives.dart';
import 'package:silent/src/domain/entities/sp_backend_config.dart';
import 'package:silent/src/domain/sp_config.dart';
import 'package:silent/src/domain/silent_failure.dart';
import 'package:silent/src/domain/sp_session_guard.dart';
import 'package:meta/meta.dart';
import 'package:secrets/secrets.dart' show Secret;

class RecreateSpWalletUsecase {
  final GetSpFeatureGateUsecase _getSpFeatureGateUsecase;
  final GetSpSecretUsecase _getSpSecretUsecase;
  final SpAccountRepository _repository;
  final SpAccountFilesPort _files;
  final SpBackendConfigRepository _configRepository;
  final EnsureSpSessionUsecase _ensureSpSessionUsecase;
  final SpSessionGuard _guard;

  RecreateSpWalletUsecase({
    required this._getSpFeatureGateUsecase,
    required this._getSpSecretUsecase,
    required this._repository,
    required this._files,
    required this._configRepository,
    required this._ensureSpSessionUsecase,
    required this._guard,
  });

  /// Runs under [SpSessionGuard] so a concurrent revoke (the SP settings delete,
  /// or turning developer mode off) cannot tear this session down mid-rebuild.
  @useResult
  Future<Result<void, SilentFailure>> execute({
    required BitcoinNetwork network,
    required String blindbitUrl,
    required String electrumUrl,
    int fetchConcurrencyFactor = SpConfig.defaultFetchConcurrencyFactor,
    int matchConcurrencyFactor = SpConfig.defaultMatchConcurrencyFactor,
  }) => _guard.exclusive(() async {
    // Outer boundary: any Exception from the secret/dispose/backup/discardBackup
    // work becomes an Err so execute() is total.
    try {
      if (!await _getSpFeatureGateUsecase.execute(network: network)) {
        return const Err(SilentUnsupportedNetwork());
      }
      if (!NetworkCapabilities.supports(
        network,
        NetworkCapability.silentPayments,
      )) {
        return const Err(SilentUnsupportedNetwork());
      }
      // Read before the teardown bracket, so a failed read aborts with nothing
      // to unwind. It must not read as "no previous config": the rollback would
      // then delete the stored one instead of restoring it.
      final SpBackendConfig? previousConfig;
      switch (await _configRepository.fetchOrNull()) {
        case Err(:final failure):
          return Err(failure);
        case Ok(:final value):
          previousConfig = value;
      }

      if (previousConfig != null && previousConfig.network != network) {
        return const Err(SilentUnsupportedNetwork());
      }

      // Validated before the teardown bracket too, for the same reason: a bad
      // config must abort while the session is still up and the account dir is
      // still in place. `parse` reports it as Err, where the constructor would
      // throw an ArgumentError past the `on Exception` boundary below.
      final SpBackendConfig config;
      switch (SpBackendConfig.parse(
        network: network,
        blindbitUrl: blindbitUrl,
        electrumUrl: electrumUrl,
        fetchConcurrencyFactor: fetchConcurrencyFactor,
        matchConcurrencyFactor: matchConcurrencyFactor,
      )) {
        case Err(:final failure):
          return Err(failure);
        case Ok(:final value):
          config = value;
      }

      final Secret secret;
      switch (await _getSpSecretUsecase.execute(network)) {
        case Ok(:final value):
          secret = value;
        case Err(:final failure):
          return Err(failure);
      }

      if (!await _hasConfig(previousConfig) ||
          !await _getSpFeatureGateUsecase.execute(
            network: network,
            config: previousConfig,
          )) {
        return const Err(SilentUnsupportedNetwork());
      }

      // Suppress the cubit self-heal for the whole dispose+create window so it
      // cannot re-establish (and double-create) the session mid-teardown.
      _repository.beginTeardown();
      try {
        if (await _repository.dispose() case Err(:final failure)) {
          return Err(failure);
        }

        // Move the current account dir aside so a failed create can roll back.
        if (await _files.backupAccountDir() case Err(:final failure)) {
          return Err(failure);
        }

        // Persist the config BEFORE the FFI create so a successful create
        // always implies a matching saved config. A save failure happens with
        // no live session yet, so there is nothing to roll back.
        final saved = await _configRepository.save(config);
        if (saved case Err(:final failure)) return Err(failure);
        final created = await _repository.createFromSecret(
          network: config.network,
          secret: secret,
          blindbitUrl: config.blindbitUrl,
          electrumUrl: config.electrumUrl,
          fetchConcurrencyFactor: config.fetchConcurrencyFactor,
          matchConcurrencyFactor: config.matchConcurrencyFactor,
        );
        if (created case Err(:final failure)) {
          await _rollback(previousConfig);
          // Forwarded as-is: no SP failure text is derived from the secret.
          return Err(failure);
        }

        // Now reachable: the datasource reports a failed delete instead of
        // swallowing it. Not fatal, the recreated wallet is already live and
        // the leftover dir is swept on the next revoke.
        if (await _files.discardBackup() case Err(:final failure)) {
          log.warning(
            'RecreateSpWalletUsecase: discard backup failed: '
            '${failure.runtimeType}',
          );
        }
        if (!await _getSpFeatureGateUsecase.execute(
          network: network,
          config: config,
        )) {
          return const Err(SilentUnsupportedNetwork());
        }
        return const Ok(null);
      } finally {
        _repository.endTeardown();
        // The session opened inside the bracket, where a sync tick is turned
        // away. Nothing else says that the bracket has ended.
        _repository.notifySetupChanged();
      }
    } on Exception catch (_) {
      // Fixed text: this block opens the account from the secret, so the
      // caught exception never reaches a log.
      return const Err(SilentUnexpected('SP wallet recreate failed'));
    }
  });

  Future<bool> _hasConfig(SpBackendConfig? captured) async =>
      switch (await _configRepository.fetchOrNull()) {
        Ok(:final value) => value == captured,
        Err() => false,
      };

  /// Undo a failed recreate: drop the half-built session, restore the backed-up
  /// account dir, revert the persisted config, and re-establish the previous
  /// session when its dir came back. Best effort throughout; the create failure
  /// is what the caller reports.
  Future<void> _rollback(SpBackendConfig? previousConfig) async {
    if (await _repository.dispose() case Err(:final failure)) {
      log.warning(
        'RecreateSpWalletUsecase: rollback dispose failed: '
        '${failure.runtimeType}',
      );
    }
    final restored = switch (await _files.restoreAccountDir()) {
      Ok(:final value) => value,
      Err(:final failure) => () {
        log.warning(
          'RecreateSpWalletUsecase: rollback restore failed: '
          '${failure.runtimeType}',
        );
        return false;
      }(),
    };
    // Always revert the config so a failed recreate never leaves the new
    // (unusable) config persisted: re-save the previous one if there was one,
    // else delete so the wallet reverts to not-set-up.
    final reverted = previousConfig != null
        ? await _configRepository.save(previousConfig)
        : await _configRepository.delete();
    if (reverted case Err(:final failure)) {
      log.warning(
        'RecreateSpWalletUsecase: rollback config revert failed: '
        '${failure.runtimeType}',
      );
    }
    // Re-establish the previous session only when its dir was restored. The
    // teardown bracket stays held: clearing it here would unblock every other
    // establishment across the awaits below, and with a concurrent revoke it
    // would also decrement a depth this frame does not own.
    if (restored) {
      if (await _ensureSpSessionUsecase.execute(allowDuringTeardown: true)
          case Err(:final failure)) {
        log.warning(
          'RecreateSpWalletUsecase: rollback re-establish failed: '
          '${failure.runtimeType}',
        );
      }
    }
  }
}
