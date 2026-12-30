import 'package:bull_ui/src/buttons/bull_flip_button.dart';
import 'package:bull_ui/src/data_display/bull_wallet_badge.dart';
import 'package:bull_ui/src/layout/bull_attached_card.dart';
import 'package:bull_ui/src/layout/gap.dart';
import 'package:bull_ui/src/theme/bull_icon.dart';
import 'package:bull_ui/src/theme/bull_shapes.dart';
import 'package:bull_ui/src/theme/bull_theme.dart';
import 'package:bull_ui/src/theme/bull_tokens.dart';
import 'package:bull_ui/src/theme/bull_typography.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shimmer/shimmer.dart';

/// One wallet endpoint rendered inside [BullTransferPairCard].
@immutable
class BullTransferParty {
  const BullTransferParty({
    required this.directionLabel,
    this.name,
    this.balance,
    this.badge,
    this.placeholder,
    this.onTap,
    this.rowKey,
  });

  /// Short direction label such as `From` or `To` (drawn uppercase).
  final String directionLabel;

  /// Selected wallet name; when null, [placeholder] is shown in muted ink.
  final String? name;

  /// Optional formatted balance shown below [name].
  final String? balance;

  /// Shared vector/icon wallet badge from [BullWalletBadge].
  final BullWalletBadgeKind? badge;

  /// Placeholder shown when [name] is null.
  final String? placeholder;

  /// Opens the wallet picker when non-null.
  final VoidCallback? onTap;

  /// Optional widget key applied to the interactive row.
  final Key? rowKey;
}

/// Bordered Field Manual transfer card pairing a source (`FROM`) and optional
/// destination (`TO`) wallet, with the shared round [BullFlipButton] straddling
/// the hairline divider when [onSwitch] is supplied.
class BullTransferPairCard extends StatelessWidget {
  const BullTransferPairCard({
    super.key,
    required this.from,
    this.to,
    this.switchTooltip,
    this.onSwitch,
    this.loading = false,
    this.errorText,
    this.attachBottom = false,
  }) : assert(
         onSwitch == null || switchTooltip != null,
         'Supply switchTooltip whenever onSwitch is provided',
       );

  final BullTransferParty from;
  final BullTransferParty? to;
  final String? switchTooltip;
  final VoidCallback? onSwitch;
  final bool loading;
  final String? errorText;

  /// Rounds only the top corners and omits the bottom border so an attached
  /// destination input below shares one continuous compact card frame.
  final bool attachBottom;

  static const double _rowMinHeight = BullSizes.row + BullSpacing.xxs;
  static const double _flipEndInset = BullSpacing.xl + BullSpacing.xs;

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final shapes = context.bullShapes;
    final destination = to;
    final reverse = onSwitch;
    final tooltip = switchTooltip;
    final error = errorText;
    final showFlip =
        destination != null && reverse != null && tooltip != null && !loading;
    final borderColor = error != null ? colors.error : colors.border;

