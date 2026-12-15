import 'package:material_ui/material_ui.dart';

import '../buttons/bull_action_stack.dart';
import '../inputs/bull_input_text.dart';
import '../theme/bull_tokens.dart';
import 'bull_bottom_sheet.dart';
import 'bull_sheet_content.dart';

/// Empty note editor for adding a note. Open with [BullBottomSheet.show].
final class BullNoteSheet extends StatefulWidget {
  final String title;
  final String inputLabel;
  final String saveLabel;
  final ValueChanged<String> onSave;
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

  @override
  Widget build(BuildContext context) {
    final trimmed = _value.trim();
    return BullSheetContent(
      title: widget.title,
      body: Padding(
        padding: const EdgeInsets.symmetric(vertical: BullSpacing.sm),
        child: BullInputText(
          value: _value,
          onChanged: (value) => setState(() => _value = value),
          semanticLabel: widget.inputLabel,
          hint: widget.hintText,
          minLines: 3,
          maxLines: 5,
        ),
      ),
      footer: BullActionStack(
        primary: BullStackAction(
          label: widget.saveLabel,
          onPressed: trimmed.isEmpty ? null : () => widget.onSave(trimmed),
        ),
      ),
    );
  }
}
