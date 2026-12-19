import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

class BBTextFormField extends StatelessWidget {
  const BBTextFormField({
    super.key,
    this.labelText,
    this.labelStyle,
    this.controller,
    this.focusNode,
    this.autofocus,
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
    this.disabled,
    this.errorText,
  });

  final String? labelText;
  final TextStyle? labelStyle;
  final TextEditingController? controller;
  final FocusNode? focusNode;
  final bool? autofocus;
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
  final bool? disabled;

  /// An error to show under the field when its validator has none, such as
  /// the exchange refusing the value on the last save.
  final String? errorText;

  @override
  Widget build(BuildContext context) {
    final isDisabled = disabled ?? false;

    return Column(
      crossAxisAlignment: .start,
      mainAxisSize: .min,
      children: [
        if (labelText case final label?) ...[
          Text(
            label,
            style:
                labelStyle ??
                context.bullType.caption.copyWith(
                  color: context.bull.textMuted,
                ),
          ),
          const Gap(BullSpacing.xs),
        ],
        TextFormField(
          controller: controller,
          focusNode: focusNode,
          autofocus: autofocus ?? false,
          textInputAction: textInputAction,
          inputFormatters: inputFormatters,
          style: (style ?? context.bullType.body).copyWith(
            color: isDisabled ? context.bull.textMuted : null,
          ),
          enabled: !isDisabled,
          // Borders and fill come from the theme, as `BullInputText`'s.
          decoration: InputDecoration(
            hintText: hintText,
            errorText: errorText,
            errorMaxLines: 3,
            hintStyle: context.bullType.body.copyWith(
              color: context.bull.textMuted,
            ),
            prefixIcon: switch (prefixText) {
              final text? => Padding(
                padding: const EdgeInsets.only(left: BullSpacing.md),
                child: Text(
                  text,
                  style: (style ?? context.bullType.body).copyWith(
                    color: isDisabled ? context.bull.textMuted : null,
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
                    color: isDisabled ? context.bull.textMuted : null,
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
      ],
    );
  }
}
