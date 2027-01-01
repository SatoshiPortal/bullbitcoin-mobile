import 'package:ark/ark.dart';
import 'package:primitives/primitives.dart';

import '../ark_busy_wait.dart';
import '../ark_exit_fee_port.dart';
import '../ark_exit_funding.dart';
import '../ark_failure.dart';
import '../repositories/ark_repository.dart';

/// Pays the fees started emergency exits wait for, from Secure Bitcoin, as
/// the user accepted when starting them. Without the funds the exits wait,
/// and [ArkExitFunding.needed] says how much to add. When the exits would
/// cost more than [maxCostMultiple] times what the user accepted, nothing is
/// paid until they accept the new total or fees come down.
final class PayArkExitFeesUsecase {
  static final maxCostMultiple = BigInt.from(3);

  /// Left over the estimate, so the last payment still has change to return.
  static final margin = Sats.fromInt(1000);

  final ArkRepository _repository;
  final ArkExitFeePort _port;
  final ArkExitFunding _funding;
  final Future<void> Function(Duration)? _wait;

  const PayArkExitFeesUsecase(
    this._repository,
    this._port,
    this._funding, {
    this._wait,
  });

  Future<Result<void, ArkFailure>> execute(
    ArkAccountId account,
    ArkExitFees fees,
  ) async {
    _funding.fees = fees;
    if (fees.due.isEmpty) {
      _funding.proceeds();
      return const Ok(null);
    }
    if (fees.total.value > fees.accepted.value * maxCostMultiple) {
      _funding.waitForApproval(fees);
      return const Ok(null);
    }
    await _port.synchronize(account);
    for (final fee in fees.due) {
      switch (await _port.pay(
        account,
        fee,
        broadcast: (child, cost) => waitWhileArkBusy(
          () => _repository.payExitFee(account, fee, child: child, cost: cost),
          wait: _wait,
        ),
      )) {
        case Ok(value: true):
          continue;
        case Ok():
          // The next pass pays the others, from an up to date wallet.
          _funding.proceeds();
          return const Ok(null);
        case Err(failure: ArkPaymentInsufficientFundsFailure()):
          return _short(account, fees);
        case Err(failure: ArkOperationBusyFailure()):
          // It never got its turn, so nothing was sent.
          _funding.failed();
          return const Err(ArkOperationBusyFailure());
        case Err(:final failure):
          return Err(failure);
      }
    }
    _funding.proceeds();
    return const Ok(null);
  }

  Future<Result<void, ArkFailure>> _short(
    ArkAccountId account,
    ArkExitFees fees,
  ) async {
    // Every exit already has a fee: only a raise could not be paid.
    if (fees.remaining.value == BigInt.zero) {
      _funding.proceeds();
      return const Ok(null);
    }
    switch (await _port.funds(account)) {
      case Err(:final failure):
        return Err(failure);
      case Ok(value: (:final total, :final unconfirmed)):
        final lacking = fees.remaining.value + margin.value - total.value;
        if (lacking > BigInt.zero) {
          _funding.waitFor(Sats(lacking));
        } else if (unconfirmed.value > BigInt.zero) {
          // Enough once its change confirms, at the next block.
          _funding.proceeds();
        } else {
          _funding.waitFor(margin);
        }
        return const Ok(null);
    }
  }
}
