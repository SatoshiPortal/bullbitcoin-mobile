import 'package:ark/ark.dart';
import 'package:meta/meta.dart';
import 'package:primitives/primitives.dart';

import 'ark_failure.dart';

/// Host capability: where funds that leave Ark arrive in the user's own Bitcoin wallets, under one label.
abstract interface class ArkBitcoinDestinationPort {
  /// The Secure Bitcoin wallet that [account] belongs to.
  @useResult
  Future<Result<String, ArkFailure>> defaultWallet(ArkAccountId account);

  /// A fresh receive address of [walletId], already labelled. Each call may reveal a new address.
  @useResult
  Future<Result<String, ArkFailure>> labelledAddress(String walletId);

  /// Labels the transaction that pays that address.
  @useResult
  Future<Result<void, ArkFailure>> labelTransaction(
    String walletId,
    String txid,
  );
}
