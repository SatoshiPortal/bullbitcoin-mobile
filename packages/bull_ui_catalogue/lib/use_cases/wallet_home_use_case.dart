import 'package:overview_pages/overview_pages.dart'
    show WalletCardKind, WalletCardList, WalletHomePage, WalletHomeTopSection;
import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart' show BitcoinUnit;
import 'package:widgetbook/widgetbook.dart';

import '../catalogue_story.dart';

CataloguePreview walletHomeUseCase() {
  final hideAmountsArg = BoolArg(false, name: 'Hide amounts');
  final loadingBalanceArg = BoolArg(false, name: 'Loading balance');
  return (
    args: [hideAmountsArg, loadingBalanceArg],
    builder: (context) {
      final hidden = hideAmountsArg.value;
      final loading = loadingBalanceArg.value;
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
    },
  );
}
