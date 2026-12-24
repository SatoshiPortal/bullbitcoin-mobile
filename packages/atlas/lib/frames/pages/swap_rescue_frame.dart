import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_fixture_variants.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/atlas_wallet_session.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:swap_pages/swap_pages.dart'
    show SwapRescuePage, SwapRescueWarningKind, SwapRestoreKind;
import 'package:material_ui/material_ui.dart';

class SwapRescueFrame extends StatelessWidget {
  final AtlasEntry entry;

  const SwapRescueFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) {
      final checked =
          AtlasFixtureVariants.of(context, entry.id) == 'short-lockup';
      final session = AtlasWalletScope.of(context);
      return SwapRescuePage(
        onBack: () =>
            AtlasLink.back(context, fallbackEntryId: 'move-swap-restore'),
        details: (
          createdAt: DateTime(2026, 12, 1, 14, 32),
          id: 'demo-btc-liquid',
          kind: SwapRestoreKind.crossChain,
          isRescuable: true,
          providerLockupSats: checked ? 118000 : null,
          ownLockupSats: checked ? 125000 : null,
          route: 'BTC → L-BTC',
        ),
        warning: checked
            ? SwapRescueWarningKind.shortLockup
            : SwapRescueWarningKind.unverifiedLockup,
        wallet: session.swapRescueWallet,
        wallets: const [
          (value: 'liquid', name: 'Instant payments'),
          (value: 'reserve', name: 'Liquid Reserve'),
        ],
        onWalletChanged: (wallet) => session.swapRescueWallet = wallet,
        onRetry: checked
            ? null
            : () => AtlasFixtureVariants.select(
                context,
                entry.id,
                'short-lockup',
              ),
        onRescue: () {},
      );
    },
  );
}
