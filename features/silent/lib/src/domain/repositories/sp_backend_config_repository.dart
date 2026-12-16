import 'package:primitives/primitives.dart';
import 'package:silent/src/domain/entities/sp_backend_config.dart';
import 'package:silent/src/domain/silent_failure.dart';
import 'package:meta/meta.dart';

/// Persists the [SpBackendConfig] so the live session can be reconstructed via
/// `createFromSecret` on every load, instead of relying on `SpAccount.load`
/// reading a config file the FFI create path never writes.
abstract interface class SpBackendConfigRepository {
  /// Published by ordinary storage access, not by a link. Null is unread
  /// or being changed; Ok(null) alone means no stored configuration.
  Result<BitcoinNetwork?, SilentFailure>? get observedNetwork;
  Stream<void> get networkObservations;

  /// Synchronous view of "the SP wallet is set up", for the GoRouter redirect
  /// that gates SP routes and cannot await.
  ///
  /// `CheckSpWalletSetupUsecase` stays the authority; this is the cached view
  /// of its last answer, refreshed on every check and written directly by
  /// create and revoke so a redirect in the same turn as the navigation that
  /// follows already sees the new value. Kept here rather than in a separate
  /// holder so one object owns the value.
  bool get isSetUpNow;

  /// Update the cached view. Called by the setup check, create, and revoke.
  void setIsSetUpNow({required bool isSetUp});

  /// Persist the config. This is a try/catch boundary; a storage write failure
  /// is `Err`, never a throw.
  @useResult
  Future<Result<void, SilentFailure>> save(SpBackendConfig config);

  /// Read the stored config. `Ok(null)` when nothing is stored; `Err` with
  /// [SilentConfigInvalid] when the stored JSON is corrupt or names an unknown
  /// network, or [SilentUnexpected] when the storage read itself failed (a locked
  /// keystore). This is a try/catch boundary; callers never see a raw
  /// exception.
  @useResult
  Future<Result<SpBackendConfig?, SilentFailure>> fetch();

  /// Drop the stored config. This is a try/catch boundary; a storage delete
  /// failure is `Err`, never a throw.
  @useResult
  Future<Result<void, SilentFailure>> delete();
}

extension SpBackendConfigRepositoryX on SpBackendConfigRepository {
  /// The stored config, treating a corrupt or unknown-network config as absent:
  /// `Ok(null)` for both "nothing stored" and [SilentConfigInvalid], since setup
  /// overwrites a corrupt config anyway.
  ///
  /// A storage read failure stays `Err`. A keystore that cannot be read is not
  /// the same as "no wallet", and folding it to null lets a second setup run
  /// over a live one.
  @useResult
  Future<Result<SpBackendConfig?, SilentFailure>> fetchOrNull() async =>
      switch (await fetch()) {
        Ok(:final value) => Ok(value),
        Err(failure: SilentConfigInvalid()) => const Ok(null),
        Err(:final failure) => Err(failure),
      };
}
