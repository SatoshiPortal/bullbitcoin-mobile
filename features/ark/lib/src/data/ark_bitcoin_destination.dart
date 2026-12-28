import 'package:ark/ark.dart';
import 'package:primitives/primitives.dart';

import '../domain/ark_bitcoin_destination_port.dart';
import '../domain/ark_failure.dart';

/// Funds that leave Ark arrive at a fresh address of the user's wallet, labelled before anything is sent to it.
final class WalletArkBitcoinDestination implements ArkBitcoinDestinationPort {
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

  const WalletArkBitcoinDestination({
    required this._sourceWallet,
    required this._nextAddress,
    required this._label,
  });

  @override
  Future<Result<String, ArkFailure>> defaultWallet(ArkAccountId account) =>
      _sourceWallet(account);

  @override
  Future<Result<String, ArkFailure>> labelledAddress(String walletId) async {
    final next = await _nextAddress(walletId);
    if (next case Ok(value: final address)) {
      if (await _label(walletId, address: address) case Err(:final failure)) {
        return Err(failure);
      }
    }
    return next;
  }

  @override
  Future<Result<void, ArkFailure>> labelTransaction(
    String walletId,
    String txid,
  ) => _label(walletId, transactionId: txid);
}
