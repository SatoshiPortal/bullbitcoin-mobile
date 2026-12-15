import 'dart:async';

import 'package:apocalypse/apocalypse.dart';
import 'package:bb_mobile/locator.dart';
import 'package:get_it/get_it.dart';
import 'package:material_ui/material_ui.dart';
import 'package:overview/overview.dart' show OverviewHomeController;
import 'package:post_apocalypse/post_apocalypse.dart'
    show PostApocalypse, PostApocalypseNavigation;
import 'package:primitives/primitives.dart'
    show BitcoinNetwork, Network, SigningPolicy;
import 'package:swap_feature/swap_feature.dart' show SwapNavigation;

const postApocalypseDestinationId = 'post_apocalypse';

/// Signing policy enforced while apocalypse mode has turned sending off: only
/// non-empty Bitcoin transactions whose every output was handed out by the
/// Post-Apocalypse wallet may sign.
final class ApocalypseSigningPolicy implements SigningPolicy {
  final Apocalypse _apocalypse;
  final PostApocalypse _postApocalypse;

  const ApocalypseSigningPolicy({
    required this._apocalypse,
    required this._postApocalypse,
  });

  @override
  Future<bool> allows({
    required String walletId,
    required Network network,
    required List<String> outputAddresses,
  }) async {
    if (!await _apocalypse.sendingOffNow()) return true;
    if (network is! BitcoinNetwork) return false;
    if (outputAddresses.isEmpty) return false;
    return outputAddresses.every(_postApocalypse.handedOut);
  }
}

/// Returns the default Bitcoin wallet ID when it holds coins and
/// Post-Apocalypse is activated (matching [walletId] if supplied).
String? migrationSourceWalletId({GetIt? services, String? walletId}) {
  final registry = services ?? locator;
  if (!registry.isRegistered<PostApocalypse>() ||
      !registry<PostApocalypse>().activated.value ||
      !registry.isRegistered<OverviewHomeController>()) {
    return null;
  }
  for (final row in registry<OverviewHomeController>().value.rows) {
    final matchesWallet = walletId == null || row.selection.key.id == walletId;
    if (matchesWallet &&
        row.selection.isDefault &&
        row.selection.key.network is BitcoinNetwork &&
        (row.balanceSat ?? 0) > 0) {
      return row.selection.key.id;
    }
  }
  return null;
}

/// Opens a max-amount swap transfer from [sourceWalletId] into the
/// Post-Apocalypse wallet.
void openPostApocalypseMigration(BuildContext context, String sourceWalletId) {
  SwapNavigation.openTransfer(
    context,
    fromWalletId: sourceWalletId,
    toWalletId: postApocalypseDestinationId,
    max: true,
    review: true,
  );
}

/// Runs [action] unless apocalypse mode has turned sending off, in which case
/// it shows the sending-off sheet instead.
Future<void> unlessSendingOff(
  BuildContext context,
  FutureOr<void> Function() action, {
  GetIt? services,
  String? walletId,
  bool allowMigrate = true,
}) {
  final registry = services ?? locator;
  if (registry.isRegistered<Apocalypse>() &&
      registry<Apocalypse>().sendingOff.value) {
    final sourceId = allowMigrate
        ? migrationSourceWalletId(services: registry, walletId: walletId)
        : null;
    return showSendingOffSheet(
      context,
      onMigrate: sourceId == null
          ? null
          : () => openPostApocalypseMigration(context, sourceId),
    );
  }
  return Future.sync(action);
}

/// Shows the receiving-off sheet with the shortcut to Post-Apocalypse Receive.
Future<void> showApocalypseReceivingOffSheet(BuildContext context) =>
    showReceivingOffSheet(
      context,
      onReceivePostApocalypse: () {
        if (context.mounted) {
          unawaited(PostApocalypseNavigation.openReceive(context));
        }
      },
    );

/// Runs [action] unless apocalypse mode has turned receiving off for
/// [network], in which case it shows the receiving-off sheet instead.
Future<void> unlessReceivingOff(
  BuildContext context,
  FutureOr<void> Function() action, {
  GetIt? services,
  Network? network,
}) {
  final registry = services ?? locator;
  if (network is BitcoinNetwork &&
      registry.isRegistered<Apocalypse>() &&
      registry<Apocalypse>().receivingOff.value) {
    return showApocalypseReceivingOffSheet(context);
  }
  return Future.sync(action);
}
