import 'package:ark/ark.dart';
import 'package:meta/meta.dart';
import 'package:primitives/primitives.dart';

import 'ark_failure.dart';

/// Optional host capability: where an expiry payout goes on to in the user's own wallet.
abstract interface class ArkExpiryPayoutDestinationPort {
  /// A fresh receive address of the Secure Bitcoin wallet that [account] belongs to, already labelled as an Ark expiry payout. Each call may reveal a new address.
  @useResult
  Future<Result<String, ArkFailure>> labelledAddress(ArkAccountId account);

  /// Labels the transaction [txid] that pays that address, so the wallet's history names it. Best effort: the address already carries the label.
  Future<void> labelTransaction(ArkAccountId account, String txid);
}
