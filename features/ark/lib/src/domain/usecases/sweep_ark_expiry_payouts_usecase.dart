import 'package:ark/ark.dart';
import 'package:ark/ark_setup.dart' show ArkStageBudget;
import 'package:primitives/primitives.dart';

import '../ark_bitcoin_destination_port.dart';
import '../ark_failure.dart';
import '../repositories/ark_repository.dart';

/// Sends on what the server paid for expired VTXOs to the Secure Bitcoin wallet the account belongs to. A destination address is taken and labelled only once a payout is seen on-chain; without one, nothing is sent and the payout stays where the server paid it. Foreground only. The txid sent on this pass, or null.
final class SweepArkExpiryPayoutsUsecase {
  final ArkRepository _repository;
  final ArkStageBudget _budget;
  final ArkBitcoinDestinationPort _destination;
  const SweepArkExpiryPayoutsUsecase(
    this._repository,
    this._budget,
    this._destination,
  );

  Future<Result<String?, ArkFailure>> execute(ArkAccountId account) async {
    if (!_budget.mayAdmitNextStage) return const Err(ArkOperationBusyFailure());
    if (!NetworkCapabilities.supports(account.network, NetworkCapability.ark)) {
      return const Err(ArkNetworkUnavailableFailure());
    }
    final swept = await _repository.sweepExpiryPayouts(
      account,
      destination: () async {
        if (await _destination.defaultWallet(account) case Ok(
          value: final walletId,
        )) {
          if (await _destination.labelledAddress(walletId) case Ok(
            :final value,
          )) {
            return value;
          }
        }
        return null;
      },
    );
    // Again on every pass that sends the same sweep again. Best effort: the address already carries the label.
    if (swept case Ok(value: final txid?)) {
      if (await _destination.defaultWallet(account) case Ok(
        value: final walletId,
      )) {
        final _ = await _destination.labelTransaction(walletId, txid);
      }
    }
    return swept;
  }
}
