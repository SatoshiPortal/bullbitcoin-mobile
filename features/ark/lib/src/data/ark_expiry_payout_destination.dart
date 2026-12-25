import 'package:ark/ark.dart';
import 'package:primitives/primitives.dart';

import '../domain/ark_expiry_payout_destination_port.dart';
import '../domain/ark_failure.dart';

/// Expiry payouts go on to the Secure Bitcoin wallet the Ark account belongs to, at a fresh address that is labelled before anything is sent to it.
final class WalletArkExpiryPayoutDestination
    implements ArkExpiryPayoutDestinationPort {
  final Future<Result<String, ArkFailure>> Function(ArkAccountId account)
  _sourceWallet;
  final Future<Result<String, ArkFailure>> Function(String walletId)
  _nextAddress;
  final Future<Result<void, ArkFailure>> Function(
    String walletId, {
    String? address,
    String? transactionId,
  })
  _label;

  const WalletArkExpiryPayoutDestination({
    required this._sourceWallet,
    required this._nextAddress,
    required this._label,
  });

  @override
  Future<Result<String, ArkFailure>> labelledAddress(
    ArkAccountId account,
  ) async {
    final String walletId;
    switch (await _sourceWallet(account)) {
      case Err(:final failure):
        return Err(failure);
      case Ok(:final value):
        walletId = value;
    }
    final String address;
    switch (await _nextAddress(walletId)) {
      case Err(:final failure):
        return Err(failure);
      case Ok(:final value):
        address = value;
    }
    return switch (await _label(walletId, address: address)) {
      Err(:final failure) => Err(failure),
      Ok() => Ok(address),
    };
  }

  @override
  Future<void> labelTransaction(ArkAccountId account, String txid) async {
    if (await _sourceWallet(account) case Ok(value: final walletId)) {
      await _label(walletId, transactionId: txid);
    }
  }
}
