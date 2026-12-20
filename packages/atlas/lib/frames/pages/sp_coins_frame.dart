import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/atlas_wallet_session.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/pages/sp_fixture.dart';
import 'package:bull_ui/pages.dart';
import 'package:bull_ui/bull_ui.dart';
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
            () {
              final outpoint = '${payment.id}:0';
              final truncated = StringFormatting.truncateMiddle(
                outpoint,
                head: 10,
                tail: 8,
                placeholder: '…',
              );
              final amount = FormatAmount.sats(payment.sats);
              return (
                amount: amount,
                subtitle: '$truncated · Block ${payment.height}',
                badge: SpBadge(label: 'SP', color: accent),
                statusIcon: BullIcons.checkCircle,
                statusColor: accent,
                statusLabel: 'Unspent',
                onTap: () => BullIdentifierSheet.show(
                  context,
                  title: 'Coins',
                  value: outpoint,
                  copyLabel: 'Copy',
                  copiedMessage: 'Copied to clipboard',
                ),
                tapLabel: 'View outpoint $truncated, $amount',
              );
            }(),
        ],
      );
    },
  );
}
