import 'package:bitcoin_price_pages/bitcoin_price_pages.dart'
    show WalletFiatAmount;
import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart'
    show AlignmentDirectional, Builder, SliverToBoxAdapter;
import 'package:overview_pages/overview_pages.dart'
    show
        WalletDetailAmountText,
        WalletDetailBalanceCard,
        WalletDetailChrome,
        WalletDetailHero,
        WalletPaymentActions,
        walletDetailInset;
import 'package:primitives/primitives.dart' show BitcoinUnit;

import 'ark_amount_text.dart';
import 'ark_fiat.dart';
import 'ark_l10n.dart' show arkLocalizationsOf;

/// A fiat equivalent priced by the host and formatted here for the locale.
/// Pricing and privacy stay in the view.
class ArkFiatEquivalent extends StatelessWidget {
  final ArkFiat value;
  final bool approximate;
  final Color? color;
  final bool chip;

  const ArkFiatEquivalent({
    super.key,
    required this.value,
    required this.color,
    required this.chip,
    this.approximate = false,
  });

  @override
  Widget build(BuildContext context) {
    final text = value.text(context, approximate: approximate);
    final foreground = color ?? context.bull.textMuted;
    if (!chip) {
      return BullText(
        text,
        role: BullTextRole.label,
        color: foreground,
        textAlign: TextAlign.center,
      );
    }
    final fill = context.bull.border.withValues(alpha: 0.3);
    return BullBadge(
      label: text,
      background: fill,
      foreground: foreground,
      border: Border.all(color: fill),
      radius: context.bullShapes.button,
      textStyle: context.bullType.body.copyWith(fontWeight: FontWeight.w500),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    );
  }
}

/// Why the observed account data may not be current.
enum ArkAccountQualifier { loading, stale }

/// What needs the user's attention before anything else.
enum ArkAccountAttention {
  refreshMissed,
  renewalDue,
  cosignersUnconfirmed,
  offFunded,
  unaccounted,
}

final class ArkAccountData {
  final bool enabled;
  final bool hasSnapshot;
  final bool loading;
  final BigInt? sats;
  final bool hidden;
  final ArkAccountQualifier? qualifier;
  final ArkAccountAttention? attention;

  const ArkAccountData({
    required this.enabled,
    required this.hasSnapshot,
    required this.loading,
    required this.sats,
    required this.hidden,
    required this.qualifier,
    required this.attention,
  });
}

class ArkAccountPage extends StatelessWidget {
  final ArkAccountData data;
  final Widget? activity;
  final ArkFiat? fiat;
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
    final loc = arkLocalizationsOf(context);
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
            receiveLabel: loc.arkReceive,
            sendLabel: loc.arkSend,
            onReceive: onReceive,
            onSend: data.enabled ? onSend : null,
            receiveEnabled: data.enabled,
            sendIcon: BullIcons.arrowUpward,
          ),
        ),
      ),
      body: WalletDetailChrome(
        tone: BullPatternTone.arkBlue,
        title: loc.arkTitle,
        onBack: onBack,
        onSettings: onSettings,
        settingsTooltip: loc.arkWalletArkSettings,
        hasHero: data.hasSnapshot,
        child: SafeArea(
          top: false,
          child: BullPullableBody(
            onRefresh: onRefresh,
            showProgress: false,
            slowPlane: data.hasSnapshot ? _hero(context) : null,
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
                          switch (qualifier) {
                            ArkAccountQualifier.loading => loc.arkLoading,
                            ArkAccountQualifier.stale => loc.arkStale,
                          },
                          role: BullTextRole.caption,
                          color: context.bull.textMuted,
                        ),
                      if (!data.hasSnapshot && !data.loading)
                        BullErrorState(
                          message: loc.arkUnavailable,
                          retryLabel: loc.arkTryAgain,
                          onRetry: onRetry,
                        ),
                      if (data.hasSnapshot) ...[
                        if (data.attention case final attention?) ...[
                          if (data.qualifier != null) const Gap(12),
                          BullNotice(
                            body: switch (attention) {
                              ArkAccountAttention.refreshMissed =>
                                loc.arkRefreshMissed,
                              ArkAccountAttention.cosignersUnconfirmed =>
                                loc.arkCosignersUnconfirmed,
                              ArkAccountAttention.renewalDue =>
                                loc.arkRenewalWarning,
                              ArkAccountAttention.offFunded => loc.arkOffFunded,
                              ArkAccountAttention.unaccounted =>
                                loc.arkUnaccounted,
                            },
                            tone: BullNoticeTone.warning,
                            tinted: true,
                            icon: BullIcons.infoOutline,
                            actionHint: loc.arkVtxos,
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
      ),
    );
  }

  Widget _hero(BuildContext context) {
    final loc = arkLocalizationsOf(context);
    final sats = data.sats;
    return _heroCard(
      amount: data.hidden
          ? '**'
          : sats == null
          ? loc.arkUnknown
          : arkSatsMagnitude(context, sats),
      unit: sats == null && !data.hidden
          ? null
          : BitcoinUnit.sats.code.toUpperCase(),
    );
  }

  Widget _heroCard({required String amount, required String? unit}) =>
      WalletDetailHero(
        key: const ValueKey('ark-wallet-balance'),
        tone: BullPatternTone.arkBlue,
        child: WalletDetailBalanceCard(
          balanceText: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: MergeSemantics(
                child: WalletDetailAmountText(
                  amount: amount,
                  unit: unit,
                  hidden: data.hidden,
                ),
              ),
            ),
          ),
          fiatBalance: switch (fiat) {
            final value? when !data.hidden => Builder(
              builder: (context) => Padding(
                padding: const EdgeInsets.only(top: 2),
                child: WalletFiatAmount(
                  formattedAmount: value.magnitude(context),
                  currencyCode: value.currencyCode,
                  hideAmounts: false,
                  style: context.bullType.body,
                  color: context.bull.walletHeroMuted,
                ),
              ),
            ),
            _ => const SizedBox.shrink(),
          },
        ),
      );
}
