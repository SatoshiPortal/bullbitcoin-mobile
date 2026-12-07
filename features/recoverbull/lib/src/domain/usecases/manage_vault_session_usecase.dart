import 'dart:async';

import 'package:primitives/primitives.dart';
import 'package:secrets/secrets.dart' show VaultKey;

import '../entities/backup_settings.dart';
import '../entities/encrypted_vault.dart';
import '../entities/vault_completion.dart';
import '../entities/vault_provider.dart';
import '../recoverbull_failure.dart';
import '../repositories/backup_metadata_repository.dart';
import '../repositories/key_server_repository.dart';
import 'complete_vault_usecase.dart';
import 'create_and_store_vault_usecase.dart';
import 'fetch_vault_key_usecase.dart';
import 'open_key_server_usecase.dart';

/// Owns exactly one flow session. Retry probes it; new route closes only it.
/// No listener, initialization or readiness event acquires a route implicitly.
final class ManageVaultSessionUsecase {
  final BackupMetadataRepository _metadata;
  final OpenKeyServerUsecase _open;
  final FetchVaultKeyUsecase _fetch;
  final CreateAndStoreVaultUsecase _create;
  final CompleteVaultUsecase _complete;
  KeyServerRepository? _server;
  BackupSettings? _settings;
  Completer<void>? _active;
  // Whether _active is a connect, the only run Snowflake may supersede.
  bool _activeIsConnect = false;
  final Set<Completer<void>> _pending = {};
  // Bumped by a superseding connect; an older run then abandons its work.
  int _epoch = 0;
  bool _closed = false;
  Future<void>? _closing;

  ManageVaultSessionUsecase(
    this._metadata,
    this._open,
    this._fetch,
    this._create,
    this._complete,
  );

  bool get hasPendingProviderSave => _create.hasPendingProviderSave;

  /// [restartTor] restarts a Tor bootstrap that failed or stalled, as Retry
  /// does when Tor is not ready; [viaSnowflake] restarts it through Snowflake.
  /// New route only replaces this flow's circuit. [onProbe] receives when the
  /// key-server probe will give up, once Tor has delivered a route.
  ///
  /// [viaSnowflake] supersedes a connect still in flight: the older attempt
  /// stops, closes anything it opened and reports a cancellation, so its late
  /// result never lands.
  Future<Result<void, RecoverBullFailure>> connect({
    bool newRoute = false,
    bool restartTor = false,
    bool viaSnowflake = false,
    void Function(DateTime deadline)? onProbe,
  }) => _run(
    (server, _) {
      onProbe?.call(DateTime.now().add(server.operationTimeout));
      return server.probe();
    },
    newRoute: newRoute || restartTor || viaSnowflake,
    restartTor: restartTor || viaSnowflake,
    viaSnowflake: viaSnowflake,
    supersede: viaSnowflake,
    isConnect: true,
  );

  Future<Result<VaultCompletion, RecoverBullFailure>> create({
    required VaultProvider provider,
    required String password,
    bool passphraseWarningAccepted = false,
  }) {
    if (hasPendingProviderSave) {
      return Future.value(const Err(VaultContextChangedFailure()));
    }
    return _run(
      (server, settings) => _create.execute(
        settings: settings,
        server: server,
        provider: provider,
        password: password,
        passphraseWarningAccepted: passphraseWarningAccepted,
      ),
    );
  }

  /// Without [provider], the vault goes where the user first chose.
  Future<Result<VaultCompletion, RecoverBullFailure>> retryProviderSave([
    VaultProvider? provider,
  ]) async {
    if (_closed) return const Err(VaultCancelledFailure());
    if (_active != null) return const Err(VaultContextChangedFailure());
    final active = Completer<void>();
    _active = active;
    _activeIsConnect = false;
    _pending.add(active);
    try {
      // Saving an already sealed vault needs neither consent nor a Tor route.
      return await _create.retryProviderSave(provider);
    } finally {
      if (identical(_active, active)) _active = null;
      _pending.remove(active);
      active.complete();
    }
  }

  /// Drops the sealed vault waiting for its provider write, so a new password can be chosen.
  bool abandonPendingProviderSave() =>
      _active == null && _create.abandonPendingProviderSave();

  Future<Result<VaultCompletion, RecoverBullFailure>> verify({
    required EncryptedVault vault,
    required String password,
    required BitcoinNetwork? recoveryNetwork,
    String passphrase = '',
    bool allowUnverified = false,
  }) => _run((server, settings) async {
    final fetched = await _fetch.execute(
      settings: settings,
      server: server,
      vault: vault,
      password: password,
    );
    if (_closed) return const Err(VaultCancelledFailure());
    if (!await _current(settings)) {
      return const Err(VaultContextChangedFailure());
    }
    switch (fetched) {
      case Err(:final failure):
        return Err(failure);
      case Ok(:final value):
        return _complete.execute(
          vault: vault,
          key: value.key,
          recoveryNetwork: recoveryNetwork,
          cancelled: () => _closed,
          capturedSettings: settings,
          passphrase: passphrase,
          allowUnverified: allowUnverified,
        );
    }
  });

