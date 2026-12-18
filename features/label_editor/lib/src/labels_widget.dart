import 'package:bull_ui/bull_ui.dart' show BullLabelChip, BullSnackBar;
import 'package:labels/labels.dart';
import 'package:material_ui/material_ui.dart';

import 'label_editor_l10n.dart';
import 'presentation/label_system_l10n.dart';

class LabelsWidget extends StatefulWidget {
  const LabelsWidget({
    super.key,
    required this.labels,
    this.onDelete,
    this.maxCharacters,
    this.textStyle,
    this.plain = false,
  }) : assert(!plain || onDelete == null);

  final List<Label> labels;
  final Future<void> Function(Label)? onDelete;

  /// Text style of each chip's label; the chip's own default when null.
  final TextStyle? textStyle;
  final bool plain;

  /// Shortens each label to this many characters, with an ellipsis.
  final int? maxCharacters;

  String _shown(String label) {
    final max = maxCharacters;
    if (max == null || label.characters.length <= max) return label;
    return '${label.characters.take(max)}…';
  }

  @override
  State<LabelsWidget> createState() => _LabelsWidgetState();
}

class _LabelsWidgetState extends State<LabelsWidget> {
  final Set<Label> _deletingLabels = {};

  Future<void> _deleteLabel(Label label) async {
    final onDelete = widget.onDelete;
    if (onDelete == null || _deletingLabels.contains(label)) return;

    setState(() {
      _deletingLabels.add(label);
    });

    try {
      await onDelete(label);
    } catch (_) {
      if (mounted) {
        BullSnackBar.show(
          context,
          message: context.labelLoc.labelDeleteFailed(label.label),
        );
      }
    } finally {
      if (mounted) setState(() => _deletingLabels.remove(label));
    }
  }

  /// The label as users read it: a system label's translated name, else
  /// the stored text.
  static String _displayName(BuildContext context, Label label) =>
      LabelSystem.displayedAs(label.label)?.toTranslatedLabel(context) ??
      label.label;

  @override
  Widget build(BuildContext context) {
    if (widget.labels.isEmpty) return const SizedBox.shrink();
    if (widget.plain) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final label in widget.labels.toSet())
            Text(
              _displayName(context, label),
              style: widget.textStyle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
        ],
      );
    }

    final removeTooltip = MaterialLocalizations.of(context).deleteButtonTooltip;
    final canDelete = widget.onDelete != null;
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (final label in widget.labels.toSet())
          BullLabelChip(
            label: widget._shown(_displayName(context, label)),
            tooltip: _displayName(context, label),
            // System labels are never deletable; a delete in flight ignores
            // further taps (see [_deleteLabel]).
            onRemove: canDelete && !LabelSystem.isSystemLabel(label.label)
                ? () => _deleteLabel(label)
                : null,
            removeTooltip: removeTooltip,
            isRemoving: _deletingLabels.contains(label),
            textStyle: widget.textStyle,
          ),
      ],
    );
  }
}
