import '../sp_session_guard.dart';
import '../sp_config.dart';

import 'package:preferences/preferences.dart';
import 'package:silent/src/domain/ports/sp_account_files_port.dart';
import 'package:silent/src/domain/repositories/sp_account_repository.dart';
import 'package:silent/src/domain/repositories/sp_backend_config_repository.dart';
import 'package:primitives/primitives.dart';
import 'package:silent/src/domain/entities/sp_backend_config.dart';
import 'package:silent/src/domain/silent_failure.dart';
import 'package:silent/src/domain/usecases/get_sp_secret_usecase.dart';
import 'package:silent/src/domain/usecases/scan_sp_wallet_usecase.dart';
import 'package:bull_logger/bull_logger.dart';
import 'package:meta/meta.dart';
import 'package:secrets/secrets.dart' show Secret;

/// Orchestrates SP wallet creation for the setup flow: gate on superuser +
/// dev mode, block a double setup, clear any stale revoked state, then create
/// the on-disk account.
class CreateSpWalletUsecase {
  final GetSpSecretUsecase _getSpSecretUsecase;
  final Preferences _settingsRepository;
  final SpAccountRepository _repository;
  final SpAccountFilesPort _files;
  final SpBackendConfigRepository _configRepository;
  final ScanSpWalletUsecase _scanSpWalletUsecase;

  final SpSessionGuard _guard;

  CreateSpWalletUsecase({
    SpSessionGuard? guard,
    required this._getSpSecretUsecase,
    required this._settingsRepository,
    required this._repository,
    required this._files,
    required this._configRepository,
    required this._scanSpWalletUsecase,
  }) : _guard = guard ?? SpSessionGuard();

  /// [scanFromNow] seeds the scan cursor at the current tip so the wallet skips
  /// its history. Leave it false to let the user pick a start height instead.
  @useResult
  Future<Result<void, SilentFailure>> execute({
    required BitcoinNetwork network,
    required String blindbitUrl,
    required String electrumUrl,
    required bool scanFromNow,
    ({Fingerprint parent, bool Function() current})? recovery,
  }) => _guard.exclusive(
    () => _create(
      network: network,
      blindbitUrl: blindbitUrl,
      electrumUrl: electrumUrl,
      scanFromNow: scanFromNow,
      recovery: recovery,
    ),
  );

