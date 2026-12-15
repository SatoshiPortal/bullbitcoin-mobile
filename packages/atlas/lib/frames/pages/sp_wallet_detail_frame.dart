import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/pages/atlas_refresh_delay.dart';
import 'package:atlas/frames/pages/sp_fixture.dart';
import 'package:bull_ui/pages.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

class SpWalletDetailFrame extends StatelessWidget {
  final AtlasEntry entry;

  const SpWalletDetailFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) => const _SpWalletFixture(),
  );
}

class _SpWalletFixture extends StatefulWidget {
  const _SpWalletFixture();

  @override
  State<_SpWalletFixture> createState() => _SpWalletFixtureState();
}

class _SpWalletFixtureState extends State<_SpWalletFixture> {
  bool _hidden = false;

  @override
  Widget build(BuildContext context) => BullAmountScope(
    snapshot: BullAmountSnapshot(
      unit: .sats,
      hideAmounts: _hidden,
      isReady: true,
    ),
    writeUnit: (_) async => true,
    child: SpWalletDetailPage(
      copy: const (
        title: 'Silent Payment Wallet',
        settings: 'Silent Payments Wallet Settings',
        receive: 'Receive',
        send: 'Send',
        empty: 'Tap Scan to look for incoming silent payments',
        loading: 'Loading transactions',
        pending: 'Pending',
        today: 'Today',
        yesterday: 'Yesterday',
      ),
      settingsIcon: const Icon(Icons.settings_outlined),
      balance: WalletDetailBalanceCard.localBitcoin(
        background: const AssetImage('assets/backgrounds/bg_secure_wallet.png'),
        balanceText: BullAmount.signedSats(
          42000,
          style: context.bullType.headline.copyWith(
            color: context.bull.onPrimary,
          ),
          interactive: false,
        ),
        eyeToggle: EyeToggle(
          hideAmounts: _hidden,
          showLabel: 'Show amounts',
          hideLabel: 'Hide amounts',
          onChanged: (hidden) => setState(() => _hidden = hidden),
        ),
        fiatBalance: _hidden
            ? const SizedBox.shrink()
            : Text(
                '≈ 52.50 CAD',
                style: context.bullType.body.copyWith(
                  color: context.bull.onPrimary,
                ),
              ),
      ),
      isLoading: false,
      scanStatus: 'Scan behind',
      historyByDay: {
        0: [
          (
            id: spDemoTxId,
            buildData: (context) => BullTransactionListItemData(
              icon: Icons.arrow_downward,
              iconBackgroundColor: context.bull.surface,
              iconBorderColor: context.bull.border,
              amount: BullAmount.signedSats(42000, interactive: true),
              labels: const [],
              networkLabel: 'SP',
              networkColor: context.bull.success,
              status: InkWell(
                onTap: () =>
                    AtlasLink.open(context, 'tools-sp-header-validation'),
                child: BullTransactionStatusRow(
                  label: 'Verifying',
                  textColor: context.bull.textMuted,
                  decoration: TextDecoration.underline,
                ),
              ),
              onTap: () => AtlasLink.open(context, 'tools-sp-transaction'),
            ),
          ),
        ],
      },
      dayLabel: (_) => 'Today',
      onRefresh: simulateAtlasRefresh,
      onBack: () => AtlasLink.back(context, fallbackEntryId: 'home-wallet'),
      onSettings: () => AtlasLink.open(context, 'tools-sp-settings'),
      onScan: () => AtlasLink.open(context, 'tools-sp-scan'),
      onReceive: () => AtlasLink.open(context, 'tools-sp-receive'),
      onSend: () => AtlasLink.open(context, 'send-payment'),
    ),
  );
}
