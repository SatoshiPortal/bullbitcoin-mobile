import 'package:flutter/widgets.dart';
import 'package:primitives/primitives.dart';
import 'package:swaps/src/domain/entities/swap.dart';
import 'package:swaps/src/domain/entities/swap_failure.dart';
import 'package:swaps/src/domain/entities/swap_master_key_info.dart';

/// Where a chain swap's claim lands: one of our wallets, or an external
/// address on the destination chain.
sealed class ChainSwapDestination {
  const ChainSwapDestination();
}

final class ToWallet extends ChainSwapDestination {
  final String walletId;

  const ToWallet(this.walletId);
}

final class ToAddress extends ChainSwapDestination {
  final String address;

  const ToAddress(this.address);
}

/// Paying source for a Bitcoin -> Liquid Boltz chain swap.
sealed class ChainSwapPayer {
  const ChainSwapPayer();
}

/// Lockup paid by a wallet in the app's inventory.
final class FromWallet extends ChainSwapPayer {
  final String walletId;

  const FromWallet(this.walletId);

  @override
  bool operator ==(Object other) =>
      other is FromWallet && other.walletId == walletId;

  @override
  int get hashCode => walletId.hashCode;
}

/// Lockup paid externally with an explicit Bitcoin refund address.
final class FromExternal extends ChainSwapPayer {
  final String id;
  final String refundAddress;

  const FromExternal(this.id, {required this.refundAddress});

  @override
  bool operator ==(Object other) =>
      other is FromExternal &&
      other.id == id &&
      other.refundAddress == refundAddress;

  @override
  int get hashCode => Object.hash(id, refundAddress);
}

/// The pairs Boltz serves. Each create checks the amount against Boltz's
/// limits and verifies the wallet is on the pair's chain before anything
/// is created.
abstract interface class BoltzSwaps {
  Future<Result<(SwapLimits, SwapFees), SwapsFailure>> limitsAndFees(
    SwapType type,
  );

  /// Asks the server for its fees now, past any cached answer, the way a
  /// swap would: it succeeds only when the address and the credentials work.
  Future<Result<void, SwapsFailure>> checkServer();

  /// Pays [invoice] from a Bitcoin wallet. Reuses the swap already created
  /// for the same invoice while nothing was locked into it.
  Future<Result<LnSendSwap, SwapsFailure>> createBitcoinToLightningSwap({
    required String walletId,
    required String invoice,
  });

  /// Pays [invoice] from a Liquid wallet. Reuses the swap already created
  /// for the same invoice while nothing was locked into it.
  Future<Result<LnSendSwap, SwapsFailure>> createLiquidToLightningSwap({
    required String walletId,
    required String invoice,
  });

  Future<Result<LnReceiveSwap, SwapsFailure>> createLightningToBitcoinSwap({
    required String walletId,
    required int amountSat,
    String? description,
  });

  Future<Result<LnReceiveSwap, SwapsFailure>> createLightningToLiquidSwap({
    required String walletId,
    required int amountSat,
    String? description,
  });

  Future<Result<ChainSwap, SwapsFailure>> createBitcoinToLiquidSwap({
    required String sendWalletId,
    required int amountSat,
    required ChainSwapDestination destination,
    ChainSwapPayer? payer,
  });

  Future<Result<ChainSwap, SwapsFailure>> createLiquidToBitcoinSwap({
    required String sendWalletId,
    required int amountSat,
    required ChainSwapDestination destination,
  });

  /// The rescue key of the default Bitcoin wallet, if one was derived.
  Future<Result<SwapMasterKeyInfo?, SwapsFailure>> masterKeyInfo();

  /// Paint the confirmed key's words inside the swap owner.
  Widget masterKeyView({
    required SwapMasterKeyInfo key,
    required TextStyle style,
    required Widget failure,
  });

  /// Deletes only the confirmed key in its original network and wallet.
  Future<Result<void, SwapsFailure>> deleteMasterKey(SwapMasterKeyInfo key);
}