  /// The screen retains this operation-scoped key and its settings only while
  /// protected. Retrying the passphrase never fetches the server key again.
  Future<Result<({VaultKey key, BackupSettings settings}), RecoverBullFailure>>
  verificationKey({required EncryptedVault vault, required String password}) =>
      _run((server, settings) async {
        final fetched = await _fetch.execute(
          settings: settings,
          server: server,
          vault: vault,
          password: password,
        );
        if (_closed) return const Err(VaultCancelledFailure());
        if (!await _current(settings)) {
          return const Err(VaultContextChangedFailure());
        }
        return fetched.map((value) => (key: value.key, settings: settings));
      });

  Future<Result<VaultKey, RecoverBullFailure>> reveal({
    required EncryptedVault vault,
    required String password,
  }) => _run((server, settings) async {
    final fetched = await _fetch.execute(
      settings: settings,
      server: server,
      vault: vault,
      password: password,
    );
    if (_closed) return const Err(VaultCancelledFailure());
    if (!await _current(settings)) {
      return const Err(VaultContextChangedFailure());
    }
    if (_closed) return const Err(VaultCancelledFailure());
    return fetched.map((value) => value.key);
  });

  Future<bool> _current(BackupSettings expected) async =>
      switch (await _metadata.settings()) {
        Ok(:final value) =>
          value.permissionGranted &&
              value.server == expected.server &&
              value.sameGeneration(expected),
        Err() => false,
      };

  Future<Result<T, RecoverBullFailure>> _run<T>(
    Future<Result<T, RecoverBullFailure>> Function(
      KeyServerRepository server,
      BackupSettings settings,
    )
    action, {
    bool newRoute = false,
    bool restartTor = false,
    bool viaSnowflake = false,
    bool supersede = false,
    bool isConnect = false,
  }) async {
    if (_closed) return const Err(VaultCancelledFailure());
    // A supersede only replaces a connect; creating, verifying or revealing
    // is never abandoned by it.
    if (_active != null && !(supersede && _activeIsConnect)) {
      return const Err(VaultContextChangedFailure());
    }
    final mine = supersede ? ++_epoch : _epoch;
    bool stale() => mine != _epoch;
    final active = Completer<void>();
    _active = active;
    _activeIsConnect = isConnect;
    _pending.add(active);
    try {
      final BackupSettings settings;
      switch (await _metadata.settings()) {
        case Err(:final failure):
          return Err(failure);
        case Ok(:final value):
          settings = value;
      }
      if (!settings.permissionGranted) {
        return const Err(VaultContextChangedFailure());
      }
      if (_closed || stale()) return const Err(VaultCancelledFailure());
      var server = _server;
      if (server != null &&
          (newRoute ||
              _settings?.server != settings.server ||
              !(_settings?.sameGeneration(settings) ?? false))) {
        _server = null;
        await server.close();
        server = null;
      }
      if (_closed || stale()) return const Err(VaultCancelledFailure());
      if (server == null) {
        switch (await _open.execute(
          expected: settings,
          restartEmbedded: restartTor,
          viaSnowflake: viaSnowflake,
        )) {
          case Err(:final failure):
            return Err(failure);
          case Ok(:final value):
            // Never store a handle nobody will close: a stale or closing run
            // releases what it opened before anything can overwrite _server.
            if (stale() || _closed) {
              await value.close();
              return const Err(VaultCancelledFailure());
            }
            server = value;
            _server = value;
            _settings = settings;
        }
      }
      if (_closed || stale()) return const Err(VaultCancelledFailure());
      final result = await action(server, settings);
      if (stale()) return const Err(VaultCancelledFailure());
      // A dead local Tor session never recovers: the next action opens a new one.
      if (result
          case Err(
            failure: KeyServerFailure(
              cause: KeyServerUnreachableCause.proxyGone,
            ),
          )
          when identical(_server, server)) {
        _server = null;
        await server.close();
      }
      return result;
    } finally {
      if (identical(_active, active)) _active = null;
      _pending.remove(active);
      active.complete();
    }
  }

  Future<void> close() {
    _closed = true;
    _create.close();
    return _closing ??= _close();
  }

  Future<void> _close() async {
    await Future.wait(_pending.map((run) => run.future).toList());
    final server = _server;
    _server = null;
    _settings = null;
    await server?.close();
  }
}
