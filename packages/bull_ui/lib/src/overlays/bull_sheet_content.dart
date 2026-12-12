import 'dart:math' as math;

import 'package:bull_ui/src/theme/bull_glyph.dart';
import 'package:bull_ui/src/theme/bull_theme.dart';
import 'package:bull_ui/src/theme/bull_tokens.dart';
import 'package:bull_ui/src/theme/bull_typography.dart';
import 'package:material_ui/material_ui.dart';

/// Overrides the default close action of a [BullSheetContent].
final class BullSheetCloseAction {
  final String tooltip;
  final VoidCallback onPressed;

  const BullSheetCloseAction({required this.tooltip, required this.onPressed});
}

/// Content for a `BullBottomSheet.show` route: heading, scrolling body, and
/// optional pinned footer. Pass non-scrollable content to [body].
///
/// This widget applies the bottom IME inset and consumes it from the body and
/// footer's [MediaQuery]. Leave the route's `avoidKeyboard` option off.
final class BullSheetContent extends StatelessWidget {
  final String title;
  final Widget body;
  final Widget? footer;

  /// Whether to grow the standard bottom gap to fit the system safe area.
  /// Disable only for sheets with an existing bottom layout.
  final bool respectBottomSafeArea;

  /// Defaults to the localized Close action, which pops the enclosing route.
  final BullSheetCloseAction? close;

  const BullSheetContent({
    super.key,
    required this.title,
    required this.body,
    this.footer,
    this.close,
    this.respectBottomSafeArea = true,
  });

  @override
  Widget build(BuildContext context) {
    final closeAction = close;
    return _SheetInsets(
      respectBottomSafeArea: respectBottomSafeArea,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsetsDirectional.only(
              start: BullSpacing.page,
              end: BullSpacing.xs,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text(
                      title,
                      style: context.bullType.sheetTitle.copyWith(
                        color: context.bull.text,
                      ),
                    ),
                  ),
                ),
                SizedBox.square(
                  dimension: BullSizes.touchTarget,
                  child: IconButton(
                    tooltip:
                        closeAction?.tooltip ??
                        MaterialLocalizations.of(context).closeButtonTooltip,
                    onPressed:
                        closeAction?.onPressed ?? () => Navigator.pop(context),
                    icon: const BullGlyph(BullGlyphShape.close),
                  ),
                ),
              ],
            ),
          ),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: BullSpacing.page),
              child: body,
            ),
          ),
          if (footer case final action?)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: BullSpacing.page),
              child: action,
            ),
        ],
      ),
    );
  }
}

final class _SheetInsets extends StatelessWidget {
  final bool respectBottomSafeArea;
  final Widget child;

  const _SheetInsets({
    required this.respectBottomSafeArea,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    // Re-publish the other media data unchanged. The inset is already
    // accounted for by the outer layout, so descendants need not rebuild
    // for each intermediate keyboard height.
    final media = MediaQuery.of(context);
    final safeArea = respectBottomSafeArea ? media.padding.bottom : 0.0;
    return Padding(
      padding: EdgeInsets.only(
        bottom: media.viewInsets.bottom + math.max(BullSpacing.lg, safeArea),
      ),
      child: MediaQuery(
        data: media.copyWith(viewInsets: media.viewInsets.copyWith(bottom: 0)),
        child: child,
      ),
    );
  }
}
