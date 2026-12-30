import 'package:primitives/primitives.dart';
import 'package:bull_exchange/src/recipients/domain/usecases/get_recipients_environment_usecase.dart';
import 'package:exchange/exchange.dart';

/// Emits the status of a SEPA recipient's virtual payee, activates it when
/// there is none, then emits each new status until it is active. It checks often at first,
/// because activation usually takes a few seconds, then less often. A
/// failure, an active status or a status this build doesn't know is the last
/// event.
class WatchSepaVirtualPayeeActivationUsecase {
  final ExchangeRecipients _sepaVirtualPayeeRepository;
  final GetRecipientsEnvironmentUsecase _getRecipientsEnvironmentUsecase;
  final Duration _initialPollInterval;
  final int _initialPolls;
  final Duration _pollInterval;

  const WatchSepaVirtualPayeeActivationUsecase({
    required this._sepaVirtualPayeeRepository,
    required this._getRecipientsEnvironmentUsecase,
    this._initialPollInterval = const Duration(seconds: 1),
    this._initialPolls = 8,
    this._pollInterval = const Duration(seconds: 5),
  });

  Stream<Result<SepaVirtualPayeeStatus, RecipientsFailure>> execute({
    required String recipientId,
  }) async* {
    final ExchangeEnvironment environment;
    switch (await _getRecipientsEnvironmentUsecase.execute()) {
      case Ok(:final value):
        environment = exchangeEnvironmentOf(value);
      case Err(:final failure):
        yield Err(failure);
        return;
    }

    final initialStatus = await _findStatus(recipientId, environment);
    SepaVirtualPayeeStatus status;
    switch (initialStatus) {
      case Ok(:final value):
        status = value;
      case Err(:final failure):
        yield Err(failure);
        return;
    }

    yield Ok(status);
    if (!status.exists) {
      switch (await _sepaVirtualPayeeRepository.activate(
        recipientId: recipientId,
        environment: environment,
      )) {
        case Ok(:final value):
          if (value != status) yield Ok(value);
          status = value;
        case Err(:final failure):
          yield Err(failure);
          return;
      }
    }

    var polls = 0;
    while (!status.isTerminal) {
      await Future<void>.delayed(
        polls < _initialPolls ? _initialPollInterval : _pollInterval,
      );
      polls++;
      switch (await _findStatus(recipientId, environment)) {
        case Ok(:final value):
          if (value != status) yield Ok(value);
          status = value;
        case Err(:final failure):
          yield Err(failure);
          return;
      }
    }
  }

  Future<Result<SepaVirtualPayeeStatus, RecipientsFailure>> _findStatus(
    String recipientId,
    ExchangeEnvironment environment,
  ) async {
    final result = await _sepaVirtualPayeeRepository.findStatus(
      recipientId: recipientId,
      environment: environment,
    );
    return switch (result) {
      Ok(value: final SepaVirtualPayeeStatus status) => Ok(status),
      Ok(value: null) => const Err(
        RecipientsUnexpectedFailure('The SEPA recipient was not found'),
      ),
      Err(:final failure) => Err(failure),
    };
  }
}
