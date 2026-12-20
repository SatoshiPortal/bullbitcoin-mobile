import 'package:bull_ui/src/inputs/bull_pin_pad.dart';
import 'package:bull_ui/src/layout/gap.dart';
import 'package:bull_ui/src/theme/bull_shapes.dart';
import 'package:bull_ui/src/theme/bull_theme.dart';
import 'package:bull_ui/src/theme/bull_tokens.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shimmer/shimmer.dart';

/// Shimmering skeleton box.
///
/// The box sits in a start-aligned, shrink-wrapped column so a fixed [width]
/// is kept even when the parent stretches its children.
class BullShimmerBox extends StatelessWidget {
  const BullShimmerBox({
    super.key,
    required this.height,
    this.width,
    this.padding,
    this.margin = const EdgeInsets.all(16),
  });

  /// Box height.
  final double height;

  /// Box width (defaults to full width).
  final double? width;

  /// Outer padding.
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry margin;

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    return Shimmer.fromColors(
      enabled: !MediaQuery.disableAnimationsOf(context),
      baseColor: colors.shimmerBase,
      highlightColor: colors.shimmerHighlight,
      child: Padding(
        padding: padding ?? const EdgeInsets.symmetric(horizontal: 16.0),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: width ?? double.infinity,
              height: height,
              margin: margin,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(context.bullShapes.card),
                color: colors.surface,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Shimmering skeleton line.
///
/// Like [BullShimmerBox], a fixed [width] is kept even inside a stretching
/// parent.
class BullShimmerLine extends StatelessWidget {
  const BullShimmerLine({
    super.key,
    this.width = double.infinity,
    this.height = 12.0,
    this.padding = const EdgeInsets.symmetric(horizontal: 16.0, vertical: 16.0),
  });

  /// Line width.
  final double width;

  /// Line height.
  final double height;

  /// Outer padding.
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    return Shimmer.fromColors(
      enabled: !MediaQuery.disableAnimationsOf(context),
      baseColor: colors.shimmerBase,
      highlightColor: colors.shimmerHighlight,
      child: Padding(
        padding: padding,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(width: width, height: height, color: colors.surface),
          ],
        ),
      ),
    );
  }
}

/// Two-column shimmering skeleton matching the recovery phrase word grid.
class BullMnemonicWordsShimmer extends StatelessWidget {
  const BullMnemonicWordsShimmer({
    super.key,
    this.count = 12,
    this.itemHeight = 41,
    this.bottomSpacing = 20,
  });

  /// Number of word slots to display (typically 12 or 24).
  final int count;

  /// Height of each word pill placeholder.
  final double itemHeight;

  /// Vertical space beneath each row of word placeholders.
  final double bottomSpacing;

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final rows = (count + 1) ~/ 2;
    return ExcludeSemantics(
      child: Shimmer.fromColors(
        enabled: !MediaQuery.disableAnimationsOf(context),
        baseColor: colors.shimmerBase,
        highlightColor: colors.shimmerHighlight,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < rows; i++)
              Row(
                children: [
                  Expanded(child: _slot(context, colors.surface)),
                  if (i + rows < count)
                    Expanded(child: _slot(context, colors.surface))
                  else
                    const Expanded(child: SizedBox()),
                ],
              ),
          ],
        ),
      ),
    );
  }

  Widget _slot(BuildContext context, Color surfaceColor) => Container(
    height: itemHeight,
    margin: EdgeInsets.fromLTRB(8, 0, 8, bottomSpacing),
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(context.bullShapes.card),
      color: surfaceColor,
    ),
  );
}

