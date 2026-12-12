import 'dart:async';

import 'package:primitives/primitives.dart';
import 'package:silent/src/domain/ports/sp_account_files_port.dart';
import 'package:silent/src/domain/repositories/sp_backend_config_repository.dart';
import 'package:silent/src/domain/silent_failure.dart';
import 'package:silent/src/domain/silent_send_link_availability.dart';
import 'package:silent/src/domain/sp_session_guard.dart';

class CheckSpWalletSetupUsecase {
  final SpBackendConfigRepository _configRepository;
  final SpAccountFilesPort _files;
  final SpSessionGuard? _guard;

  CheckSpWalletSetupUsecase({
    required this._configRepository,
    required this._files,
    this._guard,
  });

  /// The SP wallet is set up when a backend config is stored and no revocation
  /// is present. A failed config or revocation read is `Err`, never a silent
  /// "not set up".
  /// Keep in sync with `EnsureSpSessionUsecase`.
  Future<Result<bool, SilentFailure>> execute() async {
    final result = await _read();
    if (result case Ok(:final value)) {
      _configRepository.setIsSetUpNow(isSetUp: value);
    }
    return result;
  }

  Stream<SilentSendLinkChange> get linkConfigurationChanges =>
      Stream.multi((sink) {
        final config = _configRepository.networkObservations.listen(
          (_) => sink.addSync(SilentSendLinkChange.configuration),
        );
        final guard = _guard;
        final revocations = guard?.revocations.listen(
          (_) => sink.addSync(
            guard.isRevoking
                ? SilentSendLinkChange.revocation
                : SilentSendLinkChange.configuration,
          ),
        );
        sink.onCancel = () async {
          await config.cancel();
          await revocations?.cancel();
        };
      }, isBroadcast: true);

  /// Reuses the network from the normal wallet's config reads, and checks
  /// the local revocation marker without touching the keystore or runtime.
  Future<Result<SilentSendLinkAvailability, SilentFailure>> checkLink(
    BitcoinNetwork network, {
    required bool enabled,
  }) async {
    const revoked = Ok<SilentSendLinkAvailability, SilentFailure>(
      SilentSendLinkAvailability.revoked,
    );
    if (_guard?.isRevoking == true) return revoked;
    final observed = _configRepository.observedNetwork;
    final marker = await _files.hasRevocation();
    if (_guard?.isRevoking == true) return revoked;
    switch (marker) {
      case Ok(value: true):
        return revoked;
      case Err(:final failure):
        return Err(failure);
      case Ok():
        break;
    }
    if (!identical(observed, _configRepository.observedNetwork)) {
      return const Err(SilentSessionBusy('SP configuration changed'));
    }
    switch (observed) {
      case null:
        return const Err(
          SilentSessionBusy('SP configuration not yet observed'),
        );
      case Err(:final failure):
        return Err(failure);
      case Ok(:final value):
        // A closed gate is certain ineligibility only with a settled config.
        return Ok(
          enabled && value == network
              ? SilentSendLinkAvailability.available
              : SilentSendLinkAvailability.absent,
        );
    }
  }

  Future<Result<bool, SilentFailure>> _read() async {
    switch (await _configRepository.fetchOrNull()) {
      case Err(:final failure):
        return Err(failure);
      case Ok(value: null):
        return const Ok(false);
      case Ok():
        break;
    }

    return switch (await _files.hasRevocation()) {
      Ok(value: true) => const Ok(false),
      Ok() => const Ok(true),
      Err(:final failure) => Err(failure),
    };
  }
}
