import 'package:bull_ui/src/chrome/bull_scaffold.dart';
import 'package:bull_ui/src/chrome/bull_top_bar.dart';
import 'package:bull_ui/src/layout/gap.dart';
import 'package:bull_ui/src/theme/bull_theme.dart';
import 'package:bull_ui/src/theme/bull_tokens.dart';
import 'package:material_ui/material_ui.dart';

/// Canonical page shell shared across screens: optional [BullTopBar],
/// optional progress strip, padded content area (scrollable or caller-owned),
/// and a consistent bottom action region with keyboard and safe-area handling.
///
/// Composes [BullScaffold] and [BullTopBar] so every screen shares one
/// background token, horizontal page gutter ([BullSpacing.page]) and pinned
/// footer rhythm.
class BullPageShell extends StatelessWidget {
  const BullPageShell({
    super.key,
    this.title,
    this.titleWidget,
    this.onBack,
    this.onAction,
    this.actionIcon,
    this.actionBadge = false,
    this.actionTooltip,
    this.trailing,
    this.topBar,
    this.progress,
    required this.body,
    this.scrollable = true,
    this.applyHorizontalPadding = true,
    this.bodyPadding,
    this.scrollController,
    this.footer,
    this.footerActions,
    this.showFooterDivider = false,
    this.hideFooterWhenKeyboardVisible = false,
    this.background,
    this.backgroundColor,
    this.resizeToAvoidBottomInset = true,
  }) : assert(
         footer == null || footerActions == null,
         'Pass either footer or footerActions, not both',
       ),
       assert(
         topBar == null ||
             (title == null &&
                 titleWidget == null &&
                 onBack == null &&
                 onAction == null &&
                 trailing == null),
         'Pass either a custom topBar or BullTopBar parameters, not both',
       );

  /// Centered title text for the default [BullTopBar].
  final String? title;

  /// Replaces [title] in the default [BullTopBar].
  final Widget? titleWidget;

  /// Back callback for the default [BullTopBar].
  final VoidCallback? onBack;

  /// Trailing icon action callback for the default [BullTopBar].
  final VoidCallback? onAction;

  /// Custom trailing icon for [BullTopBar].
  final IconData? actionIcon;

  /// Red badge indicator on the trailing action.
  final bool actionBadge;

  /// Accessible tooltip for [actionIcon].
  final String? actionTooltip;

  /// Custom trailing widget for [BullTopBar] (e.g. a Skip action).
  final Widget? trailing;

  /// Replaces the default [BullTopBar] entirely when a custom bar is required.
  final PreferredSizeWidget? topBar;

  /// Optional progress widget rendered directly under the top bar (e.g. a
  /// linear progress indicator or step bar).
  final Widget? progress;

  /// Main screen content.
  ///
  /// When [scrollable] is true (default), [BullPageShell] wraps [body] in a
  /// [SingleChildScrollView]. When false, the caller owns scrolling (e.g. a
  /// [ListView] or [CustomScrollView]) so nested scroll views are avoided.
  final Widget body;

  /// Whether [BullPageShell] owns vertical scrolling of [body].
  final bool scrollable;

  /// Applies [BullSpacing.page] horizontal padding to [body] when [bodyPadding]
  /// is not provided.
  final bool applyHorizontalPadding;

  /// Explicit padding around [body]. Overrides [applyHorizontalPadding].
  final EdgeInsetsGeometry? bodyPadding;

  /// Optional scroll controller used when [scrollable] is true.
  final ScrollController? scrollController;

  /// Custom widget pinned to the bottom of the screen.
  final Widget? footer;

  /// Convenience list of actions stacked vertically in the pinned bottom area
  /// with [BullSpacing.xs] spacing.
  final List<Widget>? footerActions;

  /// Draws a hairline [BullTheme.outlineVariant] divider above the footer.
  final bool showFooterDivider;

  /// Hides the pinned footer while the soft keyboard is open so short
  /// viewports keep the focused input visible.
  final bool hideFooterWhenKeyboardVisible;

  /// Optional full-bleed background painted behind the entire scaffold body
  /// (for example [BullPatternBackground]).
  final Widget? background;

  /// Scaffold background colour. Defaults to [BullTheme.background].
  final Color? backgroundColor;

  /// Forwarded to [BullScaffold.resizeToAvoidBottomInset].
  final bool resizeToAvoidBottomInset;

  bool get _hasDefaultTopBar =>
      title != null ||
      titleWidget != null ||
      onBack != null ||
      onAction != null ||
      trailing != null;

  bool get _hasTopBar => topBar != null || _hasDefaultTopBar;

  bool get _hasFooter =>
      footer != null || (footerActions != null && footerActions!.isNotEmpty);

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
    final showFooter =
        _hasFooter && !(hideFooterWhenKeyboardVisible && keyboardOpen);

    final PreferredSizeWidget? resolvedAppBar =
        topBar ??
        (_hasDefaultTopBar
            ? AppBar(
                toolbarHeight: BullSizes.topBar,
                automaticallyImplyLeading: false,
                forceMaterialTransparency: true,
                flexibleSpace: BullTopBar(
                  title: title ?? '',
                  titleWidget: titleWidget,
                  onBack: onBack,
                  onAction: onAction,
                  actionIcon: actionIcon,
                  actionBadge: actionBadge,
                  actionTooltip: actionTooltip,
                  trailing: trailing,
                ),
              )
            : null);

    final effectiveBodyPadding =
        bodyPadding ??
        (applyHorizontalPadding
            ? const EdgeInsetsDirectional.symmetric(
                horizontal: BullSpacing.page,
                vertical: BullSpacing.xs,
              )
            : EdgeInsets.zero);

    Widget content = body;
    if (scrollable) {
      content = SingleChildScrollView(
        controller: scrollController,
        padding: effectiveBodyPadding,
        child: content,
      );
    } else if (effectiveBodyPadding != EdgeInsets.zero) {
      content = Padding(padding: effectiveBodyPadding, child: content);
    }

    Widget column = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ?progress,
        Expanded(
          child: SafeArea(
            top: !_hasTopBar,
            bottom: !showFooter,
            child: content,
          ),
        ),
        if (showFooter)
          _ShellFooter(
            showDivider: showFooterDivider,
            child:
                footer ??
                Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var i = 0; i < footerActions!.length; i++) ...[
                      if (i > 0) const Gap(BullSpacing.xs),
                      footerActions![i],
                    ],
                  ],
                ),
          ),
      ],
    );

    if (background case final bg?) {
      column = Stack(fit: StackFit.expand, children: [bg, column]);
    }

    return BullScaffold(
      backgroundColor: backgroundColor ?? colors.background,
      appBar: resolvedAppBar,
      resizeToAvoidBottomInset: resizeToAvoidBottomInset,
      body: column,
    );
  }
}

class _ShellFooter extends StatelessWidget {
  const _ShellFooter({required this.showDivider, required this.child});

  final bool showDivider;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    return DecoratedBox(
      decoration: showDivider
          ? BoxDecoration(
              border: Border(
                top: BorderSide(
                  color: colors.outlineVariant,
                  width: BullSizes.borderHairline,
                ),
              ),
            )
          : const BoxDecoration(),
      child: SafeArea(
        top: false,
        minimum: const EdgeInsets.only(bottom: BullSpacing.md),
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(
            BullSpacing.page,
            BullSpacing.sm,
            BullSpacing.page,
            0,
          ),
          child: child,
        ),
      ),
    );
  }
}
