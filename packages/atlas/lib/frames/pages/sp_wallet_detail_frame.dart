import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/atlas_wallet_session.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/pages/atlas_refresh_delay.dart';
import 'package:atlas/frames/pages/sp_fixture.dart';
import 'package:atlas/frames/wallet_demo.dart';
import 'package:bull_ui/pages.dart';
import 'package:material_ui/material_ui.dart';

class SpWalletDetailFrame extends StatelessWidget {
  final AtlasEntry entry;

  const SpWalletDetailFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) =>
      AtlasNavigableFrame(entry: entry, builder: _wallet);
}

Widget _wallet(BuildContext context) {
  final display = AtlasWalletScope.of(context);
  return SpWalletDetailPage(
    copy: const (
      title: 'Silent Payment Wallet',
      settings: 'Silent Payments Wallet Settings',
      receive: 'Receive',
      send: 'Send',
      empty: 'Tap Scan to look for incoming silent payments',
      loading: 'Loading transactions…',
      pending: 'Pending',
      today: 'Today',
      yesterday: 'Yesterday',
    ),
    balance: SilentWalletBalance(
      background: const AssetImage('assets/backgrounds/bg_secure_wallet.png'),
      balanceSat: 42000,
      eyeToggle: EyeToggle(
        hideAmounts: display.hideAmounts,
        showLabel: 'Show amounts',
        hideLabel: 'Hide amounts',
        onChanged: (hidden) => display.hideAmounts = hidden,
      ),
      fiatBalance: WalletFiatBalance(
        formattedAmount: demoWalletQuote(42000, display.currency),
        hideAmounts: display.hideAmounts,
        tooltip: 'Default fiat currency',
        currency: display.currency,
        currencies: demoWalletCurrencies,
        onCurrencyChanged: (currency) => display.currency = currency,
      ),
    ),
    isLoading: false,
    scanStatus: 'Scan behind',
    historyByDay: {
      0: [
        (
          id: spDemoTxId,
          buildData: (context) => spActivityItemData(
            context,
            incoming: true,
            signedSats: 42000,
            networkLabel: 'SP',
            isSilentPayment: true,
            status: SpActivityStatus(
              label: 'Verifying',
              failed: false,
              showConfirmedIcon: false,
              onOpenValidation: () =>
                  AtlasLink.open(context, 'tools-sp-header-validation'),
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
  );
}
