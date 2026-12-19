import '../buttons/bull_field_action.dart';

import 'package:bull_ui/src/theme/bull_typography.dart';
import 'package:bull_ui/src/theme/bull_theme.dart';
import 'package:bull_ui/src/theme/bull_shapes.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

/// The standard themed text field.
///
/// Supports a fixed prefix, trailing icon, obscuring, numeric/paste-only
/// keyboards, length limits and single/multi-line layouts. Keeps the original
/// controlled-value behaviour (the parent owns [value]).
class BullInputText extends StatefulWidget {
  const BullInputText({
    super.key,
    this.uiKey,
    this.controller,
    required this.onChanged,
    required this.value,
    this.semanticLabel,
    this.hint,
    this.hintStyle,
    this.rightIcon,
    this.rightDecoration,
    this.onRightTap,
    this.rightActionLabel,
    this.decorateRightAction = true,
    this.disabled = false,
    this.focusNode,
    this.onEnter,
    this.onDone,
    this.onEditingComplete,
    this.maxLength,
    this.showCounter = true,
    this.onlyPaste = false,
    this.onlyNumbers = false,
    this.digitsOnly = false,
    this.suffixText,
    this.suffixStyle,
    this.obscure = false,
    this.enableSuggestions = true,
    this.autocorrect = true,
    this.smartQuotesType,
    this.smartDashesType,
    this.style,
    this.hideBorder = false,
    this.filled = true,
    this.textAlign = TextAlign.left,
    this.maxLines,
    this.minLines,
    this.fixedPrefix,
  }) : assert(onRightTap == null || rightActionLabel != null),
       assert(rightDecoration == null || rightIcon == null);

  /// Key applied to the inner [TextField] (for widget tests).
  final Key? uiKey;

  /// Optional external controller; one is created if null.
  final TextEditingController? controller;

  /// Fired on every change.
  final Function(String) onChanged;

  /// The current value (the field is controlled by the parent).
  final String value;

  /// Accessible name when the caller displays a separate field label.
  final String? semanticLabel;

  /// Placeholder text.
  final String? hint;

  /// Placeholder style override.
  final TextStyle? hintStyle;

  /// Trailing icon widget.
  final Widget? rightIcon;

  /// Non-interactive suffix content, such as a fixed unit badge.
  final Widget? rightDecoration;

  /// Tap callback for [rightIcon].
  final Function? onRightTap;

  /// Required accessible name when [onRightTap] owns the trailing action.
  final String? rightActionLabel;

  /// False when the trailing action paints its own badge.
  final bool decorateRightAction;

  /// Disables input when true.
  final bool disabled;

  /// External focus node.
  final FocusNode? focusNode;

  /// Called when the field is tapped/focused.
  final Function? onEnter;

  /// Called on submit.
  final Function(String)? onDone;

  /// Overrides the default keyboard completion behavior when supplied.
  final VoidCallback? onEditingComplete;

  /// Maximum input length.
  final int? maxLength;

  /// False keeps [maxLength] without its "0/140" counter.
  final bool showCounter;

  /// When true, blocks the soft keyboard (paste only).
  final bool onlyPaste;

  /// When true, shows a decimal numeric keyboard.
  final bool onlyNumbers;

  /// Restrict input to integer digits only. Unlike [onlyNumbers], this rejects
  /// the decimal point, so keep [onlyNumbers] for decimal amount fields.
  final bool digitsOnly;

  /// Trailing unit shown inside the field, e.g. `sats`.
  final String? suffixText;

  /// Style of [suffixText]; defaults to the field's own style. A large
  /// amount can show its unit smaller and muted.
  final TextStyle? suffixStyle;

  /// Obscures the text (e.g. for secrets).
  final bool obscure;

  /// Both default to true. Set them false for secrets (a BIP39 passphrase):
  /// the IME's suggestion and autocorrect caches must never see the value.
  final bool enableSuggestions;
  final bool autocorrect;

  /// iOS Smart Punctuation, which rewrites `'` as `’` and `--` as `—`.
  /// Left null, [TextField] enables it (unless [obscure]). Disable both when
  /// the value must survive exactly as typed.
  final SmartQuotesType? smartQuotesType;
  final SmartDashesType? smartDashesType;

  /// Maximum lines.
  final int? maxLines;

  /// Minimum lines.
  final int? minLines;

  /// Text style override.
  final TextStyle? style;

  /// Hides the border when true.
  final bool hideBorder;

  /// False drops the card fill, for a value set directly on the page such as
  /// a hero number.
  final bool filled;

  /// Alignment of the typed text.
  final TextAlign textAlign;

  /// A fixed, non-editable prefix shown inside the field.
  final String? fixedPrefix;

  @override
  State<BullInputText> createState() => _BullInputTextState();
}

