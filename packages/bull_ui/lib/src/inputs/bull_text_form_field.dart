import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../layout/gap.dart';
import '../theme/bull_shapes.dart';
import '../theme/bull_theme.dart';
import '../theme/bull_tokens.dart';
import '../theme/bull_typography.dart';

/// Theme-driven [TextFormField] with an optional caption label, prefix/suffix
/// adornments, validation, and explicit error override.
///
/// The caption is the field's accessible name: it is drawn above the field and
/// merged into the editable's semantics node rather than read as a separate
/// text.
///
/// A non-null validator message takes precedence over [errorText], which is
/// shown while the validator reports none.
///
/// Use this inside a `Form` when the field validates; use `BullInputText` for a
/// standalone themed field and `BullLabeledTextInput` for a bold label in a
/// bordered card.
class BullTextFormField extends StatelessWidget {
  const BullTextFormField({
    super.key,
    this.labelText,
    this.labelStyle,
    this.controller,
    this.initialValue,
    this.focusNode,
    this.autofocus = false,
    this.readOnly = false,
    this.obscureText = false,
    this.autocorrect = true,
    this.enableSuggestions = true,
    this.keyboardType,
    this.inputFormatters,
    this.style,
    this.textInputAction,
    this.hintText,
    this.onChanged,
    this.onFieldSubmitted,
    this.validator,
    this.prefix,
    this.prefixText,
    this.suffix,
    this.suffixText,
    this.disabled = false,
    this.errorText,
  });

  final String? labelText;
  final TextStyle? labelStyle;
  final TextEditingController? controller;
  final String? initialValue;
  final FocusNode? focusNode;
  final bool autofocus;
  final bool readOnly;
  final bool obscureText;
  final bool autocorrect;
  final bool enableSuggestions;
  final TextInputType? keyboardType;
  final List<TextInputFormatter>? inputFormatters;
  final TextStyle? style;
  final TextInputAction? textInputAction;
  final String? hintText;
  final void Function(String)? onChanged;
  final void Function(String)? onFieldSubmitted;
  final String? Function(String?)? validator;
  final String? prefixText;
  final Widget? prefix;
  final String? suffixText;
  final Widget? suffix;
  final bool disabled;

  /// An error to show under the field when its validator has none, such as
  /// the exchange refusing the value on the last save.
  final String? errorText;

  @override
  Widget build(BuildContext context) {
    final isDisabled = disabled;
    final colors = context.bull;
    final borderRadius = BorderRadius.circular(context.bullShapes.input);
    final enabledBorder = OutlineInputBorder(
      borderRadius: borderRadius,
      borderSide: BorderSide(color: colors.border),
    );
    final focusedBorder = OutlineInputBorder(
      borderRadius: borderRadius,
      borderSide: BorderSide(color: colors.text, width: 2),
    );
    final errorBorder = OutlineInputBorder(
      borderRadius: borderRadius,
      borderSide: BorderSide(color: colors.error),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (labelText case final label?) ...[
          ExcludeSemantics(
            child: Text(
              label,
              style:
                  labelStyle ??
                  context.bullType.caption.copyWith(color: colors.textMuted),
            ),
          ),
          const Gap(BullSpacing.xs),
        ],
        Semantics(
          label: labelText,
          child: TextFormField(
            controller: controller,
            initialValue: initialValue,
            focusNode: focusNode,
            autofocus: autofocus,
            readOnly: readOnly,
            obscureText: obscureText,
            autocorrect: autocorrect,
            enableSuggestions: enableSuggestions,
            keyboardType: keyboardType,
            textInputAction: textInputAction,
            inputFormatters: inputFormatters,
            style: (style ?? context.bullType.body).copyWith(
              color: isDisabled ? colors.textMuted : null,
            ),
            enabled: !isDisabled,
            decoration: InputDecoration(
              filled: true,
              fillColor: colors.cardBackground,
              border: enabledBorder,
              enabledBorder: enabledBorder,
              disabledBorder: enabledBorder,
              focusedBorder: focusedBorder,
              errorBorder: errorBorder,
              focusedErrorBorder: errorBorder,
              hintText: hintText,
              errorText: errorText,
              errorMaxLines: 3,
              hintStyle: context.bullType.body.copyWith(
                color: colors.textMuted,
              ),
              prefixIcon: switch (prefixText) {
                final text? => Padding(
                  padding: const EdgeInsets.only(left: BullSpacing.md),
                  child: Text(
                    text,
                    style: (style ?? context.bullType.body).copyWith(
                      color: isDisabled ? colors.textMuted : null,
                    ),
                  ),
                ),
                null => prefix,
              },
              prefixIconConstraints: prefixText != null
                  ? const BoxConstraints(minWidth: 0, minHeight: 0)
                  : null,
              suffixIcon: switch (suffixText) {
                final text? => Padding(
                  padding: const EdgeInsets.only(right: BullSpacing.md),
                  child: Text(
                    text,
                    style: (style ?? context.bullType.body).copyWith(
                      color: isDisabled ? colors.textMuted : null,
                    ),
                  ),
                ),
                null => suffix,
              },
              suffixIconConstraints: suffixText != null
                  ? const BoxConstraints(minWidth: 0, minHeight: 0)
                  : null,
            ),
            onFieldSubmitted: onFieldSubmitted,
            validator: validator,
            onChanged: onChanged,
          ),
        ),
      ],
    );
  }
}