    final cardContent = loading
        ? _LoadingRows(showSecondRow: destination != null)
        : Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _PartyRow(party: from, reserveFlipSpace: showFlip),
              if (destination != null) ...[
                Divider(
                  height: BullSizes.borderHairline,
                  thickness: BullSizes.borderHairline,
                  color: colors.outlineVariant,
                ),
                _PartyRow(party: destination, reserveFlipSpace: showFlip),
              ],
            ],
          );

    final card = BullAttachedCard(
      backgroundColor: colors.cardBackground,
      borderColor: borderColor,
      radius: shapes.card,
      attachBottom: attachBottom,
      child: showFlip
          ? Stack(
              alignment: AlignmentDirectional.centerEnd,
              children: [
                cardContent,
                PositionedDirectional(
                  end: _flipEndInset,
                  child: Tooltip(
                    message: tooltip,
                    child: BullFlipButton(label: tooltip, onPressed: reverse),
                  ),
                ),
              ],
            )
          : cardContent,
    );

    // Avoid splitting an attached card with an inline error between top & bottom.
    if (error == null || attachBottom) return card;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        card,
        const Gap(BullSpacing.xxs),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: BullSpacing.sm),
          child: Semantics(
            liveRegion: true,
            child: Text(
              error,
              style: context.bullType.label.copyWith(
                fontWeight: FontWeight.w400,
                color: colors.error,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _PartyRow extends StatelessWidget {
  const _PartyRow({required this.party, required this.reserveFlipSpace});

  final BullTransferParty party;
  final bool reserveFlipSpace;

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final type = context.bullType;
    final tap = party.onTap;
    final name = party.name;
    final balance = party.balance;
    final badge = party.badge;
    final displayTitle = name ?? party.placeholder ?? '';
    final labelWidth = MediaQuery.textScalerOf(context)
        .scale(BullAttachedCard.directionLabelWidth);

    return Semantics(
      button: tap != null,
      enabled: tap != null ? true : null,
      label: party.directionLabel,
      value: balance == null ? displayTitle : '$displayTitle, $balance',
      excludeSemantics: true,
      onTap: tap,
      child: Material(
        key: party.rowKey,
        type: MaterialType.transparency,
        child: InkWell(
          onTap: tap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minHeight: BullTransferPairCard._rowMinHeight,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: BullSpacing.md,
                vertical: BullSpacing.xs,
              ),
              child: Row(
                children: [
                  SizedBox(
                    width: labelWidth,
                    child: Text(
                      party.directionLabel.toUpperCase(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: type.sectionLabel.copyWith(
                        color: colors.textMuted,
                      ),
                    ),
                  ),
                  const Gap(BullSpacing.xs),
                  if (badge != null) ...[
                    BullWalletBadge(
                      kind: badge,
                      size: BullAttachedCard.walletBadgeSize,
                    ),
                    const Gap(BullSpacing.sm),
                  ],
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          displayTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: type.body.copyWith(
                            fontWeight: FontWeight.w600,
                            color: name == null
                                ? colors.textMuted
                                : colors.text,
                          ),
                        ),
                        if (balance != null)
                          Text(
                            balance,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: type.caption.copyWith(
                              color: colors.textMuted,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (reserveFlipSpace) const Gap(BullSpacing.xxl),
                  if (tap != null) ...[
                    const Gap(BullSpacing.xs),
                    SizedBox.square(
                      dimension: BullSpacing.lg,
                      child: Center(
                        child: BullIcon(
                          BullIcons.expandMore,
                          size: BullSizes.buttonIcon,
                          color: colors.textMuted,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _LoadingRows extends StatelessWidget {
  const _LoadingRows({required this.showSecondRow});

  final bool showSecondRow;

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final radius = BorderRadius.circular(context.bullShapes.card);
    Widget box(double width, double height) => Container(
      width: width,
      height: height,
      decoration: BoxDecoration(color: colors.surface, borderRadius: radius),
    );
    Widget row(double nameWidth, double subWidth) => ConstrainedBox(
      constraints: const BoxConstraints(
        minHeight: BullTransferPairCard._rowMinHeight,
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: BullSpacing.md,
          vertical: BullSpacing.xs,
        ),
        child: Row(
          children: [
            box(BullSpacing.xl, BullSpacing.sm),
            const Gap(BullSpacing.sm),
            Container(
              width: BullAttachedCard.walletBadgeSize,
              height: BullAttachedCard.walletBadgeSize,
              decoration: BoxDecoration(
                color: colors.surface,
                borderRadius: BorderRadius.circular(context.bullShapes.badge),
              ),
            ),
            const Gap(BullSpacing.sm),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  box(nameWidth, BullSpacing.sm + 2),
                  const Gap(BullSpacing.xxs + 2),
                  box(subWidth, BullSpacing.sm - 1),
                ],
              ),
            ),
          ],
        ),
      ),
    );

    return ExcludeSemantics(
      child: Shimmer.fromColors(
        enabled: !MediaQuery.disableAnimationsOf(context),
        baseColor: colors.shimmerBase,
        highlightColor: colors.shimmerHighlight,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            row(128, 84),
            if (showSecondRow) ...[
              Divider(
                height: BullSizes.borderHairline,
                thickness: BullSizes.borderHairline,
                color: colors.outlineVariant,
              ),
              row(138, 76),
            ],
          ],
        ),
      ),
    );
  }
}
