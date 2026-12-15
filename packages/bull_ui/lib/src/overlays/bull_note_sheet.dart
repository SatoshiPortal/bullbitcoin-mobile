import 'package:material_ui/material_ui.dart';

import '../buttons/bull_action_stack.dart';
import '../inputs/bull_input_text.dart';
import '../theme/bull_tokens.dart';
import 'bull_bottom_sheet.dart';
import 'bull_sheet_content.dart';

/// Empty, single-line note editor. Open with [BullBottomSheet.show].
///
/// The keyboard's Done action and the footer both submit a nonblank note.
final class BullNoteSheet extends StatefulWidget {
  final String title;
  final String inputLabel;
  final String saveLabel;
  final ValueChanged<String> onSave;

  /// Visible placeholder. Defaults to the localized [inputLabel].
  final String? hintText;

  const BullNoteSheet({
    super.key,
    required this.title,
    required this.inputLabel,
    required this.saveLabel,
    required this.onSave,
    this.hintText,
  });

  @override
  State<BullNoteSheet> createState() => _BullNoteSheetState();
}

final class _BullNoteSheetState extends State<BullNoteSheet> {
  String _value = '';

  void _save(String value) {
    final note = value.trim();
    if (note.isNotEmpty) widget.onSave(note);
  }

  @override
  Widget build(BuildContext context) {
    return BullSheetContent(
      title: widget.title,
      body: Padding(
        padding: const EdgeInsets.symmetric(vertical: BullSpacing.sm),
        child: BullInputText(
          value: _value,
          onChanged: (value) => setState(() => _value = value),
          semanticLabel: widget.inputLabel,
          hint: widget.hintText ?? widget.inputLabel,
          maxLines: 1,
          onDone: _save,
        ),
      ),
      footer: BullActionStack(
        primary: BullStackAction(
          label: widget.saveLabel,
          onPressed: _value.trim().isEmpty ? null : () => _save(_value),
        ),
      ),
    );
  }
}
