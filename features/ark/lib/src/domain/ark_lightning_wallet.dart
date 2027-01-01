import 'package:ark/ark.dart';
import 'package:meta/meta.dart';
import 'package:primitives/primitives.dart';

import 'ark_failure.dart';

/// The wallet that receives Lightning payments.
enum ArkLightningWallet { ark, liquid }

abstract interface class ArkLightningWalletRepository {
  /// Null until the user picks one.
  @useResult
  Future<Result<ArkLightningWallet?, ArkFailure>> read(ArkAccountId account);
  @useResult
  Future<Result<void, ArkFailure>> save(
    ArkAccountId account,
    ArkLightningWallet wallet,
  );
}

/// The pick as it stands for [account], whose Ark is on.
final class ArkLightningChoice {
  final ArkAccountId account;

  /// Null until the user picks one.
  final ArkLightningWallet? wallet;
  final Future<void> Function(ArkLightningWallet wallet) save;
  const ArkLightningChoice(this.account, this.wallet, {required this.save});
}
