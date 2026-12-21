import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart'
    show
        Clip,
        Material,
        MaterialLocalizations,
        ModalRoute,
        PopupRoute,
        RoundedRectangleBorder;

class ShortcutsSettingsPage extends StatelessWidget {
  final String title;
  final String loadingLabel;
  final String savingLabel;
  final String resetLabel;
  final String? closeLabel;
  final bool saving;
  final Widget? editor;
  final VoidCallback onClose;
  final VoidCallback onReset;

  const ShortcutsSettingsPage({
    super.key,
    required this.title,
    required this.loadingLabel,
    required this.savingLabel,
    required this.resetLabel,
    this.closeLabel,
    required this.saving,
    required this.editor,
    required this.onClose,
    required this.onReset,
  });

  static Future<T?> show<T>({
    required BuildContext context,
    required Widget child,
  }) => BullBottomSheet.show<T>(context: context, child: child);

  @override
  Widget build(BuildContext context) {
    final content = editor;
    final sheetContent = BullSheetContent(
      title: title,
      namesRoute: true,
      close: BullSheetCloseAction(
        tooltip:
            closeLabel ?? MaterialLocalizations.of(context).closeButtonTooltip,
        onPressed: onClose,
      ),
      body:
          content ??
          Padding(
            padding: const EdgeInsets.symmetric(vertical: BullSpacing.lg),
            child: Center(child: BullText(loadingLabel, style: null)),
          ),
      footer: content == null
          ? null
          : Padding(
              padding: const EdgeInsets.only(top: BullSpacing.sm),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    height: BullSpacing.lg,
                    child: saving
                        ? Semantics(
                            liveRegion: true,
                            child: BullText(savingLabel, style: null),
                          )
                        : const SizedBox.shrink(),
                  ),
                  BullButton.secondary(
                    label: resetLabel,
                    onPressed: saving ? null : onReset,
                  ),
                ],
              ),
            ),
    );
    if (ModalRoute.of(context) is PopupRoute) {
      final maxHeight = MediaQuery.sizeOf(context).height * 0.85;
      return ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: sheetContent,
      );
    }
    final colors = context.bull;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(context.bullShapes.sheet),
      ),
      side: colors.sheetEdge.a == 0
          ? BorderSide.none
          : BorderSide(color: colors.sheetEdge),
    );
    return BullScaffold(
      backgroundColor: colors.sheetScrim,
      body: SafeArea(
        bottom: false,
        child: Align(
          alignment: Alignment.bottomCenter,
          child: Material(
            color: colors.sheetBackground,
            clipBehavior: Clip.antiAlias,
            shape: shape,
            child: Padding(
              padding: EdgeInsets.only(top: shape.side.width),
              child: BullBottomSheet(child: sheetContent),
            ),
          ),
        ),
      ),
    );
  }
}

class ShortcutsEditor extends StatelessWidget {
  final String hint;
  final String primaryTitle;
  final String moreTitle;
  final String? emptyHint;
  final int primarySlots;
  final List<Widget> Function(BuildContext, double) primary;
  final List<Widget> Function(BuildContext, double) more;
  final Widget Function(Widget) primaryZone;
  final Widget Function(Widget) moreZone;

  const ShortcutsEditor({
    super.key,
    required this.hint,
    required this.primaryTitle,
    required this.moreTitle,
    this.emptyHint,
    required this.primarySlots,
    required this.primary,
    required this.more,
    required this.primaryZone,
    required this.moreZone,
  });

  @override
  Widget build(BuildContext context) => Padding(
    key: const ValueKey('shortcuts-list'),
    padding: const EdgeInsets.symmetric(vertical: BullSpacing.xs),
    child: LayoutBuilder(
      builder: (context, constraints) {
        const spacing = BullSpacing.xs;
        final cell =
            (constraints.maxWidth - spacing * primarySlots) /
            (primarySlots + 1);
        final primaryTiles = primary(context, cell);
        Widget sized(Widget child) => SizedBox(width: cell, child: child);
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            BullText(hint, style: null),
            const SizedBox(height: BullSpacing.md),
            Semantics(header: true, child: BullText(primaryTitle, style: null)),
            const SizedBox(height: BullSpacing.xs),
            primaryZone(
              Row(
                children: [
                  for (final (i, tile) in primaryTiles.indexed) ...[
                    if (i > 0) const SizedBox(width: spacing),
                    sized(tile),
                  ],
                ],
              ),
            ),
            if (emptyHint case final text?) ...[
              const SizedBox(height: BullSpacing.xs),
              BullText(text, style: null),
            ],
            Semantics(
              key: const ValueKey('shortcuts-divider'),
              container: true,
              header: true,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: BullSpacing.sm),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(
                      height: BullSizes.borderHairline,
                      color: context.bull.border,
                    ),
                    const SizedBox(height: BullSpacing.sm),
                    BullText(moreTitle, style: null),
                  ],
                ),
              ),
            ),
            moreZone(
              ConstrainedBox(
                constraints: const BoxConstraints(
                  minHeight: BullShortcut.height,
                ),
                child: Wrap(
                  spacing: spacing,
                  runSpacing: spacing,
                  children: [
                    for (final tile in more(context, cell)) sized(tile),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    ),
  );
}

/// Inert face used while arranging actions rather than running them.
class ShortcutsEditorFace extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool outlined;

  const ShortcutsEditorFace({
    super.key,
    required this.label,
    required this.icon,
    this.outlined = false,
  });

  @override
  Widget build(BuildContext context) => AbsorbPointer(
    child: BullShortcut(
      label: label,
      icon: icon,
      outlined: outlined,
      onPressed: () {},
    ),
  );
}

