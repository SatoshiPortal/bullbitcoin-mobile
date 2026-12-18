import 'package:bull_ui/bull_ui.dart';

class ShortcutsSettingsPage extends StatelessWidget {
  final String title;
  final String loadingLabel;
  final String savingLabel;
  final String resetLabel;
  final bool saving;
  final Widget? editor;
  final VoidCallback onBack;
  final VoidCallback onReset;

  const ShortcutsSettingsPage({
    super.key,
    required this.title,
    required this.loadingLabel,
    required this.savingLabel,
    required this.resetLabel,
    required this.saving,
    required this.editor,
    required this.onBack,
    required this.onReset,
  });

  @override
  Widget build(BuildContext context) => BullScaffold(
    body: SafeArea(
      child: Column(
        children: [
          BullTopBar(title: title, onBack: onBack),
          Expanded(
            child: editor ?? Center(child: BullText(loadingLabel, style: null)),
          ),
          if (editor != null)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    height: 24,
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
        ],
      ),
    ),
  );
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
  Widget build(BuildContext context) => SingleChildScrollView(
    key: const ValueKey('shortcuts-list'),
    padding: const EdgeInsets.all(16),
    child: LayoutBuilder(
      builder: (context, constraints) {
        const spacing = 8.0;
        final cell =
            (constraints.maxWidth - spacing * primarySlots) /
            (primarySlots + 1);
        final primaryTiles = primary(context, cell);
        Widget sized(Widget child) => SizedBox(width: cell, child: child);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            BullText(hint, style: null),
            const SizedBox(height: 16),
            Semantics(header: true, child: BullText(primaryTitle, style: null)),
            const SizedBox(height: 8),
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
              const SizedBox(height: 8),
              BullText(text, style: null),
            ],
            Semantics(
              key: const ValueKey('shortcuts-divider'),
              container: true,
              header: true,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(height: 1, color: context.bull.border),
                    const SizedBox(height: 12),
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
