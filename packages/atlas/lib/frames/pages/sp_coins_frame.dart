import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/atlas_wallet_session.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/pages/sp_fixture.dart';
import 'package:bull_ui/pages.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart' show FormatAmount, StringFormatting;

class SpCoinsFrame extends StatelessWidget {
  final AtlasEntry entry;

  const SpCoinsFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    initialParentEntryId: 'tools-sp-wallet-detail',
    builder: (context) {
      final accent = context.bull.success;
      final demo = AtlasWalletScope.of(context);
      return SpCoinsPage(
        title: 'Coins',
        emptyLabel: 'No coins yet',
        onBack: () => AtlasLink.back(context),
        coins: [
          for (final payment in spDemoScannedPayments(
            hasScanned: demo.silentHasScanned,
          ))
            (
              amount: FormatAmount.sats(payment.sats),
              subtitle:
                  '${StringFormatting.truncateMiddle('${payment.id}:0', head: 10, tail: 8, placeholder: '…')} · Block ${payment.height}',
              badge: SpBadge(label: 'SP', color: accent),
              statusIcon: Icons.check_circle,
              statusColor: accent,
              statusLabel: 'Unspent',
              onTap: null,
              tapLabel: null,
            ),
        ],
      );
    },
  );
}
