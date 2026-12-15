import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/pages/atlas_refresh_delay.dart';
import 'package:bull_ui/pages.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// The selected-wallet page with the public wallets linked from Wallet Home.
class WalletDetailFrame extends StatelessWidget {
  final AtlasEntry entry;

  const WalletDetailFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    initialPathParameters: const {'walletId': 'atlas-btc'},
    builder: (context) {
      final walletId = GoRouterState.of(context).pathParameters['walletId'];
      return _WalletDetailFixture(key: ValueKey(walletId), walletId: walletId);
    },
  );
}

class _WalletDetailFixture extends StatefulWidget {
  final String? walletId;

  const _WalletDetailFixture({required this.walletId, super.key});

  @override
  State<_WalletDetailFixture> createState() => _WalletDetailFixtureState();
}

class _WalletDetailFixtureState extends State<_WalletDetailFixture> {
  bool _hideAmounts = false;
  bool _isRefreshing = false;

  @override
  Widget build(BuildContext context) {
    final walletId = widget.walletId;
    final liquid = walletId == 'atlas-lbtc';
    final watchOnly = walletId == 'atlas-cold';
    final (name, sats, fiat) = switch (walletId) {
      'atlas-btc' => ('Bitcoin wallet', 1248000, '≈ 1,560.00 CAD'),
      'atlas-lbtc' => ('Liquid wallet', 375000, '≈ 468.75 CAD'),
      'atlas-cold' => ('Cold storage', 42000, '≈ 52.50 CAD'),
      _ => ('Selected wallet', null, ''),
    };
    return BullAmountScope(
      snapshot: BullAmountSnapshot(
        unit: .sats,
        hideAmounts: _hideAmounts,
        isReady: true,
      ),
      writeUnit: (_) async => true,
      child: WalletDetailPage(
        wallet: (
          name: name,
          balanceSat: sats,
          isLoading: false,
          isLiquid: liquid,
          watchOnly: watchOnly,
        ),
        unavailableMessage: 'Balance unavailable',
        settings: PopupMenuButton<String>(
          tooltip: 'Wallet settings',
          icon: const Icon(Icons.settings_outlined),
          enabled: sats != null,
          onSelected: (entryId) {
            if (walletId == null) return;
            AtlasLink.open(
              context,
              entryId,
              pathParameters: {'walletId': walletId},
            );
          },
          // These destinations are manifest links, not live settings actions.
          itemBuilder: (_) => const [
            PopupMenuItem(
              value: 'accounts-settings-wallet',
              child: Text('Wallet details'),
            ),
            PopupMenuItem(
              value: 'accounts-addresses',
              child: Text('Wallet addresses'),
            ),
          ],
        ),
        onBack: () => AtlasLink.back(context, fallbackEntryId: 'home-wallet'),
        onRefresh: (_) => _refresh(),
        balanceCard: (_) => WalletDetailBalanceCard(
          background: AssetImage(
            liquid
                ? 'assets/backgrounds/bg_instant_wallet.png'
                : 'assets/backgrounds/bg_secure_wallet.png',
          ),
          isLiquid: liquid,
          signsLocally: !watchOnly,
          watchOnly: watchOnly,
          balanceText: sats == null
              ? const SizedBox.shrink()
              : WalletDetailBalanceAmount(balanceSat: sats),
          eyeToggle: EyeToggle(
            hideAmounts: _hideAmounts,
            showLabel: 'Show amounts',
            hideLabel: 'Hide amounts',
            onChanged: (hide) => setState(() => _hideAmounts = hide),
          ),
          fiatBalance: _hideAmounts
              ? const SizedBox.shrink()
              : Text(
                  fiat,
                  style: context.bullType.body.copyWith(
                    color: context.bull.onPrimary,
                  ),
                ),
          syncingIndicator: BullFadingLinearProgress(
            trigger: _isRefreshing,
            height: 3,
            backgroundColor: context.bull.secondary,
            foregroundColor: context.bull.primary,
          ),
        ),
        consolidation: (_) => const SizedBox.shrink(),
        coinsEntry: (_) => liquid
            ? const SizedBox.shrink()
            : Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: BullSettingsEntryTile(
                  label: 'Coins',
                  summary: '2 UTXOs',
                  onPressed: () => AtlasLink.open(context, 'accounts-coins'),
                ),
              ),
        liquidDisclosure: (_) => const Padding(
          padding: EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: BullDisclosureLink(
            label: 'These funds are Liquid L-BTC (not BTC). Learn more.',
            semanticLabel: 'Open Liquid Bitcoin risk disclosure',
            title: 'Instant Payments Wallet Liquid Bitcoin Risk Disclosure',
            body: 'Liquid L-BTC is a Bitcoin-backed token on a sidechain.',
            closeLabel: 'Close',
          ),
        ),
        history: (_) => BullTransactionsByDayList<Object>(
          itemsByDay: const {},
          itemBuilder: (_, _) => const SizedBox.shrink(),
          loadingMessage: 'Loading transactions…',
          pendingLabel: 'Pending',
          todayLabel: 'Today',
          yesterdayLabel: 'Yesterday',
          emptyMessage: 'No transactions yet.',
          sliver: true,
        ),
        receiveLabel: 'Receive',
        sendLabel: 'Send',
        onReceive: sats == null
            ? null
            : () => AtlasLink.open(context, 'receive-bitcoin'),
        onSend: sats == null
            ? null
            : () => AtlasLink.open(context, 'send-payment'),
      ),
    );
  }

  Future<void> _refresh() async {
    setState(() => _isRefreshing = true);
    await simulateAtlasRefresh();
    if (mounted) setState(() => _isRefreshing = false);
  }
}
