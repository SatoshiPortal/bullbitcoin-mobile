import 'package:ark/ark.dart';
import 'package:primitives/primitives.dart';

import '../ark_busy_wait.dart';
import '../ark_failure.dart';
import '../repositories/ark_preferences_repository.dart';
import '../repositories/ark_repository.dart';

final class CreateArkReceiveUsecase {
  final ArkRepository _repository;
  final ArkPreferencesRepository _preferences;
  final Future<void> Function(Duration)? _wait;
  const CreateArkReceiveUsecase(
    this._repository,
    this._preferences, {
    this._wait,
  });

  Future<Result<ArkReceiveDestination, ArkFailure>> execute(
    ArkAccountId account,
    ArkReceiveRequest request,
  ) async {
    if (!NetworkCapabilities.supports(account.network, NetworkCapability.ark)) {
      return const Err(ArkNetworkUnavailableFailure());
    }
    switch (await _preferences.isEnabled(account)) {
      case Err(:final failure):
        return Err(failure);
      case Ok(value: false):
        return const Err(ArkDisabledFailure());
      case Ok():
        return waitWhileArkBusy(
          () => _repository.receive(account, request),
          wait: _wait,
        );
    }
  }
}
