import 'package:meta/meta.dart';
import 'package:primitives/primitives.dart'
    show Err, NetworkCapabilities, NetworkCapability, Ok, Result;
import 'package:secrets/secrets.dart'
    show WalletInventory, WalletRegistrationNotFoundFailure;

import '../../domain/sync_failure.dart';
import '../../domain/wallet_key.dart';
import '../../public/sync.dart';

/// Resolves an authorized inventory row before loading its local publication.
///
/// Inventory membership is the permission boundary. A native row that is not
/// visible in the active inventory is never opened, and missing native state is
/// not confused with an absent authorized row.
final class AuthorizedWalletAccess {
  final WalletInventory inventory;
  final Sync Function() sync;

  const AuthorizedWalletAccess({required this.inventory, required this.sync});

  @useResult
  Future<Result<Wallet, SyncFailure>> open(String walletId) async {
    final WalletKey key;
    switch (await inventory.readWallet(walletId)) {
      case Ok(:final value):
        key = WalletKey(id: value.id, network: value.network);
      case Err(failure: WalletRegistrationNotFoundFailure()):
        return const Err(SyncNotFoundFailure());
      case Err():
        return const Err(SyncStorageFailure());
    }
    if (!NetworkCapabilities.supports(
      key.network,
      NetworkCapability.softwareWallet,
    )) {
      return const Err(SyncUnsupportedNetworkFailure());
    }
    final opened = (await sync().wallet(key)).mapErr(
      (failure) => failure is SyncNotFoundFailure
          ? const SyncInvalidCatalogFailure()
          : failure,
    );
    switch (opened) {
      case Err(:final failure):
        return Err(failure);
      case Ok(value: final wallet):
        if (await wallet.load() case Err(:final failure)) {
          return Err(failure);
        }
        return Ok(wallet);
    }
  }
}
