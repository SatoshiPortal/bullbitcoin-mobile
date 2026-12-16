import 'package:bull_ui/bull_ui.dart' show BullReceiveSendButtons, Gap;
import 'package:material_ui/material_ui.dart';

import 'wallet_detail_scaffold.dart';
import 'wallet_refresh_body.dart';

/// The selected wallet's resolved display state, without a native wallet key.
typedef WalletDetailData = ({
  String name,
  int? balanceSat,
  bool isLoading,
  bool isLiquid,
  bool watchOnly,
});

/// Layout for the historical wallet detail, with owner-provided content.
class WalletDetailPage extends StatelessWidget {
  const WalletDetailPage({
    super.key,
    required this.wallet,
    required this.settingsTooltip,
    required this.onSettings,
    required this.unavailableMessage,
    this.scopeHistory = _unscoped,
    required this.onRefresh,
    required this.balanceCard,
    required this.consolidation,
    required this.coinsEntry,
    required this.liquidDisclosure,
    required this.history,
    required this.receiveLabel,
    required this.sendLabel,
    required this.onReceive,
    required this.onSend,
    this.onBack,
  });

  final WalletDetailData wallet;
  final String settingsTooltip;
  final VoidCallback? onSettings;
  final String unavailableMessage;
  final Widget Function(Widget child) scopeHistory;
  final Future<void> Function(BuildContext context) onRefresh;
  final WidgetBuilder balanceCard;
  final WidgetBuilder consolidation;
  final WidgetBuilder coinsEntry;
  final WidgetBuilder liquidDisclosure;
  final WidgetBuilder history;
  final String receiveLabel;
  final String sendLabel;
  final VoidCallback? onReceive;
  final VoidCallback? onSend;
  final VoidCallback? onBack;

  static Widget _unscoped(Widget child) => child;

  @override
  Widget build(BuildContext context) => WalletDetailScaffold(
    walletName: wallet.name,
    settingsTooltip: settingsTooltip,
    onSettings: onSettings,
    isLoading: wallet.isLoading,
    unavailableMessage: unavailableMessage,
    body: wallet.balanceSat == null
        ? null
        : scopeHistory(
            Builder(
              builder: (context) => WalletRefreshBody.pullOnly(
                onRefresh: () => onRefresh(context),
                slivers: [
                  SliverToBoxAdapter(child: balanceCard(context)),
                  if (wallet.isLiquid)
                    SliverToBoxAdapter(child: consolidation(context)),
                  const SliverToBoxAdapter(child: Gap(8)),
                  SliverToBoxAdapter(child: coinsEntry(context)),
                  if (wallet.isLiquid)
                    SliverToBoxAdapter(child: liquidDisclosure(context)),
                  const SliverToBoxAdapter(child: Gap(16)),
                  history(context),
                ],
              ),
            ),
          ),
    onBack: onBack,
    bottomActions: switch (onReceive) {
      final receive? => BullReceiveSendButtons(
        receiveLabel: receiveLabel,
        sendLabel: sendLabel,
        onReceive: receive,
        onSend: wallet.watchOnly ? null : onSend,
      ),
      null => const SizedBox.shrink(),
    },
  );
}
