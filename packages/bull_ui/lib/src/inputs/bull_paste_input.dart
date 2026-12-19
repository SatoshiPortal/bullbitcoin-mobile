import '../buttons/bull_field_action.dart';

import 'package:bull_ui/src/theme/bull_typography.dart';
import 'package:bull_ui/src/theme/bull_shapes.dart';
import 'package:bull_ui/src/data_display/bull_text.dart';
import 'package:bull_ui/src/theme/bull_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:bull_ui/src/layout/gap.dart';

/// A read-only field with a paste button that fills it from the clipboard.
class BullPasteInput extends StatelessWidget {
  const BullPasteInput({
    super.key,
    required this.text,
    required this.onChanged,
    this.hint = 'Paste a payment address or invoice',
    this.multiline = false,
  });

  /// The current value (controlled by the parent).
  final String text;

  /// Placeholder shown when [text] is empty.
  final String hint;

  /// A taller, top-aligned field for long machine data such as a PSBT or a
  /// transaction hex (prototype `.field` at 96 with a `.mono` placeholder).
  final bool multiline;

  /// Fired with the pasted clipboard contents.
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    return Container(
      constraints: BoxConstraints(minHeight: multiline ? 96 : 48),
      decoration: BoxDecoration(
        // Prototype `.field`: the raised card fill of the other inputs.
        color: multiline ? colors.cardBackground : colors.surface,
        borderRadius: BorderRadius.circular(context.bullShapes.input),
        border: Border.all(color: colors.border),
      ),
      child: Row(
        crossAxisAlignment: multiline
            ? CrossAxisAlignment.start
            : CrossAxisAlignment.center,
        children: [
          const Gap(15),
          Expanded(
            child: Padding(
              padding: EdgeInsets.symmetric(vertical: multiline ? 14 : 0),
              child: text.isEmpty
                  ? BullText(
                      hint,
                      style: multiline
                          ? context.bullType.identifier
                          : context.bullType.caption,
                      color: multiline ? colors.textMuted : colors.onSurface,
                    )
                  : Text(
                      text.trim(),
                      style:
                          (multiline
                                  ? context.bullType.identifier
                                  : context.bullType.body.copyWith(
                                      fontWeight: FontWeight.w500,
                                    ))
                              .copyWith(color: colors.onSurface),
                      maxLines: multiline ? 3 : 1,
                      overflow: TextOverflow.ellipsis,
                    ),
            ),
          ),
          BullFieldAction(
            label: MaterialLocalizations.of(context).pasteButtonLabel,
            icon: Icons.paste_sharp,
            onPressed: () async {
              final value = await Clipboard.getData(Clipboard.kTextPlain);
              if (value != null) onChanged(value.text ?? '');
            },
          ),
          const Gap(8),
        ],
      ),
    );
  }
}
