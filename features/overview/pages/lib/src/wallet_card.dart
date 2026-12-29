import '../generated/l10n/overview_localizations.dart'
    show OverviewLocalizations;

import 'package:bull_ui/bull_ui.dart'
    show
        BullAmount,
        BullFadingLinearProgress,
        BullShapesX,
        BullShimmerLine,
        BullSizes,
        BullThemeX,
        BullTypographyX,
        BullWalletBadgeKind,
        Gap,
        bullDateLocale,
        bullSatsMagnitude;
import 'package:material_ui/material_ui.dart';

/// Backward-compatible alias for [BullWalletBadgeKind].
typedef WalletCardKind = BullWalletBadgeKind;

/// The host can provide a fiat quote styled to match the card's second line,
/// without linking this page package to the price feature.
typedef WalletCardFiatBuilder = Widget Function(
  BuildContext context,
  TextStyle style,
);

/// Tappable wallet tile used on Home.
///
/// Renders loaded, syncing (`balanceSat == null && isSyncing`), and unavailable
/// (`balanceSat == null && !isSyncing`) states with the same geometry. While
/// [isSyncing], a bar in the wallet's network colour runs along its bottom
/// edge.
class WalletCard extends StatefulWidget {
  const WalletCard({
    super.key,
    required this.kind,
    required this.title,
    this.description,
    required this.balanceSat,
    this.unavailableLabel,
    this.onTap,
    this.isSyncing = false,
    this.fiat,
    this.problem,
  });

  final BullWalletBadgeKind kind;
  final String title;
  final String? description;
  final int? balanceSat;
  final String? unavailableLabel;
  final bool isSyncing;
  final WalletCardFiatBuilder? fiat;
  final void Function()? onTap;

  /// Why this wallet cannot be used here, shown as red error text in place
  /// of its subtitle.
  final String? problem;

  @override
  State<WalletCard> createState() => _WalletCardState();
}

class _WalletCardState extends State<WalletCard> {
  static const _press = Duration(milliseconds: 90);
  static const _syncBarHeight = 2.0;

  var _pressed = false;

  void _setPressed(bool pressed) {
    if (_pressed == pressed) return;
    setState(() => _pressed = pressed);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final radius = BorderRadius.circular(context.bullShapes.card);
    final titleStyle = context.bullType.body.copyWith(
      fontWeight: FontWeight.w600,
      color: colors.text,
    );
    final amountStyle = context.bullType.body.copyWith(
      fontWeight: FontWeight.w700,
      color: colors.text,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final secondaryStyle = context.bullType.caption.copyWith(
      color: colors.textMuted,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final interactive = widget.onTap != null;
    final pressed = interactive && _pressed;
    final balance = widget.balanceSat;

    final card = AnimatedContainer(
      duration: _press,
      curve: Curves.easeOut,
      transform: Matrix4.translationValues(0, pressed ? 1 : 0, 0),
      decoration: BoxDecoration(
        color: pressed ? colors.surfaceContainer : colors.cardBackground,
        borderRadius: radius,
        border: Border.all(color: pressed ? colors.outline : colors.cardBorder),
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: widget.onTap,
            onHighlightChanged: interactive ? _setPressed : null,
            splashFactory: NoSplash.splashFactory,
            highlightColor: colors.transparent,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: BullSizes.homeCard),
              child: Stack(
                alignment: AlignmentDirectional.centerStart,
                children: [
                  Padding(
                    padding: const EdgeInsetsDirectional.fromSTEB(
                      14,
                      14,
                      10,
                      14,
                    ),
                    child: Row(
                      children: [
                        _dot(context),
                        const Gap(12),
                        Expanded(
                          child: _identity(titleStyle, secondaryStyle, balance),
                        ),
                        if (balance != null) ...[
                          const Gap(12),
                          _amounts(
                            context,
                            balance,
                            amountStyle,
                            secondaryStyle,
                          ),
                        ],
                        if (interactive) ...[
                          const Gap(6),
                          Icon(
                            Icons.chevron_right,
                            size: 20,
                            color: colors.textMuted,
                          ),
                        ],
                      ],
                    ),
                  ),
                  Positioned(
                    bottom: 0,
                    left: 0,
                    right: 0,
                    child: BullFadingLinearProgress(
                      trigger: widget.isSyncing,
                      height: _syncBarHeight,
                      backgroundColor: colors.transparent,
                      foregroundColor: colors.textMuted.withValues(alpha: 0.6),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    return interactive
        ? MergeSemantics(
            child: Semantics(button: true, enabled: true, child: card),
          )
        : card;
  }

  Widget _identity(
    TextStyle titleStyle,
    TextStyle secondaryStyle,
    int? balance,
  ) {
    final description = widget.description;
    final unavailable = widget.unavailableLabel;
    final problem = widget.problem;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.center,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          widget.title,
          style: titleStyle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        if (problem != null) ...[
          const Gap(2),
          Text(
            problem,
            style: secondaryStyle.copyWith(color: context.bull.error),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ] else if (balance == null && widget.isSyncing) ...[
          const Gap(6),
          const BullShimmerLine(width: 120),
        ] else if (balance == null && unavailable != null) ...[
          const Gap(2),
          Text(
            unavailable,
            style: secondaryStyle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ] else if (description != null && description.isNotEmpty) ...[
          const Gap(2),
          Text(
            description,
            style: secondaryStyle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ],
    );
  }

  Widget _amounts(
    BuildContext context,
    int balance,
    TextStyle amountStyle,
    TextStyle secondaryStyle,
  ) {
    final fiat = widget.fiat;
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxWidth: MediaQuery.sizeOf(context).width * 0.42,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        mainAxisSize: MainAxisSize.min,
        children: [
          FittedBox(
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
                      ? OverviewLocalizations.of(context).amountHiddenSemantics
                      : '$magnitude ${unit.code}',
                  style: amountStyle,
                  maxLines: 1,
                );
              },
            ),
          ),
          if (fiat != null) ...[
            const Gap(2),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerEnd,
              child: fiat(context, secondaryStyle),
            ),
          ],
        ],
      ),
    );
  }

  Widget _dot(BuildContext context) {
    final colors = context.bull;
    final color = switch (widget.kind) {
      BullWalletBadgeKind.bitcoin ||
      BullWalletBadgeKind.silent => colors.bitcoinOrange,
      BullWalletBadgeKind.liquid => colors.liquidTeal,
      BullWalletBadgeKind.ark => colors.arkBlue,
      BullWalletBadgeKind.device => colors.textMuted,
    };
    return Container(
      width: 14,
      height: 14,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(context.bullShapes.badge),
      ),
    );
  }
}
