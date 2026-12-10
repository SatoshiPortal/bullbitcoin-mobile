import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_ui/pages.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart' show Icons;

class SettingsWalletFrame extends StatelessWidget {
  final AtlasEntry entry;

  const SettingsWalletFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) => SettingsListView(
      title: 'Wallet Settings',
      onBack: () => AtlasLink.back(context, fallbackEntryId: 'settings-hub'),
      rows: [
        for (final (label, icon, id) in [
          ('Payjoin', Icons.compare_arrows, 'settings-payjoin'),
          ('Ark', Icons.account_balance_wallet_outlined, 'ark-root'),
          ('Auto Swap', Icons.swap_vertical_circle, 'move-autoswap'),
          ('Swaps', Icons.swap_horiz, 'move-swap-settings'),
          ('Swap Restore', Icons.restore, 'move-swap-restore'),
          ('Import Wallet', Icons.sim_card_download, 'import-home'),
          ('Electrum Server', Icons.hub, 'settings-electrum'),
          ('Mempool Server', Icons.memory, 'settings-mempool'),
          ('Bitcoin fee source', Icons.tune, 'tools-fee-source'),
          ('Broadcast Transaction', Icons.satellite_alt, 'send-broadcast'),
        ])
          BullSettingsEntryItem(
            icon: icon,
            title: label,
            onTap: () => AtlasLink.open(context, id),
          ),
      ],
    ),
  );
}
