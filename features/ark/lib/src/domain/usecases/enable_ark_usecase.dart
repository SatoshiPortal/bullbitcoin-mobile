import 'package:ark/ark.dart';
import 'package:primitives/primitives.dart';

import '../ark_busy_wait.dart';
import '../ark_failure.dart';
import '../ark_provisioning_port.dart';
import '../repositories/ark_repository.dart';
import '../repositories/ark_preferences_repository.dart';

final class EnableArkUsecase {
  final ArkRepository _repository;
  final ArkProvisioningPort _provisioning;
  final ArkPreferencesRepository _preferences;
  final Future<void> Function(Duration)? _wait;
  const EnableArkUsecase(
    this._repository,
    this._preferences,
    this._provisioning, {
    this._wait,
  });

  Future<Result<ArkSnapshot, ArkFailure>> execute(
    ArkAccountConfig config, {
    required bool privacyDisclosureAccepted,
  }) async {
    if (!privacyDisclosureAccepted) {
      return const Err(ArkPrivacyDisclosureFailure());
    }
    if (!NetworkCapabilities.supports(
      config.id.network,
      NetworkCapability.ark,
    )) {
      return const Err(ArkNetworkUnavailableFailure());
    }
    final result = await waitWhileArkBusy(
      () => _provisioning.run(config, () => _repository.create(config)),
      wait: _wait,
    );
    if (result case Ok(:final value)) {
      if (value.account != config.id) return const Err(ArkUnexpectedFailure());
      // A recovery in progress goes on with each synchronization, which only an enabled account gets.
      if (value.recovery != ArkRecoveryStatus.complete &&
          value.recovery != ArkRecoveryStatus.incomplete) {
        return const Err(ArkAccountRecoveryFailure());
      }
      final stored = await _preferences.setEnabled(config.id, true);
      if (stored case Err(:final failure)) return Err(failure);
    }
    return result;
  }
}
