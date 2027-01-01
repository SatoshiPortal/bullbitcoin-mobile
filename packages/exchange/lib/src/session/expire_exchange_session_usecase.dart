import '../setup/exchange_access_lifecycle.dart';

import 'package:exchange/exchange.dart';
import 'package:primitives/primitives.dart';

class ExpireExchangeSessionUsecase {
  const ExpireExchangeSessionUsecase(this._repository);
  final ExchangeAccessLifecycle _repository;
  Future<Result<void, ExchangeFailure>> execute({
    required int epoch,
    required ExchangeEnvironment environment,
  }) => _repository.expireSession(epoch: epoch, environment: environment);
}
