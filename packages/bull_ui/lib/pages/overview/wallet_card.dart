import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart'
    show
        BullAmount,
        BullFadingLinearProgress,
        BullShimmerLine,
        BullSizes,
        BullSpacing,
        BullThemeX,
        BullTypographyX,
        BullUiLocalizations,
        BullWalletBadge,
        BullWalletBadgeKind,
        Gap,
        bullDateLocale,
        bullSatsMagnitude;
import 'package:material_ui/material_ui.dart';

/// Backward-compatible alias for [BullWalletBadgeKind].
typedef WalletCardKind = BullWalletBadgeKind;

/// Flat Field Manual wallet row used on Home and wallet pickers.
///
/// Renders loaded, syncing (`balanceSat == null && isSyncing`), and unavailable
/// (`balanceSat == null && !isSyncing`) states with the exact same badge and
/// hairline row geometry.
class WalletCard extends StatelessWidget {
  const WalletCard({
    super.key,
    required this.kind,
    required this.title,
    this.description,
    required this.balanceSat,
    this.unavailableLabel,
    this.onTap,
    this.isSyncing = false,
  });

  final BullWalletBadgeKind kind;
  final String title;
  final String? description;
  final int? balanceSat;
  final String? unavailableLabel;
  final bool isSyncing;
  final void Function()? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final titleStyle = context.bullType.body.copyWith(
      fontWeight: FontWeight.w600,
      color: colors.text,
    );
    final amountStyle = context.bullType.body.copyWith(
      fontWeight: FontWeight.w700,
      color: colors.text,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final subtitleStyle = context.bullType.caption.copyWith(
      color: colors.textMuted,
    );
    final subtitle = description;
    final balance = balanceSat;
    final row = Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: BullSizes.homeCard),
          child: Stack(
            alignment: AlignmentDirectional.centerStart,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: BullSpacing.page,
                  vertical: 14,
                ),
                child: Row(
                  children: [
                    BullWalletBadge(kind: kind),
                    const Gap(14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.center,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            title,
                            style: titleStyle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          if (balance == null && isSyncing) ...[
                            const Gap(4),
                            const Align(
                              alignment: AlignmentDirectional.centerStart,
                              child: BullShimmerLine(width: 120),
                            ),
                          ] else if (balance == null &&
                              unavailableLabel != null) ...[
                            const Gap(2),
                            Text(
                              unavailableLabel!,
                              style: subtitleStyle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ] else if (subtitle != null &&
                              subtitle.isNotEmpty) ...[
                            const Gap(2),
                            Text(
                              subtitle,
                              style: subtitleStyle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ],
                      ),
                    ),
                    if (balance != null) ...[
                      const Gap(12),
                      ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: MediaQuery.sizeOf(context).width * 0.42,
                        ),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: AlignmentDirectional.centerEnd,
                          child: BullAmount.signedSats(
                            balance,
                            interactive: false,
                            contentBuilder: (context, unit, hidden) {
                              final magnitude = bullSatsMagnitude(
                                balance,
                                unit,
                                bullDateLocale(context),
                              );
                              return Text(
                                hidden ? '**' : magnitude,
                                semanticsLabel: hidden
                                    ? BullUiLocalizations.of(context)
                                          .amountHiddenSemantics
                                    : '$magnitude ${unit.code}',
                                style: amountStyle,
                                maxLines: 1,
                              );
                            },
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              Positioned(
                bottom: 0,
                left: BullSpacing.page,
                right: BullSpacing.page,
                child: Divider(height: 1, thickness: 1, color: colors.border),
              ),
              Positioned(
                bottom: 0,
                left: 0,
                right: 0,
                child: BullFadingLinearProgress(
                  trigger: isSyncing,
                  backgroundColor: context.appColors.transparent,
                  foregroundColor: colors.primary,
                  height: 2.5,
                ),
              ),
            ],
          ),
        ),
      ),
    );
    return onTap == null
        ? row
        : MergeSemantics(
            child: Semantics(button: true, enabled: true, child: row),
          );
  }
}