/// Shimmering skeleton matching the PIN entry / unlock layout:
/// prompt, PIN field, primary CTA button above the 4x3 keypad.
class BullPinEntryShimmer extends StatelessWidget {
  const BullPinEntryShimmer({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final shapes = context.bullShapes;
    return ExcludeSemantics(
      child: Shimmer.fromColors(
        enabled: !MediaQuery.disableAnimationsOf(context),
        baseColor: colors.shimmerBase,
        highlightColor: colors.shimmerHighlight,
        child: Column(
          children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 32),
                child: Column(
                  children: [
                    const Gap(30),
                    Container(
                      width: 180,
                      height: 22,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(shapes.card),
                        color: colors.surface,
                      ),
                    ),
                    const Gap(16),
                    Container(
                      width: 240,
                      height: 14,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(shapes.card),
                        color: colors.surface,
                      ),
                    ),
                    const Gap(30),
                    Container(
                      width: double.infinity,
                      height: 54,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(shapes.input),
                        color: colors.surface,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: BullSpacing.page,
                vertical: BullSpacing.xs,
              ),
              child: Container(
                width: double.infinity,
                height: 52,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(shapes.button),
                  color: colors.surface,
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(32, 8, 32, 24),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final metrics = BullPinPad.grid.resolve(
                    constraints,
                    MediaQuery.sizeOf(context),
                  );
                  return Center(
                    child: SizedBox(
                      width: metrics.width,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (var row = 0; row < 4; row++)
                            Padding(
                              padding: EdgeInsets.only(top: metrics.gap),
                              child: Row(
                                children: [
                                  for (var col = 0; col < 3; col++) ...[
                                    if (col > 0) SizedBox(width: metrics.gap),
                                    Expanded(
                                      child: Container(
                                        height: metrics.keyHeight,
                                        decoration: BoxDecoration(
                                          borderRadius: BorderRadius.circular(
                                            shapes.key,
                                          ),
                                          color: colors.surface,
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Shimmering skeleton matching a day-grouped transaction list.
class BullTransactionListShimmer extends StatelessWidget {
  const BullTransactionListShimmer({super.key, this.itemCount = 6});

  final int itemCount;

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final radius = BorderRadius.circular(context.bullShapes.card);
    return RepaintBoundary(
      child: Shimmer.fromColors(
        enabled: !MediaQuery.disableAnimationsOf(context),
        baseColor: colors.shimmerBase,
        highlightColor: colors.shimmerHighlight,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: BullSpacing.page),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 72,
                height: 12,
                decoration: BoxDecoration(
                  color: colors.surface,
                  borderRadius: radius,
                ),
              ),
              const Gap(BullSpacing.md),
              for (var i = 0; i < itemCount; i++) ...[
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: BullSpacing.sm),
                  child: Row(
                    children: [
                      Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          color: colors.surface,
                          borderRadius: radius,
                        ),
                      ),
                      const Gap(BullSpacing.sm),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              width: i.isEven ? 120 : 96,
                              height: 14,
                              decoration: BoxDecoration(
                                color: colors.surface,
                                borderRadius: radius,
                              ),
                            ),
                            const Gap(BullSpacing.xs),
                            Container(
                              width: i.isEven ? 88 : 112,
                              height: 11,
                              decoration: BoxDecoration(
                                color: colors.surface,
                                borderRadius: radius,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const Gap(BullSpacing.sm),
                      Container(
                        width: 76,
                        height: 14,
                        decoration: BoxDecoration(
                          color: colors.surface,
                          borderRadius: radius,
                        ),
                      ),
                    ],
                  ),
                ),
                if (i + 1 < itemCount)
                  Divider(
                    height: BullSizes.borderHairline,
                    color: colors.outlineVariant,
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Shimmering skeleton matching the RecoverBull flow entry screen
/// (provider cards for vault flows, or settings rows for key server settings).
class BullRecoverBullFlowShimmer extends StatelessWidget {
  const BullRecoverBullFlowShimmer({super.key, this.settings = false});

  final bool settings;

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final radius = BorderRadius.circular(context.bullShapes.card);
    return ExcludeSemantics(
      child: Shimmer.fromColors(
        enabled: !MediaQuery.disableAnimationsOf(context),
        baseColor: colors.shimmerBase,
        highlightColor: colors.shimmerHighlight,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: BullSpacing.page,
            vertical: BullSpacing.md,
          ),
          child: settings
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 112,
                      height: 12,
                      decoration: BoxDecoration(
                        color: colors.surface,
                        borderRadius: radius,
                      ),
                    ),
                    const Gap(BullSpacing.sm),
                    for (var i = 0; i < 3; i++) ...[
                      Container(
                        width: double.infinity,
                        height: BullSizes.rowCompact,
                        decoration: BoxDecoration(
                          color: colors.surface,
                          borderRadius: radius,
                        ),
                      ),
                      if (i < 2) const Gap(BullSpacing.xs),
                    ],
                  ],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 220,
                      height: 26,
                      decoration: BoxDecoration(
                        color: colors.surface,
                        borderRadius: radius,
                      ),
                    ),
                    const Gap(BullSpacing.xl),
                    for (var i = 0; i < 2; i++) ...[
                      Container(
                        width: double.infinity,
                        height: 76,
                        decoration: BoxDecoration(
                          color: colors.surface,
                          borderRadius: radius,
                        ),
                      ),
                      if (i == 0) const Gap(BullSpacing.sm),
                    ],
                  ],
                ),
        ),
      ),
    );
  }
}

/// Shimmering skeleton matching the centered hero amount, fiat equivalent,
/// and inline available-balance row on the Swap / Transfer entry screen.
class BullSwapAmountShimmer extends StatelessWidget {
  const BullSwapAmountShimmer({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final radius = BorderRadius.circular(context.bullShapes.card);
    return ExcludeSemantics(
      child: Shimmer.fromColors(
        enabled: !MediaQuery.disableAnimationsOf(context),
        baseColor: colors.shimmerBase,
        highlightColor: colors.shimmerHighlight,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Container(
                  width: 148,
                  height: 54,
                  decoration: BoxDecoration(
                    color: colors.surface,
                    borderRadius: radius,
                  ),
                ),
                const Gap(BullSpacing.xs),
                Container(
                  width: 44,
                  height: 24,
                  decoration: BoxDecoration(
                    color: colors.surface,
                    borderRadius: radius,
                  ),
                ),
              ],
            ),
            const Gap(BullSpacing.sm),
            Container(
              width: 112,
              height: 14,
              decoration: BoxDecoration(
                color: colors.surface,
                borderRadius: radius,
              ),
            ),
            const Gap(BullSpacing.sm),
            Container(
              width: 184,
              height: 12,
              decoration: BoxDecoration(
                color: colors.surface,
                borderRadius: radius,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
