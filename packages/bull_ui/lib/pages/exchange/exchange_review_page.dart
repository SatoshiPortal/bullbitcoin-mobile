import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart' show DefaultTextStyle;

/// An exchange order before it is placed (prototype `ex-buy-review`,
/// `ex-withdraw-review`, `ex-dca-review`): the amount on top, the order's
/// rows, a caption and problems under them, and the action naming what it
/// does.
class ExchangeReviewPage extends StatelessWidget {
  const ExchangeReviewPage({
    super.key,
    required this.title,
    required this.onBack,
    this.hero,
    required this.rows,
    required this.action,
    this.busy = false,
    this.caption,
    this.below = const [],
    this.secondary = const [],
    this.footerNote,
  });

  final String title;
  final VoidCallback onBack;

  /// The amount, usually a `BullAmountHero`.
  final Widget? hero;
  final List<Widget> rows;

  /// Under the rows, such as how long the price holds.
  final Widget? caption;

  /// Notices and problems under the caption.
  final List<Widget> below;

  /// Shows the progress strip under the top bar.
  final bool busy;

  final BullStackAction action;
  final List<BullStackAction> secondary;

  /// Under the actions, such as the line that accepts the terms
  /// (`ex-limit-review`).
  final Widget? footerNote;

  @override
  Widget build(BuildContext context) {
    final under = caption;
    final top = hero;
    return BullPageShell(
      title: title,
      onBack: onBack,
      progress: BullFadingLinearProgress(
        height: 3,
        trigger: busy,
        backgroundColor: context.bull.background,
        foregroundColor: context.bull.primary,
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (top != null) ...[top, const Gap(BullSpacing.lg)],
          BullDetailsTable(framed: false, items: rows),
          if (under != null) ...[
            const Gap(BullSpacing.sm),
            DefaultTextStyle.merge(
              style: context.bullType.caption.copyWith(
                color: context.bull.textMuted,
              ),
              child: under,
            ),
          ],
          for (final widget in below) ...[const Gap(BullSpacing.sm), widget],
        ],
      ),
      footer: switch (footerNote) {
        null => BullActionStack(primary: action, secondary: secondary),
        final note => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            BullActionStack(primary: action, secondary: secondary),
            const Gap(BullSpacing.xs),
            note,
          ],
        ),
      },
    );
  }
}
