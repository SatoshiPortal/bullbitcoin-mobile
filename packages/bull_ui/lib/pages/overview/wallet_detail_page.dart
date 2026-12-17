import 'package:bull_ui/bull_ui.dart';
import 'package:flutter/services.dart' show SystemUiOverlayStyle;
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
    this.fieldManual = false,
    this.syncingIndicator,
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
  final bool fieldManual;
  final Widget? syncingIndicator;

  static Widget _unscoped(Widget child) => child;

  @override
  Widget build(BuildContext context) => WalletDetailScaffold(
    walletName: wallet.name,
    settingsTooltip: settingsTooltip,
    onSettings: onSettings,
    isLoading: wallet.isLoading,
    unavailableMessage: unavailableMessage,
    fieldManual: fieldManual,
    body: wallet.balanceSat == null
        ? null
        : scopeHistory(
            Builder(
              builder: (context) => WalletRefreshBody.pullOnly(
                onRefresh: () => onRefresh(context),
                slowPlane: fieldManual
                    ? WalletDetailHero(
                        title: wallet.name,
                        tone: wallet.watchOnly
                            ? BullPatternTone.ark
                            : wallet.isLiquid
                            ? BullPatternTone.instant
                            : BullPatternTone.bitcoin,
                        settingsTooltip: settingsTooltip,
                        onSettings: onSettings,
                        onBack: () => Navigator.maybePop(context),
                        child: balanceCard(context),
                      )
                    : balanceCard(context),
                slivers: fieldManual
                    ? [
                        if (!wallet.isLiquid)
                          SliverToBoxAdapter(child: coinsEntry(context)),
                        if (syncingIndicator case final indicator?)
                          SliverToBoxAdapter(child: indicator),
                        if (wallet.isLiquid) ...[
                          SliverToBoxAdapter(child: liquidDisclosure(context)),
                          SliverToBoxAdapter(child: consolidation(context)),
                        ],
                        const SliverToBoxAdapter(child: Gap(16)),
                        history(context),
                      ]
                    : [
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
    bottomActions: switch (onReceive) {
      final receive? => WalletPaymentActions(
        receiveLabel: receiveLabel,
        sendLabel: sendLabel,
        onReceive: receive,
        onSend: wallet.watchOnly ? null : onSend,
        sendIcon: fieldManual ? BullIcons.arrowUpward : Icons.crop_free,
      ),
      null => const SizedBox.shrink(),
    },
  );
}

/// Patterned wallet heading and balance, with no assumptions about its owner.
class WalletDetailHero extends StatelessWidget {
  final String title;
  final BullPatternTone tone;
  final String settingsTooltip;
  final VoidCallback onBack;
  final VoidCallback? onSettings;
  final Widget child;

  const WalletDetailHero({
    super.key,
    required this.title,
    required this.tone,
    required this.settingsTooltip,
    required this.onBack,
    required this.onSettings,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final theme = Theme.of(context);
    final foreground = colors.onPrimary;
    final stops = switch (tone) {
      BullPatternTone.ark || BullPatternTone.arkBlue => [.85, .45, .10],
      BullPatternTone.instant => [.92, .55, .12],
      _ => [.92, .55, .15],
    };
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarBrightness: Brightness.dark,
        statusBarIconBrightness: Brightness.light,
      ),
      child: Stack(
        children: [
          Positioned.fill(
            child: BullPullableBody.stationaryBackdrop(
              child: DecoratedBox(
                position: DecorationPosition.foreground,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    stops: const [0, .6, 1],
                    colors: [
                      for (final alpha in stops)
                        colors.onSurfaceFixed.withValues(alpha: alpha),
                    ],
                  ),
                ),
                child: BullPatternBackground(
                  tone: tone,
                  scrim: BullPatternScrim.none,
                ),
              ),
            ),
          ),
          SafeArea(
            bottom: false,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Theme(
                  data: theme.copyWith(
                    extensions: [
                      ...theme.extensions.values.where(
                        (extension) => extension is! BullTheme,
                      ),
                      colors.copyWith(text: foreground),
                    ],
                  ),
                  child: BullTopBar(
                    title: title,
                    onBack: onBack,
                    onAction: onSettings,
                    actionIcon: Icons.settings_outlined,
                    actionTooltip: settingsTooltip,
                  ),
                ),
                child,
              ],
            ),
          ),
        ],
      ),
    );
  }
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
    required this.receiveLabel,
    required this.sendLabel,
    required this.onReceive,
    required this.onSend,
    this.receiveEnabled = true,
    this.sendIcon = Icons.crop_free,
  });

  final String receiveLabel;
  final String sendLabel;
  final VoidCallback onReceive;
  final VoidCallback? onSend;
  final bool receiveEnabled;
  final IconData sendIcon;

  @override
  Widget build(BuildContext context) => BullReceiveSendButtons(
    receiveLabel: receiveLabel,
    sendLabel: sendLabel,
    onReceive: onReceive,
    onSend: onSend,
    receiveEnabled: receiveEnabled,
    sendIcon: sendIcon,
  );
}

/// The selected Liquid wallet's inline risk link and its full disclosure.
class WalletLiquidDisclosure extends StatelessWidget {
  const WalletLiquidDisclosure({
    super.key,
    required this.label,
    required this.semanticLabel,
    required this.title,
    required this.body,
    required this.closeLabel,
    this.whyLabel,
  });

  final String label;
  final String semanticLabel;
  final String title;
  final String body;
  final String closeLabel;
  final String? whyLabel;

  @override
  Widget build(BuildContext context) {
    if (whyLabel case final why?) {
      final colors = context.bull;
      void open() => BullDisclosureSheet.show(
        context,
        title: title,
        body: body,
        closeLabel: closeLabel,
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
          hint: semanticLabel,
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
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: BullDisclosureLink(
        label: label,
        semanticLabel: semanticLabel,
        title: title,
        body: body,
        closeLabel: closeLabel,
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
                Icon(Icons.bolt_outlined, size: 18, color: ink),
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
                Icon(Icons.chevron_right, size: 14, color: ink),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