  Future<Result<void, SilentFailure>> _create({
    required BitcoinNetwork network,
    required String blindbitUrl,
    required String electrumUrl,
    required bool scanFromNow,
    required ({Fingerprint parent, bool Function() current})? recovery,
  }) async {
    var replacingOnDisk = false;
    // Outer boundary: any Exception from the settings/secret/sentinel/save reads
    // becomes an Err so execute() is total.
    try {
      final settingsRead = await _settingsRepository.fetch();
      final settings = settingsRead.fold((value) => value, (_) => null);
      if (settings == null) return _preferencesReadFailure();
      if (settings.isSuperuser != true) {
        return const Err(SilentRequiresSuperuser());
      }
      if (settings.isDevModeEnabled != true) {
        return const Err(SilentRequiresDevMode());
      }

      final active = BitcoinNetwork.values.firstWhere(
        (network) => network.env == settings.environment.networkEnv,
      );
      if (network != active) {
        log.warning('Capability refused feature=sp reason=unsupported');
        return const Err(SilentUnsupportedNetwork());
      }
      if (!NetworkCapabilities.supports(
        network,
        NetworkCapability.silentPayments,
      )) {
        log.warning('Capability refused feature=sp reason=unsupported');
        return const Err(SilentUnsupportedNetwork());
      }

      final bool replacingRevoked;
      switch (await _files.hasRevocation()) {
        case Err(:final failure):
          return Err(failure);
        case Ok(:final value):
          replacingRevoked = value;
      }

      // A stored config with no revocation means the wallet is already set
      // up; refuse a second setup. A failed read is Err, like the sentinel read
      // above: reading it as "no wallet" would run this create over a live one.
      final SpBackendConfig? storedConfig;
      switch (await (recovery == null
          ? _configRepository.fetchOrNull()
          : _configRepository.fetch())) {
        case Err(:final failure):
          return Err(failure);
        case Ok(:final value):
          storedConfig = value;
      }
      if (storedConfig != null && storedConfig.network != network) {
        return const Err(SilentUnsupportedNetwork());
      }
      if (recovery != null) {
        if (!recovery.current() ||
            storedConfig != null ||
            _repository.hasSession) {
          return const Err(
            SilentUnexpected('Silent recovery scope unavailable'),
          );
        }
        switch (await _files.accountDirExists()) {
          case Err(:final failure):
            return Err(failure);
          case Ok(value: true):
            return const Err(
              SilentAlreadySetUp('Silent account directory exists'),
            );
          case Ok():
            break;
        }
      }
      if (!replacingRevoked && storedConfig != null) {
        return const Err(SilentAlreadySetUp('SP wallet already set up'));
      }

      final Secret secret;
      switch (await _getSpSecretUsecase.execute(network)) {
        case Ok(:final value):
          secret = value;
        case Err(:final failure):
          return Err(failure);
      }

      if (recovery != null &&
          (secret.id != recovery.parent || !recovery.current())) {
        return const Err(SilentUnexpected('Silent recovery scope unavailable'));
      }
      if (!await _hasConfig(storedConfig)) {
        return const Err(SilentUnsupportedNetwork());
      }
      if (await _checkActive(network) case final Err<void, SilentFailure> err) {
        return err;
      }
      if (replacingRevoked) {
        _repository.beginTeardown();
        replacingOnDisk = true;
        // Promote a legacy sentinel before deleting its directory. Keep the
        // receipt through retries, including a crash after the config save.
        if (await _files.preserveRevocation() case Err(:final failure)) {
          return Err(failure);
        }
        if (_repository.hasSession) {
          if (await _repository.dispose() case Err(:final failure)) {
            return Err(failure);
          }
        }
        if (await _files.deleteOrphanBackups() case Err(:final failure)) {
          return Err(failure);
        }
        if (await _files.deleteAccountDir() case Err(:final failure)) {
          return Err(
            SilentSetupCleanupFailed(
              'Failed to clear stale SP wallet state: ${failure.logMessage}',
            ),
          );
        }
      }

      // Validated here, before the FFI create, so the same checked config is
      // used to create and then saved. `parse` reports a broken invariant as
      // Err: the constructor throws an ArgumentError, which is an Error and so
      // would escape the `on Exception` boundary below.
      final SpBackendConfig config;
      switch (SpBackendConfig.parse(
        network: network,
        blindbitUrl: blindbitUrl,
        electrumUrl: electrumUrl,
        // Discover all historical amounts even if the old installation used
        // a smaller threshold than the current setup default.
        minScanAmountSat: recovery == null
            ? SpConfig.defaultMinScanAmountSat
            : 0,
      )) {
        case Err(:final failure):
          return Err(failure);
        case Ok(:final value):
          config = value;
      }
      // Persist the backend config BEFORE the FFI create so a successful create
      // always implies a matching saved config (the FFI create path writes no
      // reloadable config file). Mirrors recreate.
      if (recovery != null && !recovery.current()) {
        return const Err(SilentUnexpected('Silent recovery scope unavailable'));
      }
      if (await _configRepository.save(config) case Err(:final failure)) {
        return Err(failure);
      }
      if (recovery != null && !recovery.current()) {
        final rollback = await _configRepository.delete();
        if (rollback case Err(:final failure)) return Err(failure);
        return const Err(SilentUnexpected('Silent recovery scope unavailable'));
      }
      final created = await _repository.createFromSecret(
        network: config.network,
        secret: secret,
        blindbitUrl: config.blindbitUrl,
        electrumUrl: config.electrumUrl,
        fetchConcurrencyFactor: config.fetchConcurrencyFactor,
        matchConcurrencyFactor: config.matchConcurrencyFactor,
        minScanAmountSat: config.minScanAmountSat,
        notifySetup: !replacingRevoked,
      );
      if (created case Err(:final failure)) {
        if (replacingRevoked) {
          // Native open can create the directory before reporting failure.
          return await _abortReplacement(failure);
        }
        // Fresh setup must not leave a config that blocks its next attempt.
        if (await _configRepository.delete() case Err(
          failure: final deleteFailure,
        )) {
          log.warning(
            'CreateSpWalletUsecase: config rollback delete failed: '
            '${deleteFailure.logMessage}',
          );
        }
        // Forwarded as-is: no SP failure text is derived from the secret.
        return Err(failure);
      }
      // The receipt is the commit boundary for a replacement. Before it is
      // removed, ordinary open refuses even a valid config and a retry may
      // discard the unfinished account; afterwards no optional work matters.
      if (replacingRevoked) {
        if (await _checkActive(network) case Err(:final failure)) {
          return await _abortReplacement(failure);
        }
        // The active-network read can suspend. Check the recovery scope after
        // it and start the commit without any further await.
        if (recovery != null && !recovery.current()) {
          return await _abortReplacement(
            const SilentUnexpected('Silent recovery scope unavailable'),
          );
        }
        if (await _files.clearRevocationReceipt() case Err(:final failure)) {
          return await _abortReplacement(failure);
        }
        _configRepository.setIsSetUpNow(isSetUp: true);
        _repository.endTeardown();
        replacingOnDisk = false;
        _repository.notifySetupChanged();
        if (scanFromNow) {
          if (await _checkActive(network) case Ok()) {
            await _seedScanCursor();
          }
        }
        return const Ok(null);
      }
      if (await _checkActive(network) case final Err<void, SilentFailure> err) {
        return err;
      }
      if (scanFromNow) await _seedScanCursor();
      if (await _checkActive(network) case final Err<void, SilentFailure> err) {
        return err;
      }
      _configRepository.setIsSetUpNow(isSetUp: true);
      return const Ok(null);
    } on Exception catch (_) {
      // Fixed text: this block opens the account from the secret, so the
      // caught exception never reaches a log.
      return const Err(SilentUnexpected('SP wallet create failed'));
    } finally {
      if (replacingOnDisk) _repository.endTeardown();
    }
  }

