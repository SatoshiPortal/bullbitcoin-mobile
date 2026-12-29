import 'package:bull_ui/src/buttons/bull_button_case.dart';

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../theme/bull_tokens.dart';
import '../theme/bull_typography.dart';
import 'bull_button.dart';

/// A localized action and its handler, or a disabled action if null.
final class BullStackAction {
  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;

  const BullStackAction({
    required this.label,
    required this.onPressed,
    this.icon,
  });
}

/// Footer with exactly one filled action first, followed by outlined actions, or
/// last under them with [primaryLast].
///
/// Place in the page or sheet's pinned footer slot; the host owns insets.
final class BullActionStack extends StatelessWidget {
  final BullStackAction primary;
  final List<BullStackAction> secondary;

  /// Puts the filled action at the bottom, where it stays put while outlined
  /// actions come and go above it.
  final bool primaryLast;

  /// Fills [primary] in ink rather than red (prototype `.btn.ink`): for a
  /// screen that already shows the payment, whose main action only helps act
  /// on it (Copy address, Copy invoice) and commits nothing.
  final bool ink;

  const BullActionStack({
    super.key,
    required this.primary,
    this.secondary = const [],
    this.primaryLast = false,
    this.ink = false,
  });

  @override
  Widget build(BuildContext context) {
    final style = context.bullType.label.copyWith(
      fontWeight: FontWeight.w700,
      letterSpacing: BullSizes.buttonTracking,
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        // Keep the same height even when only one translated label wraps.
        final border = secondary.isEmpty ? 0.0 : BullSizes.outlinedButtonBorder;
        final painter = TextPainter(
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
          locale: Localizations.maybeLocaleOf(context),
          textAlign: TextAlign.center,
        );
        var height = BullSizes.button;
        for (final action in [primary, ...secondary]) {
          final iconWidth = action.icon == null
              ? 0.0
              : BullSizes.buttonIcon + BullSpacing.xs;
          final width = math.max(
            0.0,
            constraints.maxWidth - 2 * (BullSpacing.sm + border) - iconWidth,
          );
          painter
            ..text = TextSpan(
              text: bullUpperCase(
                action.label,
                Localizations.maybeLocaleOf(context),
              ),
              style: style,
            )
            ..layout(maxWidth: width);
          final measured =
              painter.height.ceilToDouble() + 2 * (BullSpacing.xs + border);
          if (measured > height) height = measured;
        }
        painter.dispose();
        final filled = (ink ? BullButton.ink : BullButton.primary)(
          label: primary.label,
          onPressed: primary.onPressed,
          iconData: primary.icon,
          iconFirst: true,
          height: height,
          textStyle: style,
          uppercase: true,
          wrapLabel: true,
        );
        final outlined = [
          for (final action in secondary)
            BullButton.secondary(
              label: action.label,
              onPressed: action.onPressed,
              iconData: action.icon,
              iconFirst: true,
              height: height,
              textStyle: style,
              uppercase: true,
              wrapLabel: true,
            ),
        ];
        final actions = Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: BullSpacing.xs,
          children: primaryLast ? [...outlined, filled] : [filled, ...outlined],
        );
        final totalHeight =
            height * (1 + secondary.length) + BullSpacing.xs * secondary.length;
        return totalHeight > constraints.maxHeight
            ? SingleChildScrollView(primary: false, child: actions)
            : actions;
      },
    );
  }
}
