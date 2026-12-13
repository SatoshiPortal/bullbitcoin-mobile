import 'package:bull_ui/src/chrome/bull_scaffold.dart';
import 'package:bull_ui/src/chrome/bull_top_bar.dart';
import 'package:bull_ui/src/layout/gap.dart';
import 'package:bull_ui/src/theme/bull_theme.dart';
import 'package:bull_ui/src/theme/bull_tokens.dart';
import 'package:bull_ui/src/theme/bull_typography.dart';
import 'package:flutter/rendering.dart' show RenderAbstractViewport;
import 'package:flutter/scheduler.dart' show SchedulerPhase;
import 'package:material_ui/material_ui.dart';

/// Canonical page shell shared across screens: optional [BullTopBar],
/// optional progress strip, padded content area (scrollable or caller-owned),
/// and a consistent bottom action region with keyboard and safe-area handling.
///
/// Composes [BullScaffold] and [BullTopBar] so every screen shares one
/// background token, horizontal page gutter ([BullSpacing.page]) and pinned
/// footer rhythm.
final class BullPageShell extends StatefulWidget {
  const BullPageShell({
    super.key,
    this.title,
    this.titleWidget,
    this.collapsingTitle,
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
       ),
       assert(
         collapsingTitle == null ||
             (scrollable &&
                 title == null &&
                 titleWidget == null &&
                 topBar == null),
         'collapsingTitle needs shell-owned scrolling and no other title or topBar',
       );

  /// Centered title text for the default [BullTopBar].
  final String? title;

  /// Replaces [title] in the default [BullTopBar].
  final Widget? titleWidget;

  /// A large heading in the scroll body. Once it has completely scrolled
  /// away, the same heading appears in the top bar instead.
  final String? collapsingTitle;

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

  /// When false, the page ignores the keyboard's bottom inset. Use for a
  /// passive page whose text fields live in a separate modal route.
  final bool resizeToAvoidBottomInset;

  @override
  State<BullPageShell> createState() => _BullPageShellState();
}

final class _BullPageShellState extends State<BullPageShell> {
  final _titleKey = GlobalKey();
  bool _titleCollapsed = false;
  bool _titleCheckScheduled = false;

  bool get _hasDefaultTopBar =>
      widget.title != null ||
      widget.titleWidget != null ||
      widget.collapsingTitle != null ||
      widget.onBack != null ||
      widget.onAction != null ||
      widget.trailing != null;

  void _scheduleTitleCheck() {
    if (_titleCheckScheduled) return;
    _titleCheckScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _titleCheckScheduled = false;
      _checkTitle();
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void _checkTitle() {
    if (!mounted) return;
    final context = _titleKey.currentContext;
    final render = context?.findRenderObject();
    if (context == null || render is! RenderBox || !render.hasSize) return;
    final viewport = RenderAbstractViewport.of(render);
    final titleEnd =
        viewport.getOffsetToReveal(render, 0).offset + render.size.height;
    final collapsed = Scrollable.of(context).position.pixels >= titleEnd;
    if (_titleCollapsed != collapsed) {
      setState(() => _titleCollapsed = collapsed);
    }
  }

  @override
  Widget build(BuildContext context) {
    final BullPageShell(
      :title,
      :titleWidget,
      :collapsingTitle,
      :onBack,
      :onAction,
      :actionIcon,
      :actionBadge,
      :actionTooltip,
      :trailing,
      :topBar,
      :progress,
      :body,
      :scrollable,
      :applyHorizontalPadding,
      :bodyPadding,
      :scrollController,
      :footer,
      :footerActions,
      :showFooterDivider,
      :hideFooterWhenKeyboardVisible,
      :background,
      :backgroundColor,
      :resizeToAvoidBottomInset,
    ) = widget;
    final colors = context.bull;
    final actions = footerActions ?? const <Widget>[];
    final hasFooter = footer != null || actions.isNotEmpty;
    final hasTopBar = topBar != null || _hasDefaultTopBar;
    final showFooter =
        hasFooter &&
        (!hideFooterWhenKeyboardVisible ||
            MediaQuery.viewInsetsOf(context).bottom == 0);

    final PreferredSizeWidget? resolvedAppBar =
        topBar ??
        (_hasDefaultTopBar
            ? AppBar(
                toolbarHeight: BullSizes.topBar,
                automaticallyImplyLeading: false,
                forceMaterialTransparency: true,
                flexibleSpace: BullTopBar(
                  title: collapsingTitle ?? title ?? '',
                  titleWidget: collapsingTitle != null && !_titleCollapsed
                      ? const SizedBox.shrink()
                      : titleWidget,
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
    if (collapsingTitle != null) {
      _scheduleTitleCheck();
      content = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizeChangedLayoutNotifier(
            key: _titleKey,
            child: ExcludeSemantics(
              excluding: _titleCollapsed,
              child: Semantics(
                header: true,
                child: Text(collapsingTitle, style: context.bullType.pageTitle),
              ),
            ),
          ),
          const Gap(BullSpacing.sm),
          body,
        ],
      );
    }
    if (scrollable) {
      content = SingleChildScrollView(
        controller: scrollController,
        padding: effectiveBodyPadding,
        child: content,
      );
      if (collapsingTitle != null) {
        content = NotificationListener<SizeChangedLayoutNotification>(
          onNotification: (_) {
            _scheduleTitleCheck();
            return false;
          },
          child: NotificationListener<ScrollMetricsNotification>(
            onNotification: (notification) {
              if (notification.depth == 0) _scheduleTitleCheck();
              return false;
            },
            child: NotificationListener<ScrollNotification>(
              onNotification: (notification) {
                if (notification.depth == 0) {
                  if (WidgetsBinding.instance.schedulerPhase ==
                      SchedulerPhase.persistentCallbacks) {
                    _scheduleTitleCheck();
                  } else {
                    _checkTitle();
                  }
                }
                return false;
              },
              child: content,
            ),
          ),
        );
      }
    } else if (effectiveBodyPadding != EdgeInsets.zero) {
      content = Padding(padding: effectiveBodyPadding, child: content);
    }

    Widget column = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ?progress,
        Expanded(
          child: SafeArea(top: !hasTopBar, bottom: !showFooter, child: content),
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
                    for (var i = 0; i < actions.length; i++) ...[
                      if (i > 0) const Gap(BullSpacing.xs),
                      actions[i],
                    ],
                  ],
                ),
          ),
      ],
    );

    if (background case final bg?) {
      column = Stack(fit: StackFit.expand, children: [bg, column]);
    }

    final scaffold = BullScaffold(
      backgroundColor: backgroundColor ?? colors.background,
      appBar: resolvedAppBar,
      resizeToAvoidBottomInset: resizeToAvoidBottomInset,
      body: column,
    );
    if (resizeToAvoidBottomInset) return scaffold;

    // Scaffold reads the whole MediaQuery, even when it doesn't resize.
    // Keep the inset out of this page without masking other viewport changes
    // or affecting the Navigator's sibling modal routes.
    return Builder(
      builder: (context) {
        final media = MediaQuery.of(context);
        return MediaQuery(
          data: media.copyWith(
            viewInsets: media.viewInsets.copyWith(bottom: 0),
          ),
          child: scaffold,
        );
      },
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
