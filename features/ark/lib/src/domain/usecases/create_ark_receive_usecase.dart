import 'package:ark/ark.dart';
import 'package:primitives/primitives.dart';

import '../ark_failure.dart';
import '../repositories/ark_preferences_repository.dart';
import '../repositories/ark_repository.dart';
import 'quote_ark_operation_usecase.dart';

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
        // A sync may hold Ark's writer lock: wait it out, as a quote does. A busy refusal comes before any address or invoice is made.
        var result = await _repository.receive(account, request);
        for (
          var attempt = 0;
          attempt < QuoteArkOperationUsecase.busyRetries &&
              result is Err<ArkReceiveDestination, ArkFailure> &&
              result.failure is ArkOperationBusyFailure;
          attempt++
        ) {
          await (_wait ?? Future<void>.delayed)(
            QuoteArkOperationUsecase.busyDelay,
          );
          result = await _repository.receive(account, request);
        }
        return result;
    }
  }
}