class ShortcutsDropZone<T extends Object> extends StatelessWidget {
  final Widget child;
  final bool enabled;
  final ValueChanged<T> onDrop;

  const ShortcutsDropZone({
    super.key,
    required this.child,
    required this.enabled,
    required this.onDrop,
  });

  @override
  Widget build(BuildContext context) => DragTarget<T>(
    onWillAcceptWithDetails: (_) => enabled,
    onAcceptWithDetails: (details) => onDrop(details.data),
    builder: (_, _, _) => child,
  );
}

class ShortcutsEditorTile<T extends Object> extends StatelessWidget {
  final T action;
  final String id;
  final String label;
  final String fullLabel;
  final IconData icon;
  final double width;
  final bool enabled;
  final Map<String, VoidCallback> actions;
  final ValueChanged<T> onDrop;

  const ShortcutsEditorTile({
    super.key,
    required this.action,
    required this.id,
    required this.label,
    required this.fullLabel,
    required this.icon,
    required this.width,
    required this.enabled,
    required this.actions,
    required this.onDrop,
  });

  @override
  Widget build(BuildContext context) {
    final face = ShortcutsEditorFace(label: label, icon: icon);
    return Semantics(
      key: ValueKey(id),
      container: true,
      label: fullLabel,
      customSemanticsActions: {
        if (enabled)
          for (final item in actions.entries)
            CustomSemanticsAction(label: item.key): item.value,
      },
      child: ExcludeSemantics(
        child: DragTarget<T>(
          onWillAcceptWithDetails: (_) => enabled,
          onAcceptWithDetails: (details) => onDrop(details.data),
          builder: (context, candidates, _) => LongPressDraggable<T>(
            key: ValueKey('shortcut-tile-$id'),
            data: action,
            maxSimultaneousDrags: enabled ? 1 : 0,
            feedback: ShortcutsEditorFeedback(
              key: const ValueKey('shortcut-drag-feedback'),
              width: width,
              child: _highlighted(context, face),
            ),
            childWhenDragging: Opacity(opacity: 0.3, child: face),
            child: candidates.any((candidate) => candidate != action)
                ? _highlighted(context, face)
                : face,
          ),
        ),
      ),
    );
  }
}

class ShortcutsEditorMoreTile<T extends Object> extends StatelessWidget {
  final String label;
  final bool enabled;
  final ValueChanged<T> onDrop;

  const ShortcutsEditorMoreTile({
    super.key,
    required this.label,
    required this.enabled,
    required this.onDrop,
  });

  @override
  Widget build(BuildContext context) {
    final face = ShortcutsEditorFace(
      label: label,
      icon: BullIcons.moreHoriz,
      outlined: true,
    );
    return Semantics(
      key: const ValueKey('shortcuts-more-tile'),
      container: true,
      label: label,
      child: ExcludeSemantics(
        child: DragTarget<T>(
          onWillAcceptWithDetails: (_) => enabled,
          onAcceptWithDetails: (details) => onDrop(details.data),
          builder: (context, candidates, _) =>
              candidates.isEmpty ? face : _highlighted(context, face),
        ),
      ),
    );
  }
}

Widget _highlighted(BuildContext context, Widget child) => Container(
  foregroundDecoration: BoxDecoration(
    border: Border.all(color: context.bull.primary, width: 2),
    borderRadius: BorderRadius.circular(context.bullShapes.button),
  ),
  child: child,
);

class ShortcutsEditorEmptySlot extends StatelessWidget {
  const ShortcutsEditorEmptySlot({super.key});

  @override
  Widget build(BuildContext context) => Container(
    height: BullShortcut.height,
    decoration: BoxDecoration(
      border: Border.all(color: context.bull.border),
      borderRadius: BorderRadius.circular(context.bullShapes.button),
    ),
  );
}

class ShortcutsEditorFeedback extends StatelessWidget {
  final double width;
  final Widget child;

  const ShortcutsEditorFeedback({
    super.key,
    required this.width,
    required this.child,
  });

  @override
  Widget build(BuildContext context) => SizedBox(width: width, child: child);
}
