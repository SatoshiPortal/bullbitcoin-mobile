import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_ui/bull_ui.dart'
    show BuildContext, StatelessWidget, Widget;
import 'package:bull_ui/pages.dart';
import 'package:material_ui/material_ui.dart' show IconData, Icons;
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

  SettingsListRow _row(BuildContext context, (String, IconData, String) data) {
    final (label, icon, id) = data;
    return SettingsListRow(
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
            id == 'move-swap-settings' && network == BitcoinNetwork.regtest
            ? const {'walletNetwork': 'regtest'}
            : const {},
      ),
    );
  }

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) => SettingsListPage(
      title: 'Wallet',
      onBack: () => AtlasLink.back(context, fallbackEntryId: 'settings-hub'),
      rows: [
        SettingsListGroup(
          rows: [
            _row(context, ('Add a wallet', Icons.add_card, 'import-home')),
            _row(context, (
              'Broadcast a transaction',
              Icons.satellite_alt,
              'send-broadcast',
            )),
          ],
        ),
        SettingsListSection(
          title: 'Payments',
          rows: [
            if (_supports(NetworkCapability.publicFeeEstimates))
              _row(context, (
                'Fee estimates source',
                Icons.tune,
                'tools-fee-source',
              )),
            _row(context, (
              'Payjoin',
              Icons.compare_arrows,
              'settings-payjoin',
            )),
            if (_supports(NetworkCapability.ark))
              _row(context, (
                'Ark',
                Icons.account_balance_wallet_outlined,
                'ark-root',
              )),
          ],
        ),
        SettingsListSection(
          title: 'Swaps',
          rows: [
            _row(context, ('Swaps', Icons.swap_horiz, 'move-swap-settings')),
          ],
        ),
        SettingsListSection(
          title: 'Servers',
          rows: [
            _row(context, (
              'Electrum servers',
              Icons.hub_outlined,
              'settings-electrum',
            )),
            if (_supports(NetworkCapability.publicFeeEstimates))
              _row(context, (
                'Mempool server',
                Icons.memory,
                'settings-mempool',
              )),
          ],
        ),
      ],
    ),
  );
}
