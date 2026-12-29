import 'dart:typed_data';

import 'package:ark/ark.dart';
import 'package:meta/meta.dart';
import 'package:primitives/primitives.dart';

import 'ark_failure.dart';

/// Pays the network fees of emergency exits from the Secure Bitcoin wallet
/// the Ark account belongs to, directly: no bitcoin is set aside for them.
abstract interface class ArkExitFeePort {
  /// Signs a transaction that pays [fee], its change returning to the
  /// wallet, and hands it with its cost to [broadcast], which sends it with the exit
  /// transaction it pays for. False when the payment left, or may have left,
  /// but the wallet could not record it: it must be brought up to date before it
  /// pays again. [ArkPaymentInsufficientFundsFailure] when its confirmed
  /// coins cannot pay.
  @useResult
  Future<Result<bool, ArkFailure>> pay(
    ArkAccountId account,
    ArkExitFee fee, {
    required Future<Result<bool, ArkFailure>> Function(
      Uint8List child,
      Sats cost,
    )
    broadcast,
  });

  /// Brings the wallet up to date, so bitcoin added while an exit waited can
  /// be spent.
  Future<void> synchronize(ArkAccountId account);

  /// What the wallet can spend, and how much of it is still unconfirmed.
  @useResult
  Future<Result<({Sats total, Sats unconfirmed}), ArkFailure>> funds(
    ArkAccountId account,
  );
}
