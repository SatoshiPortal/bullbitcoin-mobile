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

import 'input_frame.dart';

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
    this.attachedDestination,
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

  /// The adjacent destination editor, configured with its attached top edge.
  final Widget? attachedDestination;

  static const double _flipEndInset = BullSpacing.xl + BullSpacing.xs;

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final destination = to;
    final reverse = onSwitch;
    final tooltip = switchTooltip;
    final error = errorText;
    final attached = attachedDestination;
    final attachBottom = attached != null;
    final showFlip =
        destination != null && reverse != null && tooltip != null && !loading;
    final outerHeight = InputFrame.transferRowHeight(context);
    const border = BullSizes.borderHairline;
    // The top edge belongs to FROM, the middle hairline and the bottom edge
    // to TO. Deduct them from the minimum content heights, not from the
    // visible frame, including when a destination editor is attached below.
    final firstHeight =
        outerHeight -
        border -
        (destination == null && !attachBottom ? border : 0);
    final secondHeight = outerHeight - border - (attachBottom ? 0 : border);

    final cardContent = loading
        ? _LoadingRows(
            firstHeight: firstHeight,
            secondHeight: destination == null ? null : secondHeight,
          )
        : Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _PartyRow(
                party: from,
                reserveFlipSpace: showFlip,
                minHeight: firstHeight,
              ),
              if (destination != null) ...[
                Divider(
                  height: BullSizes.borderHairline,
                  thickness: BullSizes.borderHairline,
                  color: colors.outlineVariant,
                ),
                _PartyRow(
                  party: destination,
                  reserveFlipSpace: showFlip,
                  minHeight: secondHeight,
                ),
              ],
            ],
          );

    final card = InputFrame.transferCard(
      context,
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

    final group = attached == null
        ? card
        : Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [card, attached],
          );
    if (error == null) return group;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(context.bullShapes.input),
            border: Border.all(
              color: colors.error,
              width: BullSizes.inputActiveOutline,
            ),
          ),
          child: group,
        ),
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
  const _PartyRow({
    required this.party,
    required this.reserveFlipSpace,
    required this.minHeight,
  });

  final BullTransferParty party;
  final bool reserveFlipSpace;
  final double minHeight;

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final type = context.bullType;
    final tap = party.onTap;
    final name = party.name;
    final balance = party.balance;
    final badge = party.badge;
    final displayTitle = name ?? party.placeholder ?? '';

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
            constraints: BoxConstraints(minHeight: minHeight),
            child: Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(
                BullSpacing.md - BullSizes.borderHairline,
                BullSpacing.xs,
                (BullSizes.touchTarget - BullSizes.buttonIcon) / 2 -
                    BullSizes.borderHairline,
                BullSpacing.xs,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          party.directionLabel.toUpperCase(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: type.sectionLabel.copyWith(
                            color: colors.textMuted,
                          ),
                        ),
                        const Gap(BullSpacing.xxs),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (badge != null) ...[
                              BullWalletBadge(
                                kind: badge,
                                size: BullAttachedCard.walletBadgeSize,
                              ),
                              const Gap(BullSpacing.xs),
                            ],
                            Flexible(
                              child: Text(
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
                            ),
                          ],
                        ),
                        if (balance != null)
                          Padding(
                            // The balance starts under the name, not under
                            // the wallet badge that precedes it.
                            padding: EdgeInsetsDirectional.only(
                              start: badge == null
                                  ? 0
                                  : BullAttachedCard.walletBadgeSize +
                                        BullSpacing.xs,
                            ),
                            child: Text(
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
                          ),
                      ],
                    ),
                  ),
                  if (reserveFlipSpace) const Gap(BullSpacing.xxl),
                  if (tap != null) ...[
                    const Gap(BullSpacing.xs),
                    SizedBox.square(
                      dimension: BullSizes.buttonIcon,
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
  const _LoadingRows({required this.firstHeight, required this.secondHeight});

  final double firstHeight;
  final double? secondHeight;

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final radius = BorderRadius.circular(context.bullShapes.card);
    Widget box(double width, double height) => Container(
      width: width,
      height: height,
      decoration: BoxDecoration(color: colors.surface, borderRadius: radius),
    );
    Widget row(double nameWidth, double subWidth, double minHeight) =>
        ConstrainedBox(
          constraints: BoxConstraints(minHeight: minHeight),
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
                    borderRadius: BorderRadius.circular(
                      context.bullShapes.badge,
                    ),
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
            row(128, 84, firstHeight),
            if (secondHeight case final height?) ...[
              Divider(
                height: BullSizes.borderHairline,
                thickness: BullSizes.borderHairline,
                color: colors.outlineVariant,
              ),
              row(138, 76, height),
            ],
          ],
        ),
      ),
    );
  }
}
