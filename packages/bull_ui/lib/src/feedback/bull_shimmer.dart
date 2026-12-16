import 'package:bull_ui/src/theme/bull_shapes.dart';
import 'package:bull_ui/src/theme/bull_theme.dart';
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
