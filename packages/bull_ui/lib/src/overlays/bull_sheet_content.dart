import 'dart:math' as math;

import 'package:bull_ui/src/theme/bull_glyph.dart';
import 'package:bull_ui/src/theme/bull_theme.dart';
import 'package:bull_ui/src/theme/bull_tokens.dart';
import 'package:bull_ui/src/theme/bull_typography.dart';
import 'package:material_ui/material_ui.dart';

import 'bull_bottom_sheet.dart' show BullRouteConsumedKeyboardInset;

/// Overrides the default close action of a [BullSheetContent].
final class BullSheetCloseAction {
  final String tooltip;
  final VoidCallback onPressed;

  const BullSheetCloseAction({required this.tooltip, required this.onPressed});
}

/// Content for a `BullBottomSheet.show` route: heading, scrolling body, and
/// optional pinned footer. Pass non-scrollable content to [body].
///
/// This widget applies any bottom IME inset not already consumed by the route
/// and removes it from the body and footer's [MediaQuery].
final class BullSheetContent extends StatelessWidget {
  final String title;
  final Widget body;
  final Widget? footer;

  /// Fixed separation above the pinned footer, outside the scrolling body.
  final double footerSpacing;

  /// Whether the title names the enclosing route for assistive technology.
  final bool namesRoute;

  /// Whether to grow the standard bottom gap to fit the system safe area.
  /// Disable only for sheets with an existing bottom layout.
  final bool respectBottomSafeArea;

  /// Defaults to the localized Close action, which pops the enclosing route.
  final BullSheetCloseAction? close;

  /// An action beside the close button, such as Edit.
  final Widget? headerAction;

  const BullSheetContent({
    super.key,
    required this.title,
    required this.body,
    this.footer,
    this.footerSpacing = 0,
    this.close,
    this.headerAction,
    this.namesRoute = false,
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
                    namesRoute: namesRoute,
                    child: Text(
                      title,
                      style: context.bullType.sheetTitle.copyWith(
                        color: context.bull.text,
                      ),
                    ),
                  ),
                ),
                if (headerAction case final action?) ...[
                  action,
                  const SizedBox(width: BullSpacing.xs),
                ],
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
              padding: EdgeInsets.fromLTRB(
                BullSpacing.page,
                footerSpacing,
                BullSpacing.page,
                0,
              ),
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
    // When the enclosing BullBottomSheet route already absorbs keyboard insets
    // (`avoidKeyboard: true`), avoid subscribing to MediaQuery.viewInsetsOf so
    // the sheet content never rebuilds during IME open/close frames.
    if (BullRouteConsumedKeyboardInset.of(context)) {
      final safeArea = respectBottomSafeArea
          ? MediaQuery.paddingOf(context).bottom
          : 0.0;
      return Padding(
        padding: EdgeInsets.only(bottom: math.max(BullSpacing.lg, safeArea)),
        child: child,
      );
    }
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
