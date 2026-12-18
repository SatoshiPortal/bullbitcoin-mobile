import 'package:material_ui/material_ui.dart';

import '../layout/gap.dart';
import '../theme/bull_theme.dart';
import '../theme/bull_tokens.dart';
import 'bull_shimmer.dart';

/// Inert hero, field rows and pinned controls for an unresolved Details page.
///
/// Supply bounded height, for example `BullPageShell(scrollable: false)`.
final class BullDetailsSkeleton extends StatelessWidget {
  final String loadingLabel;
  final int rowCount;
  final int actionCount;

  const BullDetailsSkeleton({
    super.key,
    required this.loadingLabel,
    this.rowCount = 4,
    this.actionCount = 2,
  }) : assert(rowCount >= 0),
       assert(actionCount >= 0);

  @override
  Widget build(BuildContext context) => _SkeletonLayout(
    loadingLabel: loadingLabel,
    actionCount: actionCount,
    children: [
      const Padding(
        padding: EdgeInsets.symmetric(vertical: BullSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _SkeletonBox(height: BullSpacing.xxl, width: 208),
            Gap(BullSpacing.xs),
            _SkeletonLine(width: 92),
          ],
        ),
      ),
      for (var i = 0; i < rowCount; i++) ...[
        const SizedBox(
          height: BullSizes.rowCompact,
          child: Row(
            children: [
              Expanded(child: _SkeletonLine(width: 96)),
              Gap(BullSpacing.md),
              Expanded(
                child: Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: _SkeletonLine(width: 124),
                ),
              ),
            ],
          ),
        ),
        if (i + 1 < rowCount)
          Divider(
            height: BullSizes.borderHairline,
            color: context.bull.outlineVariant,
          ),
      ],
    ],
  );
}

/// Inert scene, step rail, status text and pinned button placeholder.
///
/// Supply bounded height, for example `BullPageShell(scrollable: false)`.
final class BullStatusSkeleton extends StatelessWidget {
  final String loadingLabel;
  final int stepCount;

  const BullStatusSkeleton({
    super.key,
    required this.loadingLabel,
    this.stepCount = 4,
  }) : assert(stepCount > 0);

  @override
  Widget build(BuildContext context) => _SkeletonLayout(
    loadingLabel: loadingLabel,
    actionCount: 1,
    children: [
      const Gap(BullSpacing.md),
      const _SkeletonBox(height: 300),
      const Gap(BullSpacing.lg),
      Row(
        children: [
          for (var i = 0; i < stepCount; i++) ...[
            if (i != 0) const Gap(BullSpacing.xs),
            const Expanded(child: _SkeletonLine(height: 6)),
          ],
        ],
      ),
      const Gap(BullSpacing.md),
      const _SkeletonLine(width: 220, height: 38),
      const Gap(BullSpacing.xs),
      const _SkeletonLine(width: 164, height: 28),
      const Gap(BullSpacing.xs),
      const _SkeletonLine(width: 96),
    ],
  );
}

final class _SkeletonLayout extends StatelessWidget {
  final String loadingLabel;
  final int actionCount;
  final List<Widget> children;

  const _SkeletonLayout({
    required this.loadingLabel,
    required this.actionCount,
    required this.children,
  });

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    liveRegion: true,
    label: loadingLabel,
    child: ExcludeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: SingleChildScrollView(
              primary: false,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: children,
              ),
            ),
          ),
          for (var i = 0; i < actionCount; i++) ...[
            const Gap(BullSpacing.xs),
            const _SkeletonBox(height: BullSizes.button),
          ],
        ],
      ),
    ),
  );
}

final class _SkeletonBox extends StatelessWidget {
  final double height;
  final double? width;

  const _SkeletonBox({required this.height, this.width});

  @override
  Widget build(BuildContext context) => BullShimmerBox(
    height: height,
    width: width,
    padding: EdgeInsets.zero,
    margin: EdgeInsets.zero,
  );
}

final class _SkeletonLine extends StatelessWidget {
  final double height;
  final double width;

  const _SkeletonLine({
    this.height = BullSpacing.sm,
    this.width = double.infinity,
  });

  @override
  Widget build(BuildContext context) =>
      BullShimmerLine(width: width, height: height, padding: EdgeInsets.zero);
}
