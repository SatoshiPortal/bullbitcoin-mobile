import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart'
    show AlignmentDirectional, Builder, Icons, SliverToBoxAdapter;

import '../overview/wallet_detail_balance_amount.dart';
import '../overview/wallet_detail_balance_card.dart';
import '../overview/wallet_detail_page.dart';
import '../overview/wallet_detail_scaffold.dart';
import '../overview/wallet_fiat_balance.dart';

/// An already formatted fiat equivalent; pricing and privacy stay in the view.
class ArkFiatEquivalent extends StatelessWidget {
  final String value;
  final Color? color;
  final bool chip;

  const ArkFiatEquivalent({
    super.key,
    required this.value,
    required this.color,
    required this.chip,
  });

  @override
  Widget build(BuildContext context) {
    final foreground = color ?? context.bull.textMuted;
    if (!chip) {
      return BullText(
        value,
        role: BullTextRole.label,
        color: foreground,
        textAlign: TextAlign.center,
      );
    }
    final fill = context.bull.border.withValues(alpha: 0.3);
    return BullBadge(
      label: value,
      background: fill,
      foreground: foreground,
      border: Border.all(color: fill),
      radius: context.bullShapes.button,
      textStyle: context.bullType.body.copyWith(fontWeight: FontWeight.w500),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    );
  }
}

final class ArkAccountData {
  final bool enabled;
  final bool hasSnapshot;
  final bool loading;
  final String balance;
  final String? unit;
  final bool hidden;
  final String? qualifier;
  final String? attention;

  const ArkAccountData({
    required this.enabled,
    required this.hasSnapshot,
    required this.loading,
    required this.balance,
    this.unit,
    this.hidden = false,
    required this.qualifier,
    required this.attention,
  });
}

final class ArkAccountCopy {
  final String receive;
  final String send;
  final String title;
  final String walletArkSettings;
  final String vtxos;
  final String unavailable;
  final String tryAgain;

  const ArkAccountCopy({
    required this.receive,
    required this.send,
    required this.title,
    required this.walletArkSettings,
    required this.vtxos,
    required this.unavailable,
    required this.tryAgain,
  });
}

class ArkAccountPage extends StatelessWidget {
  final ArkAccountData data;
  final ArkAccountCopy copy;
  final Widget? activity;
  final String? fiat;
  final VoidCallback onBack;
  final VoidCallback onSend;
  final VoidCallback onReceive;
  final VoidCallback onVtxos;
  final VoidCallback onSettings;
  final Future<void> Function() onRefresh;
  final VoidCallback onRetry;

  const ArkAccountPage({
    super.key,
    required this.data,
    required this.copy,
    required this.activity,
    required this.fiat,
    required this.onBack,
    required this.onSend,
    required this.onReceive,
    required this.onVtxos,
    required this.onSettings,
    required this.onRefresh,
    required this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    return BullScaffold(
      backgroundColor: context.bull.background,
      bottomNavigationBar: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: walletDetailInset,
            vertical: 16,
          ),
          child: WalletPaymentActions(
            receiveLabel: copy.receive,
            sendLabel: copy.send,
            onReceive: onReceive,
            onSend: data.enabled ? onSend : null,
            receiveEnabled: data.enabled,
            sendIcon: BullIcons.arrowUpward,
          ),
        ),
      ),
      body: SafeArea(
        top: !data.hasSnapshot,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!data.hasSnapshot)
              BullTopBar(
                title: copy.title,
                onBack: onBack,
                actionIcon: Icons.settings_outlined,
                actionTooltip: copy.walletArkSettings,
                onAction: onSettings,
              ),
            Expanded(
              child: BullPullableBody(
                onRefresh: onRefresh,
                slowPlane: data.hasSnapshot ? _hero() : null,
                slivers: [
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(
                        walletDetailInset,
                        12,
                        walletDetailInset,
                        12,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (data.qualifier case final qualifier?)
                            BullText(
                              qualifier,
                              role: BullTextRole.caption,
                              color: context.bull.textMuted,
                            ),
                          if (!data.hasSnapshot && !data.loading)
                            BullErrorState(
                              message: copy.unavailable,
                              retryLabel: copy.tryAgain,
                              onRetry: onRetry,
                            ),
                          if (data.hasSnapshot) ...[
                            if (data.attention case final attention?) ...[
                              if (data.qualifier != null) const Gap(12),
                              BullNotice(
                                body: attention,
                                tone: BullNoticeTone.warning,
                                tinted: true,
                                icon: Icons.info_outline,
                                actionHint: copy.vtxos,
                                onTap: onVtxos,
                              ),
                            ],
                            const Gap(16),
                            ?activity,
                          ],
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _hero() => WalletDetailHero(
    key: const ValueKey('ark-wallet-balance'),
    tone: BullPatternTone.arkBlue,
    title: copy.title,
    onBack: onBack,
    onSettings: onSettings,
    settingsTooltip: copy.walletArkSettings,
    child: WalletDetailBalanceCard.fieldManual(
      balanceText: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          child: MergeSemantics(
            child: WalletDetailAmountText(
              amount: data.balance,
              unit: data.unit,
              hidden: data.hidden,
            ),
          ),
        ),
      ),
      fiatBalance: Builder(
        builder: (context) => ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.only(top: 2),
            child: WalletFiatAmount(
              formattedAmount: fiat,
              hideAmounts: false,
              style: context.bullType.body,
              color: Color.lerp(
                context.bull.onSurfaceInkMuted,
                context.bull.onPrimary,
                .58,
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
