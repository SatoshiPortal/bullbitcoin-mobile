import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart'
    show BoxFit, Image, ImageProvider, SliverToBoxAdapter;

class ArkWalletArtwork extends StatelessWidget {
  final ImageProvider image;

  const ArkWalletArtwork({super.key, required this.image});

  @override
  Widget build(BuildContext context) => Image(image: image, fit: BoxFit.cover);
}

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
  final String? qualifier;
  final String? attention;

  const ArkAccountData({
    required this.enabled,
    required this.hasSnapshot,
    required this.loading,
    required this.balance,
    required this.qualifier,
    required this.attention,
  });
}

final class ArkAccountCopy {
  final String receive;
  final String send;
  final String title;
  final String walletArkSettings;
  final String unavailable;
  final String tryAgain;

  const ArkAccountCopy({
    required this.receive,
    required this.send,
    required this.title,
    required this.walletArkSettings,
    required this.unavailable,
    required this.tryAgain,
  });
}

class ArkAccountPage extends StatelessWidget {
  final ArkAccountData data;
  final ArkAccountCopy copy;
  final Widget? activity;
  final Widget? fiat;
  final Widget? walletBackground;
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
    required this.walletBackground,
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
      // Same paired buttons and insets as the app's wallet screens.
      bottomNavigationBar: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 16),
          child: Row(
            children: [
              Expanded(
                child: _paymentButton(
                  copy.receive,
                  BullIcons.arrowDownward,
                  onReceive,
                ),
              ),
              const Gap(BullSpacing.xxs),
              Expanded(
                child: _paymentButton(copy.send, BullIcons.arrowUpward, onSend),
              ),
            ],
          ),
        ),
      ),
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            BullTopBar(
              title: copy.title,
              onBack: onBack,
              actionIcon: BullIcons.settings,
              actionTooltip: copy.walletArkSettings,
              onAction: onSettings,
            ),
            Expanded(
              child: BullPullableBody(
                onRefresh: onRefresh,
                slowPlane: data.hasSnapshot ? _hero(context) : null,
                slivers: [
                  SliverToBoxAdapter(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Gap(BullSpacing.xs),
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: BullSpacing.md,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              ?_qualifier(context),
                              // A failed refresh keeps the data shown; the
                              // note above says when it is only the last one.
                              // No data at all: the app's error state.
                              if (!data.hasSnapshot && !data.loading)
                                BullErrorState(
                                  message: copy.unavailable,
                                  retryLabel: copy.tryAgain,
                                  onRetry: onRetry,
                                ),
                              if (data.hasSnapshot) ...[
                                if (data.attention case final attention?)
                                  BullInfoCard(
                                    description: attention,
                                    tagColor: context.bull.tertiary,
                                    bgColor: context.bull.warningContainer,
                                    onTap: onVtxos,
                                  )
                                else
                                  const SizedBox.shrink(),
                                const Gap(BullSpacing.md),
                                // Like the app's wallets: unsettled funds show
                                // as Pending in the list, not in a frame.
                                ?activity,
                              ],
                            ],
                          ),
                        ),
                        const Gap(BullSpacing.sm),
                      ],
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

  Widget _hero(BuildContext context) {
    final background = walletBackground;
    // Same card as the app's Secure Bitcoin wallet: full width, its artwork
    // behind the balance, and its orange bottom edge.
    return SizedBox(
      key: const ValueKey('ark-wallet-balance'),
      height: 185,
      child: Stack(
        children: [
          Positioned.fill(
            child: BullPullableBody.stationaryBackdrop(
              child: Container(
                decoration: BoxDecoration(
                  color: context.bull.secondaryFixed,
                  borderRadius: BorderRadius.circular(context.bullShapes.card),
                  border: Border(
                    bottom: BorderSide(
                      color: context.bull.onTertiary,
                      width: 9,
                    ),
                  ),
                ),
                child: background == null
                    ? null
                    : ExcludeSemantics(child: background),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(bottom: 9),
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  BullText(
                    data.balance,
                    role: BullTextRole.headline,
                    color: context.bull.onPrimary,
                    textAlign: TextAlign.center,
                  ),
                  if (fiat case final value?) ...[
                    const Gap(BullSpacing.sm),
                    value,
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  // Says when the figures are loading or may be out of date; refresh itself
  // is pull-to-refresh plus a named semantics action, as on the app's wallets.
  Widget? _qualifier(BuildContext context) {
    final qualifier = data.qualifier;
    if (qualifier == null) return null;
    return Padding(
      padding: const EdgeInsets.only(bottom: BullSpacing.xs),
      child: BullText(
        qualifier,
        role: BullTextRole.caption,
        color: context.bull.textMuted,
        textAlign: TextAlign.center,
      ),
    );
  }

  Widget _paymentButton(String label, IconData icon, VoidCallback onPressed) =>
      BullButton.secondary(
        label: label,
        iconData: icon,
        iconFirst: true,
        onPressed: data.enabled ? onPressed : null,
      );
}
