import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_ui/pages.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

class SpCoinsFrame extends StatelessWidget {
  final AtlasEntry entry;

  const SpCoinsFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) {
      final accent = context.bull.success;
      return SpCoinsView(
        title: 'Coins',
        emptyLabel: 'No coins yet',
        coins: [
          (
            amount: '42,000 sats',
            subtitle: '0000000000…00dead:0 · Block 900001',
            badge: BullBadge(
              label: 'SP',
              background: accent.withValues(alpha: 0.15),
              foreground: accent,
              border: Border.all(color: accent),
            ),
            statusIcon: Icons.check_circle,
            statusColor: accent,
            statusLabel: 'Unspent',
          ),
        ],
        onBack: () =>
            AtlasLink.back(context, fallbackEntryId: 'tools-sp-wallet-detail'),
      );
    },
  );
}
