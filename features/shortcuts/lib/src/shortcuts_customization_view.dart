import 'package:bull_ui/bull_ui.dart';

import 'dart:async';

import 'package:shortcuts_pages/shortcuts_pages.dart'
    show
        ShortcutsDropZone,
        ShortcutsEditor,
        ShortcutsEditorEmptySlot,
        ShortcutsEditorMoreTile,
        ShortcutsEditorTile,
        ShortcutsSettingsPage;
import 'package:material_ui/material_ui.dart'
    show
        BorderRadiusGeometry,
        BorderStyle,
        Canvas,
        Clip,
        MaterialLocalizations,
        ModalBottomSheetRoute,
        Page,
        Rect,
        Route,
        RoundedRectangleBorder,
        ShapeBorder;

import '../public/shortcuts.dart';
import 'shortcut_presentation.dart';

/// Presents the shortcuts customization editor as a modal bottom sheet.
abstract final class ShortcutsCustomizationSheet {
  static Future<void> show(
    BuildContext context, {
    required ShortcutsCubit cubit,
  }) => ShortcutsSettingsPage.show<void>(
    context: context,
    child: ShortcutsCustomizationView(cubit: cubit),
  );
}

/// GoRouter [Page] presenting [ShortcutsCustomizationView] as a modal bottom
/// sheet matching [BullBottomSheet.show] chrome.
final class ShortcutsCustomizationSheetPage extends Page<void> {
  final ShortcutsCubit cubit;

  const ShortcutsCustomizationSheetPage({
    super.key,
    super.name,
    required this.cubit,
  });

  @override
  Route<void> createRoute(BuildContext context) {
    final colors = context.bull;
    final localizations = MaterialLocalizations.of(context);
    final shape = _SheetBorder(
      radius: context.bullShapes.sheet,
      edge: colors.sheetEdge,
    );
    return ModalBottomSheetRoute<void>(
      settings: this,
      isScrollControlled: true,
      useSafeArea: true,
      isDismissible: true,
      enableDrag: true,
      barrierLabel: localizations.scrimLabel,
      barrierOnTapHint: localizations.scrimOnTapHint(
        localizations.bottomSheetLabel,
      ),
      backgroundColor: colors.sheetBackground,
      modalBarrierColor: colors.sheetScrim,
      constraints: const BoxConstraints(minWidth: double.infinity),
      elevation: 0,
      clipBehavior: Clip.antiAlias,
      shape: shape,
      builder: (_) => Padding(
        padding: EdgeInsets.only(top: shape.side.width),
        child: BullBottomSheet(child: ShortcutsCustomizationView(cubit: cubit)),
      ),
    );
  }
}

final class _SheetBorder extends RoundedRectangleBorder {
  _SheetBorder({required double radius, required Color edge})
    : super(
        borderRadius: BorderRadius.vertical(top: Radius.circular(radius)),
        side: edge.a == 0 ? BorderSide.none : BorderSide(color: edge),
      );

  const _SheetBorder._({required super.borderRadius, required super.side});

  @override
  _SheetBorder copyWith({
    BorderSide? side,
    BorderRadiusGeometry? borderRadius,
  }) => _SheetBorder._(
    borderRadius: borderRadius ?? this.borderRadius,
    side: side ?? this.side,
  );

  @override
  ShapeBorder scale(double t) =>
      copyWith(side: side.scale(t), borderRadius: borderRadius * t);

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {
    if (side.style == BorderStyle.none) return;
    canvas.save();
    canvas.clipRect(rect);
    super.paint(
      canvas,
      Rect.fromLTRB(rect.left, rect.top, rect.right, rect.bottom + side.width),
      textDirection: textDirection,
    );
    canvas.restore();
  }
}

class ShortcutsCustomizationView extends StatefulWidget {
  const ShortcutsCustomizationView({super.key, required this.cubit});

  final ShortcutsCubit cubit;

  @override
  State<ShortcutsCustomizationView> createState() =>
      _ShortcutsCustomizationViewState();
}

