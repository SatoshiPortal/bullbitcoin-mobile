import 'package:bull_ui/src/theme/bull_typography.dart';
import 'package:bull_ui/src/theme/bull_theme.dart';
import 'package:material_ui/material_ui.dart';

import '../buttons/bull_inline_buttons.dart';
import '../data_display/bull_value_link.dart';
import 'input_frame.dart';

/// A read-only value with an optional clipboard value override.
///
/// A public value opens its detail sheet on tap and copies on long press.
/// A protected value with [onCopy] delegates authorisation and copying to
/// its owner instead, without exposing the value to the semantics tree.
class BullCopyField extends StatelessWidget {
  const BullCopyField({
    super.key,
    required this.text,
    required String this.copiedMessage,
    this.copyLabel,
    this.clipboardText,
    this.label,
    this.backgroundColor,
    this.actions = const [],
  }) : onCopy = null;

  /// Shows all of a protected value without making it a link or exposing it
  /// to accessibility. The owner authorises copying and handles expiry.
  const BullCopyField.protected({
    super.key,
    required this.text,
    required VoidCallback this.onCopy,
    this.copyLabel,
    this.label,
    this.backgroundColor,
  }) : copiedMessage = null,
       clipboardText = null,
       actions = const [];

  /// The value shown.
  final String text;

  /// Toast shown once the value is on the clipboard.
  final String? copiedMessage;

  /// Accessible name of the copy action; Material's translated
  /// "Copy" when null.
  final String? copyLabel;

  /// What goes to the clipboard when it differs from [text].
  final String? clipboardText;

  /// Optional owner of copying and confirmation, for values requiring a
  /// lifetime policy such as secret clipboard expiry.
  final VoidCallback? onCopy;

  /// Optional heading inside the field, above the public value.
  final String? label;
  final Color? backgroundColor;
  final List<BullValueAction> actions;

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final toCopy = clipboardText ?? text;
    final copyName =
        copyLabel ?? MaterialLocalizations.of(context).copyButtonLabel;
    final protectedCopy = onCopy;
    if (protectedCopy != null) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InputFrame(
            label: label,
            shaded: true,
            background: backgroundColor,
            child: ExcludeSemantics(
              child: Text(
                text,
                style: context.bullType.identifier.copyWith(color: colors.text),
              ),
            ),
          ),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: BullInlineTextButton(
              onPressed: protectedCopy,
              child: Text(copyName),
            ),
          ),
        ],
      );
    }
    return InputFrame(
      label: label,
      shaded: true,
      background: backgroundColor,
      valueLink: toCopy.isNotEmpty,
      child: toCopy.isEmpty
          ? Text(
              text,
              style: context.bullType.body.copyWith(color: colors.text),
            )
          : BullValueLink(
              value: toCopy,
              displayValue: text,
              semanticsLabel: label ?? copyName,
              sheetTitle: label,
              copiedMessage: copiedMessage ?? '',
              copyLabel: copyName,
              actions: actions,
            ),
    );
  }
}