  Future<Err<void, SilentFailure>> _abortReplacement(
    SilentFailure cause,
  ) async {
    // The receipt stays in place. Only discard the attempt's config and
    // directory once the unpublished native session is confirmed closed.
    if (await _repository.dispose() case Err(:final failure)) {
      return Err(failure);
    }
    if (await _configRepository.delete() case Err(:final failure)) {
      return Err(failure);
    }
    if (await _files.deleteAccountDir() case Err(:final failure)) {
      return Err(failure);
    }
    return Err(cause);
  }

  Future<bool> _hasConfig(SpBackendConfig? captured) async =>
      switch (await _configRepository.fetchOrNull()) {
        Ok(:final value) => value == captured,
        Err() => false,
      };

  Future<Result<void, SilentFailure>> _checkActive(
    BitcoinNetwork network,
  ) async {
    final Result<SettingsEntity, PreferencesFailure> read;
    try {
      read = await _settingsRepository.fetch();
    } on Exception {
      return _preferencesReadFailure();
    }
    final settings = read.fold((value) => value, (_) => null);
    if (settings == null) return _preferencesReadFailure();
    final active =
        settings.isSuperuser == true &&
        settings.isDevModeEnabled == true &&
        network.env == settings.environment.networkEnv &&
        NetworkCapabilities.supports(network, NetworkCapability.silentPayments);
    return active ? const Ok(null) : const Err(SilentUnsupportedNetwork());
  }

  Err<void, SilentFailure> _preferencesReadFailure() =>
      const Err(SilentUnexpected('SP wallet create failed'));

  /// Scan tip to tip, which covers roughly no blocks and exists only to record
  /// a cursor. A failure leaves the cursor unset, which just means the user
  /// starts the first scan by hand, so it must not fail a setup whose wallet
  /// and config already exist.
  Future<void> _seedScanCursor() async {
    try {
      final int tip;
      switch (await _repository.currentBlockHeight()) {
        case Err(:final failure):
          log.warning('SP scan cursor seed failed: ${failure.logMessage}');
          return;
        case Ok(:final value):
          tip = value;
      }
      final result = await _scanSpWalletUsecase.execute(startHeight: tip);
      if (result case Err(:final failure)) {
        log.warning('SP scan cursor seed failed: ${failure.logMessage}');
      }
    } catch (e) {
      log.warning('SP scan cursor seed failed: $e');
    }
  }
}
