import 'dart:async';

import 'package:bull_ui/pages.dart';
import 'package:bull_ui/bull_ui.dart';

import '../public/quick_actions.dart';
import 'quick_action_presentation.dart';

class QuickActionsCustomizationView extends StatefulWidget {
  const QuickActionsCustomizationView({super.key, required this.cubit});

  final QuickActionsCubit cubit;

  @override
  State<QuickActionsCustomizationView> createState() =>
      _QuickActionsCustomizationViewState();
}

class _QuickActionsCustomizationViewState
    extends State<QuickActionsCustomizationView> {
  QuickActionSelection? get draft => widget.cubit.state.draft;
  bool get saving => widget.cubit.state.saving;
  late StreamSubscription<QuickActionsState> _subscription;
  int undoVersion = 0;

  @override
  void initState() {
    super.initState();
    _subscription = widget.cubit.stream.listen((_) {
      if (mounted) setState(() {});
    });
    widget.cubit.load();
  }

  @override
  void didUpdateWidget(QuickActionsCustomizationView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.cubit != widget.cubit) {
      _subscription.cancel();
      _subscription = widget.cubit.stream.listen((_) {
        if (mounted) setState(() {});
      });
      widget.cubit.load();
    }
  }

  @override
  void dispose() {
    _subscription.cancel();
    super.dispose();
  }

  /// The cubit holds the optimistic draft and restores it when a write fails.
  Future<bool> _write(QuickActionSelection? preference) async {
    final previous = draft;
    if (previous == null || saving) return false;
    final feedback = Overlay.of(context, rootOverlay: true);
    final failureMessage = QuickActionsLocalizations.of(context).saveFailed;
    undoVersion++;
    BullSnackBar.dismiss();
    final result = preference == null
        ? await widget.cubit.reset()
        : await widget.cubit.save(preference);
    switch (result) {
      case Ok():
        return true;
      case Err():
        BullSnackBar.showOnOverlay(feedback, message: failureMessage);
        return false;
    }
  }

  Future<void> _apply(QuickActionSelection next) async {
    if (saving || identical(next, draft)) return;
    await _write(next);
  }

  Future<void> _restoreDefaults() async {
    if (draft == null || saving) return;
    final cubit = widget.cubit;
    final previous = cubit.state.selection;
    final feedback = Overlay.of(context, rootOverlay: true);
    final l10n = QuickActionsLocalizations.of(context);
    final restored = await _write(null);
    if (restored == false || feedback.mounted == false) return;
    final version = undoVersion;
    final revision = cubit.state.revision;
    BullSnackBar.showOnOverlay(
      feedback,
      message: l10n.defaultsRestored,
      actionLabel: l10n.undo,
      onAction: () async {
        if (version != undoVersion ||
            saving ||
            revision != cubit.state.revision) {
          return;
        }
        if (mounted) {
          await _write(previous);
        } else {
          final result = previous == null
              ? await cubit.reset()
              : await cubit.save(previous);
          if (result is Err<void, QuickActionsFailure>) {
            BullSnackBar.showOnOverlay(feedback, message: l10n.saveFailed);
          }
        }
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = QuickActionsLocalizations.of(context);
    final current = draft;
    return QuickActionsSettingsPage(
      title: l10n.title,
      loadingLabel: l10n.loading,
      savingLabel: l10n.saving,
      resetLabel: l10n.reset,
      saving: saving,
      editor: current == null ? null : _editor(context, current),
      onBack: () => Navigator.pop(context),
      onReset: _restoreDefaults,
    );
  }

  /// The editable grid is the preview: the same tiles as Home and More.
  Widget _editor(BuildContext context, QuickActionSelection current) {
    final l10n = QuickActionsLocalizations.of(context);
    final editor = QuickActionsEditorLayout(
      selection: current,
      available: widget.cubit.state.available,
      moreOrder: widget.cubit.state.surface.moreOrder,
    );
    return QuickActionsEditor(
      hint: _dragHint(l10n),
      primaryTitle: _onScreen(l10n),
      moreTitle: l10n.inMore,
      emptyHint: editor.home.isEmpty ? l10n.emptyHint : null,
      primarySlots: QuickActionsLayout.maximumHomeActions,
      primary: (context, cell) => [
        for (var slot = 0; slot < QuickActionsLayout.maximumHomeActions; slot++)
          slot < editor.home.length
              ? _tile(context, editor, editor.home[slot], cell)
              : const QuickActionsEditorEmptySlot(),
        _moreTile(context, editor),
      ],
      more: (context, cell) => [
        for (final action in editor.more) _tile(context, editor, action, cell),
      ],
      primaryZone: (child) => _zone(editor, onHome: true, child: child),
      moreZone: (child) => _zone(editor, onHome: false, child: child),
    );
  }

  bool get _onExchange =>
      widget.cubit.state.surface == QuickActionsSurface.exchange;

  /// The screen the row sits on, named as the user knows it.
  String _onScreen(QuickActionsLocalizations l10n) =>
      _onExchange ? l10n.onExchange : l10n.onHome;

  String _moveToScreen(QuickActionsLocalizations l10n) =>
      _onExchange ? l10n.moveToExchange : l10n.moveToHome;

  String _dragHint(QuickActionsLocalizations l10n) =>
      _onExchange ? l10n.dragHintExchange : l10n.dragHint;

  /// Dropping on a zone outside any tile appends to that zone.
  Widget _zone(
    QuickActionsEditorLayout editor, {
    required bool onHome,
    required Widget child,
  }) => QuickActionsDropZone<QuickAction>(
    enabled: !saving,
    onDrop: (action) => _apply(editor.dropAtEnd(action, onHome: onHome)),
    child: child,
  );

  Widget _tile(
    BuildContext context,
    QuickActionsEditorLayout editor,
    QuickAction action,
    double width,
  ) {
    final l10n = QuickActionsLocalizations.of(context);
    final items = editor.items;
    final index = items.indexOf(action);
    final onHome = editor.home.contains(action);
    return QuickActionsEditorTile<QuickAction>(
      action: action,
      id: action.id,
      label: action.label(l10n),
      fullLabel: action.fullLabel(l10n),
      icon: action.icon,
      enabled: !saving,
      width: width,
      onDrop: (source) => _apply(editor.dropOn(source, action)),
      actions: {
        if (index > 0) l10n.moveUp: () => _apply(editor.move(index, index - 1)),
        if (index < items.length - 1)
          l10n.moveDown: () => _apply(editor.move(index, index + 1)),
        if (!onHome)
          _moveToScreen(l10n): () => _apply(editor.moveToHome(action)),
        if (onHome) l10n.moveToMore: () => _apply(editor.moveToMore(action)),
      },
    );
  }

  /// Home's fixed More cell: never draggable; a drop on it moves to More.
  Widget _moreTile(BuildContext context, QuickActionsEditorLayout editor) {
    final l10n = QuickActionsLocalizations.of(context);
    return QuickActionsEditorMoreTile<QuickAction>(
      label: l10n.more,
      enabled: !saving,
      onDrop: (action) => _apply(editor.moveToMore(action)),
    );
  }
}