class _ShortcutsCustomizationViewState
    extends State<ShortcutsCustomizationView> {
  ShortcutSelection? get draft => widget.cubit.state.draft;
  bool get saving => widget.cubit.state.saving;
  late StreamSubscription<ShortcutsState> _subscription;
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
  void didUpdateWidget(ShortcutsCustomizationView oldWidget) {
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
  Future<bool> _write(ShortcutSelection? preference) async {
    final previous = draft;
    if (previous == null || saving) return false;
    final feedback = Overlay.of(context, rootOverlay: true);
    final failureMessage = ShortcutsLocalizations.of(context).saveFailed;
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

  Future<void> _apply(ShortcutSelection next) async {
    if (saving || identical(next, draft)) return;
    await _write(next);
  }

  Future<void> _restoreDefaults() async {
    if (draft == null || saving) return;
    final cubit = widget.cubit;
    final previous = cubit.state.selection;
    final feedback = Overlay.of(context, rootOverlay: true);
    final l10n = ShortcutsLocalizations.of(context);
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
          if (result is Err<void, ShortcutsFailure>) {
            BullSnackBar.showOnOverlay(feedback, message: l10n.saveFailed);
          }
        }
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = ShortcutsLocalizations.of(context);
    final current = draft;
    return ShortcutsSettingsPage(
      title: l10n.title,
      loadingLabel: l10n.loading,
      savingLabel: l10n.saving,
      resetLabel: l10n.reset,
      closeLabel: l10n.close,
      saving: saving,
      editor: current == null ? null : _editor(context, current),
      onClose: () => Navigator.pop(context),
      onReset: _restoreDefaults,
    );
  }

  /// The editable grid is the preview: the same tiles as Home and More.
  Widget _editor(BuildContext context, ShortcutSelection current) {
    final l10n = ShortcutsLocalizations.of(context);
    final editor = ShortcutsEditorLayout(
      selection: current,
      available: widget.cubit.state.available,
      moreOrder: widget.cubit.state.surface.moreOrder,
    );
    return ShortcutsEditor(
      hint: _dragHint(l10n),
      primaryTitle: _onScreen(l10n),
      moreTitle: l10n.inMore,
      emptyHint: editor.home.isEmpty ? l10n.emptyHint : null,
      primarySlots: ShortcutsLayout.maximumHomeActions,
      primary: (context, cell) => [
        for (var slot = 0; slot < ShortcutsLayout.maximumHomeActions; slot++)
          slot < editor.home.length
              ? _tile(context, editor, editor.home[slot], cell)
              : const ShortcutsEditorEmptySlot(),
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
      widget.cubit.state.surface == ShortcutsSurface.exchange;

  /// The screen the row sits on, named as the user knows it.
  String _onScreen(ShortcutsLocalizations l10n) =>
      _onExchange ? l10n.onExchange : l10n.onHome;

  String _moveToScreen(ShortcutsLocalizations l10n) =>
      _onExchange ? l10n.moveToExchange : l10n.moveToHome;

  String _dragHint(ShortcutsLocalizations l10n) =>
      _onExchange ? l10n.dragHintExchange : l10n.dragHint;

  /// Dropping on a zone outside any tile appends to that zone.
  Widget _zone(
    ShortcutsEditorLayout editor, {
    required bool onHome,
    required Widget child,
  }) => ShortcutsDropZone<Shortcut>(
    enabled: !saving,
    onDrop: (action) => _apply(editor.dropAtEnd(action, onHome: onHome)),
    child: child,
  );

  Widget _tile(
    BuildContext context,
    ShortcutsEditorLayout editor,
    Shortcut action,
    double width,
  ) {
    final l10n = ShortcutsLocalizations.of(context);
    final items = editor.items;
    final index = items.indexOf(action);
    final onHome = editor.home.contains(action);
    return ShortcutsEditorTile<Shortcut>(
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
  Widget _moreTile(BuildContext context, ShortcutsEditorLayout editor) {
    final l10n = ShortcutsLocalizations.of(context);
    return ShortcutsEditorMoreTile<Shortcut>(
      label: l10n.more,
      enabled: !saving,
      onDrop: (action) => _apply(editor.moveToMore(action)),
    );
  }
}