class _BullInputTextState extends State<BullInputText> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller =
        widget.controller ?? TextEditingController(text: widget.value);
  }

  @override
  void didUpdateWidget(BullInputText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.value != _controller.text) {
      _controller.value = TextEditingValue(
        text: widget.value,
        selection: TextSelection.collapsed(offset: widget.value.length),
      );
    }
  }

  @override
  void dispose() {
    if (widget.controller == null) {
      _controller.dispose();
    }
    super.dispose();
  }

  InputBorder _getBorder(BuildContext context) {
    if (widget.hideBorder) return InputBorder.none;

    return OutlineInputBorder(
      borderRadius: BorderRadius.circular(context.bullShapes.input),
      borderSide: BorderSide(color: context.bull.border),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final semanticLabel = widget.semanticLabel;
    final placeholder = widget.hint;
    final fieldStyle =
        widget.style ?? context.bullType.body.copyWith(color: colors.onSurface);
    final hintStyle = widget.hintStyle ?? TextStyle(color: colors.textMuted);
    // Numeric and obscured fields are never legitimately multiline, so they
    // default to a single line instead of Flutter's unlimited `null`.
    final effectiveMaxLines =
        widget.maxLines ?? (widget.obscure || widget.onlyNumbers ? 1 : null);
    final shouldPreventNewlines =
        effectiveMaxLines != null && effectiveMaxLines <= 2;

    final field = TextField(
      key: widget.uiKey,
      controller: _controller,
      onChanged: widget.onChanged,
      focusNode: widget.focusNode,
      enabled: !widget.disabled,
      keyboardType: widget.onlyPaste
          ? TextInputType.none
          : widget.onlyNumbers
          ? const TextInputType.numberWithOptions(decimal: true)
          : widget.digitsOnly
          ? TextInputType.number
          : TextInputType.multiline,
      textInputAction: shouldPreventNewlines
          ? TextInputAction.done
          : TextInputAction.newline,
      inputFormatters: [
        if (shouldPreventNewlines)
          FilteringTextInputFormatter.deny(RegExp(r'[\r\n]')),
        if (widget.maxLength != null)
          LengthLimitingTextInputFormatter(widget.maxLength),
        if (widget.digitsOnly) FilteringTextInputFormatter.digitsOnly,
      ],
      obscureText: widget.obscure,
      obscuringCharacter: widget.onlyNumbers ? 'x' : '*',
      enableIMEPersonalizedLearning: false,
      enableSuggestions: widget.enableSuggestions,
      autocorrect: widget.autocorrect,
      smartQuotesType: widget.smartQuotesType,
      smartDashesType: widget.smartDashesType,
      maxLength: widget.maxLength,
      minLines: widget.minLines ?? 1,
      maxLines: effectiveMaxLines,
      style: fieldStyle,
      onTap: () => widget.onEnter?.call(),
      onSubmitted: widget.onDone,
      onEditingComplete: widget.onEditingComplete,
      textAlign: widget.textAlign,
      textAlignVertical: TextAlignVertical.center,
      decoration: InputDecoration(
        hintText: semanticLabel == null ? placeholder : null,
        hint: semanticLabel != null && placeholder != null
            ? ExcludeSemantics(
                child: Text(
                  placeholder,
                  style: fieldStyle.merge(hintStyle),
                  textAlign: TextAlign.left,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              )
            : null,
        counterText: widget.showCounter ? null : '',
        suffixText: widget.suffixText,
        suffixStyle: widget.suffixStyle,
        hintStyle: hintStyle,
        prefixIcon: widget.fixedPrefix != null
            ? Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 16,
                ),
                child: Text(
                  widget.fixedPrefix!,
                  style: context.bullType.body.copyWith(
                    color: colors.onSurface,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              )
            : null,
        suffixIcon: switch ((
          widget.rightIcon,
          widget.onRightTap,
          widget.rightActionLabel,
        )) {
          (final content?, final callback?, final label?) => Padding(
            padding: widget.decorateRightAction
                ? const EdgeInsets.only(right: 8)
                : const EdgeInsets.all(4),
            child: BullFieldAction(
              label: label,
              onPressed: () => callback(),
              decorateChild: widget.decorateRightAction,
              child: content,
            ),
          ),
          (final content?, _, _) => Padding(
            padding: const EdgeInsets.all(4),
            child: GestureDetector(onLongPress: () {}, child: content),
          ),
          _ =>
            widget.rightDecoration == null
                ? null
                : Padding(
                    padding: const EdgeInsets.all(4),
                    child: widget.rightDecoration,
                  ),
        },
        border: _getBorder(context),
        enabledBorder: _getBorder(context),
        focusedBorder: _getBorder(context),
        disabledBorder: _getBorder(context),
        contentPadding: const EdgeInsets.all(16),
        filled: widget.filled,
        // Fields share the card white (prototype `.field`).
        fillColor: colors.cardBackground,
      ),
    );
    return Semantics(
      label: semanticLabel,
      hint: semanticLabel == null || semanticLabel == placeholder
          ? null
          : placeholder,
      child: field,
    );
  }
}
