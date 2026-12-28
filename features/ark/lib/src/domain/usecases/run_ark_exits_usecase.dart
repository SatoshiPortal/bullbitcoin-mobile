import 'package:ark/ark.dart';
import 'package:ark/ark_setup.dart' show ArkStageBudget;
import 'package:primitives/primitives.dart';

import '../ark_busy_wait.dart';
import '../ark_exit_fee_port.dart';
import '../ark_exit_funding.dart';
import '../ark_failure.dart';
import '../repositories/ark_repository.dart';
import 'pay_ark_exit_fees_usecase.dart';

/// Claims finished emergency exits to the wallet chosen when they started,
/// within the fee ceiling recorded then. A claim above that ceiling is not
/// made and stays for the user to review.
final class ClaimArkExitsUsecase {
  final ArkRepository _repository;
  final ArkStageBudget _budget;

  const ClaimArkExitsUsecase(this._repository, this._budget);

  Future<Result<List<ArkOperation>, ArkFailure>> execute(
    ArkAccountId account,
  ) async {
    if (!_budget.mayAdmitNextStage) return const Err(ArkOperationBusyFailure());
    if (!NetworkCapabilities.supports(account.network, NetworkCapability.ark)) {
      return const Err(ArkNetworkUnavailableFailure());
    }
    return _repository.claimAuthorized(account);
  }
}

/// Moves started emergency exits forward: broadcasts the transactions that
/// are due and pays their fees from Secure Bitcoin, at the rate the native
/// wallet picks. An exit that waits for funds is not a failure.
final class ProgressArkExitsUsecase {
  final ArkRepository _repository;
  final ArkStageBudget _budget;
  final ArkExitFeePort? _fees;
  final ArkExitFunding? _funding;
  final Future<void> Function(Duration)? _wait;

  const ProgressArkExitsUsecase(
    this._repository,
    this._budget, {
    this._fees,
    this._funding,
    this._wait,
  });

  Future<Result<void, ArkFailure>> execute(ArkAccountId account) async {
    if (!_budget.mayAdmitNextStage) return const Err(ArkOperationBusyFailure());
    if (!NetworkCapabilities.supports(account.network, NetworkCapability.ark)) {
      return const Err(ArkNetworkUnavailableFailure());
    }
    final fees = _fees, funding = _funding;
    final Result<void, ArkFailure> result;
    switch (await waitWhileArkBusy(
      () => _repository.progressStartedExits(account),
      wait: _wait,
    )) {
      case Err(:final failure):
        result = Err(failure);
      case Ok(:final value) when fees != null && funding != null:
        result = await PayArkExitFeesUsecase(
          _repository,
          fees,
          funding,
          wait: _wait,
        ).execute(account, value);
      case Ok():
        result = const Ok(null);
    }
    // Busy only means that another pass holds the wallet.
    if (result case Err(:final failure)
        when failure is! ArkOperationBusyFailure) {
      funding?.failed();
    }
    return result;
  }
}
