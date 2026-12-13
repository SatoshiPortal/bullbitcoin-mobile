import 'package:bb_mobile/apocalypse_gate.dart';
import 'package:bb_mobile/locator.dart';
import 'package:material_ui/material_ui.dart';
import 'package:overview/overview.dart';
import 'package:preferences/preferences.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/secrets.dart';

T? _resolve<T extends Object>(T? override) =>
    override ?? (locator.isRegistered<T>() ? locator<T>() : null);

/// Whether [state] has a single default Bitcoin wallet on the active network.
bool hasDefaultBitcoinWallet(OverviewHomeState state) {
  if (state.status != OverviewCatalogueStatus.ready) return false;
  return state.rows
          .where(
            (r) =>
                r.selection.isDefault &&
                r.selection.key.network is BitcoinNetwork,
          )
          .length ==
      1;
}

/// Finds the default Bitcoin wallet's id on the active network.
Future<String?> findDefaultBitcoinWalletId({
  ActiveEnvironmentReader? environment,
  WalletInventory? inventory,
}) async {
  final envReader = _resolve(environment);
  final inv = _resolve(inventory);
  if (envReader == null || inv == null) return null;
  final env = switch (await envReader.readActiveEnvironment()) {
    Ok(:final value) => value,
    Err() => null,
  };
  if (env == null) return null;
  return switch (await inv.walletsForNetwork(env.bitcoinNetwork)) {
    Ok(:final value) when value.isComplete => value.defaultWallet?.id,
    _ => null,
  };
}

/// Opens Internal Swap from the default Bitcoin wallet to Post-Apocalypse with MAX.
Future<void> openPostApocalypseMoveIn(
  BuildContext context, {
  ActiveEnvironmentReader? environment,
  WalletInventory? inventory,
}) async {
  final fromId = await findDefaultBitcoinWalletId(
    environment: environment,
    inventory: inventory,
  );
  if (fromId == null || !context.mounted) return;
  openPostApocalypseMigration(context, fromId);
}
