import 'dart:typed_data';

import 'package:ark/ark.dart';
import 'package:primitives/primitives.dart';
import 'package:spend/spend.dart';
import 'package:sync/sync.dart';

import '../domain/ark_exit_fee_port.dart';
import '../domain/ark_failure.dart';

/// Pays exit fees through the wallet's ordinary send, under all its guards.
final class WalletArkExitFees implements ArkExitFeePort {
  final Future<Result<String, ArkFailure>> Function(ArkAccountId account)
  _sourceWallet;
  final Spend Function() _spend;
  final Future<Wallet?> Function(String walletId) _wallet;
  final Future<void> Function(String walletId) _synchronize;
  final Future<Result<void, ArkFailure>> Function(
    String walletId, {
    String? transactionId,
  })?
  _label;

  const WalletArkExitFees({
    required this._sourceWallet,
    required this._spend,
    required this._wallet,
    required this._synchronize,
    this._label,
  });

  @override
  Future<void> synchronize(ArkAccountId account) async {
    if (await _sourceWallet(account) case Ok(:final value)) {
      try {
        await _synchronize(value);
      } on Exception {
        // An older view of the wallet can only make the payment refuse.
      }
    }
  }

  @override
  Future<Result<({Sats total, Sats unconfirmed}), ArkFailure>> funds(
    ArkAccountId account,
  ) async {
    switch (await _sourceWallet(account)) {
      case Err(:final failure):
        return Err(failure);
      case Ok(value: final walletId):
        final wallet = await _wallet(walletId);
        final loaded = await wallet?.load();
        if (wallet == null || loaded is! Ok) {
          return const Err(ArkServiceUnavailableFailure());
        }
        final coins = wallet.snapshot?.coins?.spendable;
        if (coins == null) return const Err(ArkServiceUnavailableFailure());
        var total = BigInt.zero, unconfirmed = BigInt.zero;
        for (final coin in coins.whereType<BitcoinCoin>()) {
          total += coin.amountSat;
          if (coin.confirmations == 0) unconfirmed += coin.amountSat;
        }
        return Ok((total: Sats(total), unconfirmed: Sats(unconfirmed)));
    }
  }

  @override
  Future<Result<bool, ArkFailure>> pay(
    ArkAccountId account,
    ArkExitFee fee, {
    required Future<Result<bool, ArkFailure>> Function(
      Uint8List child,
      Sats cost,
    )
    broadcast,
  }) async {
    final String walletId;
    switch (await _sourceWallet(account)) {
      case Err(:final failure):
        return Err(failure);
      case Ok(:final value):
        walletId = value;
    }
    final spend = _spend();
    final PreparedBitcoinSpend prepared;
    switch (await spend.prepareBitcoinFeeFor(
      walletId: walletId,
      anchor: SpendFeeAnchor(
        outpoint: fee.anchor,
        amountSat: fee.anchorAmount.value.toInt(),
        feeSatByCoins: [for (final sats in fee.feeByCoins) sats.value.toInt()],
      ),
    )) {
      case Ok(:final value):
        prepared = value;
      case Err(
        failure: SpendInsufficientFundsFailure() ||
            SpendInsufficientFundsForFeesFailure() ||
            SpendNoSpendableInputsFailure(),
      ):
        return const Err(ArkPaymentInsufficientFundsFailure());
      case Err():
        return const Err(ArkServiceUnavailableFailure());
    }
    final SignedBitcoinSpend signed;
    switch (await spend.signBitcoin(prepared: prepared)) {
      case Ok(:final value):
        signed = value;
      case Err():
        return const Err(ArkServiceUnavailableFailure());
    }
    final child = signed.transactionBytes;
    if (child == null) return const Err(ArkServiceUnavailableFailure());
    switch (await broadcast(child, prepared.fee)) {
      case Err(:final failure):
        return Err(failure);
      case Ok(value: false):
        // One of its coins was already spent.
        return const Ok(false);
      case Ok():
    }
    // On the network with the exit already: this records it in the wallet, as any send.
    switch (await spend.broadcastBitcoin(signed)) {
      case Err():
        return const Ok(false);
      case Ok(:final value):
        // The history only shows a small amount going out and back: say why. Best effort, the fee is paid.
        final _ = await _label?.call(walletId, transactionId: value.txid);
        return const Ok(true);
    }
  }
}
