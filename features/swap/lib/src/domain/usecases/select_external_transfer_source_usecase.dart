import 'package:meta/meta.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/secrets.dart' show WalletInventory;
import 'package:swaps/order_swaps.dart';

import '../entities/swap_wallet.dart';
import '../entities/transfer_external_destination.dart';

/// The wallets a transfer to an external address runs between: a funding
/// wallet on the other chain, its default first, and a wallet on the
/// destination's chain for the route.
class SelectExternalTransferSourceUsecase {
  const SelectExternalTransferSourceUsecase();

  @useResult
  Result<({SwapWallet from, SwapWallet to}), SwapFailure> execute(
    List<SwapWallet> wallets,
    TransferExternalDestination destination,
  ) {
    final sources = wallets.where(
      (wallet) =>
          wallet.isLiquid != destination.isLiquid && wallet.canFundTransfer,
    );
    final from =
        sources.where((wallet) => wallet.isDefault).firstOrNull ??
        sources.firstOrNull;
    final to = wallets
        .where((wallet) => wallet.isLiquid == destination.isLiquid)
        .firstOrNull;
    if (from == null || to == null) {
      return const Err(SwapSourceWalletMissingFailure());
    }
    return Ok((from: from, to: to));
  }
}

/// Whether some wallet can fund a transfer to an external address on
/// [Network], judged from the registrations alone.
class CanFundExternalTransferUsecase {
  final WalletInventory _inventory;

  const CanFundExternalTransferUsecase(this._inventory);

  Future<bool> execute(Network destination) async {
    final Network? source = switch (destination) {
      BitcoinNetwork.mainnet => LiquidNetwork.mainnet,
      BitcoinNetwork.testnet => LiquidNetwork.testnet,
      BitcoinNetwork.regtest => LiquidNetwork.regtest,
      BitcoinNetwork.signet => null,
      LiquidNetwork.mainnet => BitcoinNetwork.mainnet,
      LiquidNetwork.testnet => BitcoinNetwork.testnet,
      LiquidNetwork.regtest => BitcoinNetwork.regtest,
    };
    if (source == null) return false;
    return switch (await _inventory.walletsForNetwork(source)) {
      Ok(:final value) => value.wallets.any(SwapWallet.fundsTransfers),
      Err() => false,
    };
  }
}
