import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_ui/bull_ui.dart'
    show BuildContext, StatelessWidget, Widget;
import 'package:bull_ui/pages.dart';
import 'package:material_ui/material_ui.dart' show Icons;
import 'package:primitives/primitives.dart';

class SettingsWalletFrame extends StatelessWidget {
  final AtlasEntry entry;
  final BitcoinNetwork network;

  const SettingsWalletFrame({
    required this.entry,
    this.network = BitcoinNetwork.mainnet,
    super.key,
  });

  static BitcoinNetwork networkFromUri(Uri uri) =>
      uri.queryParameters['walletNetwork'] == 'regtest'
      ? BitcoinNetwork.regtest
      : BitcoinNetwork.mainnet;

  bool _supports(NetworkCapability capability) =>
      NetworkCapabilities.supports(network, capability);

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) => SettingsListPage(
      title: 'Wallet Settings',
      onBack: () => AtlasLink.back(context, fallbackEntryId: 'settings-hub'),
      rows: [
        for (final (label, icon, id) in [
          ('Payjoin', Icons.compare_arrows, 'settings-payjoin'),
          if (_supports(NetworkCapability.ark))
            ('Ark', Icons.account_balance_wallet_outlined, 'ark-root'),
          ('Swaps', Icons.swap_horiz, 'move-swap-settings'),
          ('Import Wallet', Icons.sim_card_download, 'import-home'),
          ('Electrum Server', Icons.hub, 'settings-electrum'),
          if (_supports(NetworkCapability.publicFeeEstimates)) ...[
            ('Mempool Server', Icons.memory, 'settings-mempool'),
            ('Bitcoin fee source', Icons.tune, 'tools-fee-source'),
          ],
          ('Broadcast Transaction', Icons.satellite_alt, 'send-broadcast'),
        ])
          SettingsListRow(
            icon: icon,
            title: label,
            subtitle: id == 'move-swap-settings'
                ? _supports(NetworkCapability.automaticSwaps)
                      ? 'Auto swap, routing, recovery'
                      : 'Routing, recovery'
                : null,
            onTap: () => AtlasLink.open(
              context,
              id,
              queryParameters:
                  id == 'move-swap-settings' &&
                      network == BitcoinNetwork.regtest
                  ? const {'walletNetwork': 'regtest'}
                  : const {},
            ),
          ),
      ],
    ),
  );
}
