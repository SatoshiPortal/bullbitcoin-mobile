import 'package:bull_ui/pages.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart' show BitcoinUnit;
import 'package:widgetbook/widgetbook.dart';
import 'package:widgetbook_annotation/widgetbook_annotation.dart' as widgetbook;

@widgetbook.UseCase(name: 'Wallet home', type: WalletHomePage)
Widget walletHomeUseCase(BuildContext context) {
  final hidden = context.knobs.boolean(label: 'Hide amounts');
  final loading = context.knobs.boolean(label: 'Loading balance');
  return BullAmountScope(
    snapshot: BullAmountSnapshot(
      unit: BitcoinUnit.sats,
      hideAmounts: hidden,
      isReady: true,
    ),
    writeUnit: (_) async => true,
    child: Scaffold(
      body: WalletHomePage(
        waitForRefresh: () async {},
        onRefresh: () async {},
        headerBackgroundHeight: WalletHomeTopSection.minBackgroundHeight,
        header: WalletHomeTopSection(
          actions: BullShortcutBar(
            children: [
              BullShortcut(
                label: 'Swap',
                icon: Icons.swap_horiz,
                onPressed: () {},
              ),
            ],
          ),
          totalSat: loading ? null : 2950000,
          isLoading: loading,
          hideAmounts: hidden,
          showChart: false,
          chart: const SizedBox.shrink(),
          closeChartLabel: 'Back to balance',
          onCloseChart: () {},
        ),
        wallets: WalletCardList(
          unavailableLabel: 'Balance unavailable',
          rows: [
            (
              kind: WalletCardKind.bitcoin,
              title: 'Bitcoin wallet',
              description: null,
              balanceSat: loading ? null : 2950000,
              isSyncing: loading,
            ),
          ],
          onSelectWallet: (_) {},
        ),
        bottomActions: BullReceiveSendButtons(
          receiveLabel: 'Receive',
          sendLabel: 'Send',
          onReceive: () {},
          onSend: () {},
        ),
      ),
    ),
  );
}
