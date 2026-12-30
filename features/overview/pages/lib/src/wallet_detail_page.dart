import '../generated/l10n/overview_localizations.dart'
    show OverviewLocalizations;

import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'wallet_detail_scaffold.dart';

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
    this.settingsTooltip,
    required this.onSettings,
    this.unavailableMessage,
    this.scopeHistory = _unscoped,
    required this.onRefresh,
    required this.balanceCard,
    required this.consolidation,
    required this.coinsEntry,
    required this.liquidDisclosure,
    required this.history,
    this.receiveLabel,
    this.sendLabel,
    required this.onReceive,
    required this.onSend,
    this.syncingIndicator,
  });

  final WalletDetailData wallet;
  final String? settingsTooltip;
  final VoidCallback? onSettings;
  final String? unavailableMessage;
  final Widget Function(Widget child) scopeHistory;
  final Future<void> Function(BuildContext context) onRefresh;
  final WidgetBuilder balanceCard;
  final WidgetBuilder consolidation;
  final WidgetBuilder coinsEntry;
  final WidgetBuilder liquidDisclosure;
  final WidgetBuilder history;
  final String? receiveLabel;
  final String? sendLabel;
  final VoidCallback? onReceive;
  final VoidCallback? onSend;
  final Widget? syncingIndicator;

  static Widget _unscoped(Widget child) => child;

  BullPatternTone get _tone => wallet.watchOnly
      ? BullPatternTone.ark
      : wallet.isLiquid
      ? BullPatternTone.instant
      : BullPatternTone.bitcoin;

  @override
  Widget build(BuildContext context) => BullAmountLocalUnitScope(
    child: WalletDetailScaffold(
      walletName: wallet.name,
      settingsTooltip:
          settingsTooltip ??
          OverviewLocalizations.of(context).settingsWalletSettingsTitle,
      onSettings: onSettings,
      isLoading: wallet.isLoading,
      unavailableMessage:
          unavailableMessage ??
          OverviewLocalizations.of(context).walletLoadFailed,
      tone: _tone,
      body: wallet.balanceSat == null
          ? null
          : scopeHistory(
              Builder(
                builder: (context) => BullRefreshBody.pullOnly(
                  onRefresh: () => onRefresh(context),
                  showProgress: false,
                  slowPlane: WalletDetailHero(
                    tone: _tone,
                    child: balanceCard(context),
                  ),
                  slivers: [
                    if (syncingIndicator case final indicator?)
                      SliverToBoxAdapter(child: indicator),
                    if (!wallet.isLiquid)
                      SliverToBoxAdapter(child: coinsEntry(context)),
                    if (wallet.isLiquid) ...[
                      SliverToBoxAdapter(child: liquidDisclosure(context)),
                      SliverToBoxAdapter(child: consolidation(context)),
                    ],
                    const SliverToBoxAdapter(child: Gap(16)),
                    history(context),
                  ],
                ),
              ),
            ),
      bottomActions: switch (onReceive) {
        final receive? => WalletPaymentActions(
          receiveLabel: receiveLabel,
          sendLabel: sendLabel,
          onReceive: receive,
          onSend: wallet.watchOnly ? null : onSend,
          sendIcon: BullIcons.arrowUpward,
        ),
        null => const SizedBox.shrink(),
      },
    ),
  );
}

/// Zero-height content for a wallet slot that is not available.
class WalletEmptySlot extends StatelessWidget {
  const WalletEmptySlot({super.key});

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

/// The pinned payment buttons used by both wallet screens.
class WalletPaymentActions extends StatelessWidget {
  const WalletPaymentActions({
    super.key,
    this.receiveLabel,
    this.sendLabel,
    required this.onReceive,
    required this.onSend,
    this.receiveEnabled = true,
    this.sendIcon = BullIcons.cropFree,
  });

  final String? receiveLabel;
  final String? sendLabel;
  final VoidCallback onReceive;
  final VoidCallback? onSend;
  final bool receiveEnabled;
  final IconData sendIcon;

  @override
  Widget build(BuildContext context) => BullReceiveSendButtons(
    receiveLabel:
        receiveLabel ?? OverviewLocalizations.of(context).walletButtonReceive,
    sendLabel: sendLabel ?? OverviewLocalizations.of(context).walletButtonSend,
    onReceive: onReceive,
    onSend: onSend,
    receiveEnabled: receiveEnabled,
    sendIcon: sendIcon,
  );
}

/// The selected Liquid wallet's inline risk link and its full disclosure.
class WalletLiquidDisclosure extends StatelessWidget {
  const WalletLiquidDisclosure({super.key, this.label, this.whyLabel});

  final String? label;
  final String? whyLabel;

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final loc = OverviewLocalizations.of(context);
    final label = this.label ?? loc.walletDetailLiquidNote;
    final why = whyLabel ?? loc.walletDetailLiquidWhy;
    void open() => BullDisclosureSheet.show(
      context,
      title: loc.liquidRiskDisclosureTitle,
      body: loc.liquidRiskDisclosureBody,
      closeLabel: loc.closeDialogButton,
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        walletDetailInset,
        16,
        walletDetailInset,
        0,
      ),
      child: Semantics(
        button: true,
        label: '$label $why',
        hint: loc.liquidRiskDisclosureSemanticLabel,
        onTap: open,
        excludeSemantics: true,
        child: InkWell(
          onTap: open,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Align(
              alignment: AlignmentDirectional.topStart,
              child: Container(
                width: double.infinity,
                decoration: BoxDecoration(
                  border: BorderDirectional(
                    start: BorderSide(width: 3, color: colors.tertiary),
                  ),
                ),
                padding: const EdgeInsetsDirectional.fromSTEB(14, 4, 0, 4),
                child: Text.rich(
                  TextSpan(
                    text: '$label ',
                    children: [
                      TextSpan(
                        text: why,
                        style: TextStyle(
                          color: colors.primaryText,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                  style: context.bullType.walletDetailNote,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The wallet detail's compact consolidation prompt. The owning flow handles taps.
class WalletDetailConsolidationNotice extends StatelessWidget {
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  const WalletDetailConsolidationNotice({
    super.key,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final ink = dark ? colors.onSurface : colors.surfaceFixed;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        walletDetailInset,
        12,
        walletDetailInset,
        0,
      ),
      child: Semantics(
        button: true,
        child: InkWell(
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: 48),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: dark ? colors.surfaceContainer : colors.onSurfaceFixed,
              border: dark ? Border.all(color: colors.outlineVariant) : null,
              borderRadius: BorderRadius.circular(context.bullShapes.card),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                BullIcon(BullIcons.boltOutlined, size: 18, color: ink),
                const Gap(12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: context.bullType.walletDetailNoticeTitle
                            .copyWith(fontWeight: FontWeight.w600, color: ink),
                      ),
                      const Gap(2),
                      Text(
                        subtitle,
                        style: context.bullType.walletDetailNoticeCaption
                            .copyWith(color: ink),
                      ),
                    ],
                  ),
                ),
                const Gap(12),
                BullIcon(BullIcons.chevronRight, size: 14, color: ink),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
