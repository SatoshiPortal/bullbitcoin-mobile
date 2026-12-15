import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/pages/atlas_refresh_delay.dart';
import 'package:bull_ui/pages.dart';
import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart' show BitcoinUnit;

/// The app's wallet home with deterministic, public fixture amounts.
class WalletHomeFrame extends StatelessWidget {
  final AtlasEntry entry;

  const WalletHomeFrame({required this.entry, super.key});

  static const _walletIds = ['atlas-btc', 'atlas-lbtc', 'atlas-cold'];

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) => BullAmountScope(
      snapshot: const BullAmountSnapshot(
        unit: BitcoinUnit.sats,
        hideAmounts: false,
        isReady: true,
      ),
      writeUnit: (_) async => true,
      child: Scaffold(
        extendBodyBehindAppBar: true,
        appBar: WalletHomeAppBar(
          title: Semantics(
            header: true,
            label: 'Wallet home',
            child: const Icon(Icons.account_balance_wallet_outlined),
          ),
          actions: [
            IconButton(
              tooltip: 'Settings',
              color: context.appColors.onPrimary,
              icon: const Icon(Icons.settings_outlined),
              onPressed: () => AtlasLink.open(context, 'settings-hub'),
            ),
          ],
        ),
        body: WalletHomePage(
          waitForRefresh: () async {},
          onRefresh: simulateAtlasRefresh,
          headerBackgroundHeight: WalletHomeTopSection.minBackgroundHeight,
          header: WalletHomeTopSection(
            actions: BullQuickActionBar(
              children: [
                BullQuickAction(
                  icon: Icons.swap_horiz,
                  label: 'Swap',
                  onPressed: () => AtlasLink.open(context, 'move-swap'),
                ),
              ],
            ),
            totalSat: 1665000,
            isLoading: false,
            hideAmounts: false,
            fiat: null,
            showChart: false,
            chart: const SizedBox.shrink(),
            onCloseChart: () {},
            closeChartLabel: 'Back to balance',
          ),
          wallets: WalletCardList(
            unavailableLabel: 'Balance unavailable',
            rows: [
              (
                tagColor: context.appColors.onTertiary,
                title: 'Bitcoin wallet',
                description: 'Bitcoin network',
                balanceSat: 1248000,
                isSyncing: false,
                fiat: null,
              ),
              (
                tagColor: context.appColors.tertiary,
                title: 'Liquid wallet',
                description: 'Liquid and Lightning',
                balanceSat: 375000,
                isSyncing: false,
                fiat: null,
              ),
              (
                tagColor: context.appColors.secondary,
                title: 'Cold storage',
                description: 'Watch-only',
                balanceSat: 42000,
                isSyncing: false,
                fiat: null,
              ),
            ],
            onSelectWallet: (index) => AtlasLink.open(
              context,
              'accounts-wallet',
              pathParameters: {'walletId': _walletIds[index]},
            ),
          ),
          bottomActions: BullReceiveSendButtons(
            receiveLabel: 'Receive',
            sendLabel: 'Send',
            onReceive: () => AtlasLink.open(context, 'receive-bitcoin'),
            onSend: () => AtlasLink.open(context, 'send-payment'),
          ),
        ),
      ),
    ),
  );
}
