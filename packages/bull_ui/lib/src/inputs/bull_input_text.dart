import '../buttons/bull_field_action.dart';
import '../theme/bull_tokens.dart';
import 'input_frame.dart';

import 'package:bull_ui/src/theme/bull_typography.dart';
import 'package:bull_ui/src/theme/bull_theme.dart';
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
    this.label,
    this.hint,
    this.hintStyle,
    this.error,
    this.rightDecoration,
    this.trailingAction,
    this.unitAction,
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
    this.inputFormatters = const [],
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
  }) : assert(rightDecoration == null || trailingAction == null),
       assert(unitAction == null || suffixText != null && !hideBorder);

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

  /// A visible caption inside a boxed field, independent of its spoken name.
  final String? label;

  /// Placeholder text.
  final String? hint;

  /// Placeholder style override.
  final TextStyle? hintStyle;

  final String? error;

  /// Non-interactive suffix content, such as a fixed unit badge.
  final Widget? rightDecoration;

  /// A named text action, such as MAX or ADD, in the trailing slot.
  final BullFieldAction? trailingAction;

  /// The action on the adjacent [suffixText] unit, if it can be switched.
  final ({String label, VoidCallback onPressed})? unitAction;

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

  /// Extra input rules owned by the caller.
  final List<TextInputFormatter> inputFormatters;

  /// Restrict input to integer digits only. Unlike [onlyNumbers], this rejects
  /// the decimal point, so keep [onlyNumbers] for decimal amount fields.
  final bool digitsOnly;

  /// Trailing unit shown inside the field, e.g. `sats`.
  final String? suffixText;

  /// Style of an unboxed [suffixText]. Boxed units use the kit's display face
  /// and scale with the input value. A large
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
  late TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller =
        widget.controller ?? TextEditingController(text: widget.value);
  }

  @override
  void didUpdateWidget(BullInputText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      final previous = _controller;
      _controller =
          widget.controller ?? TextEditingController.fromValue(previous.value);
      if (oldWidget.controller == null) {
        WidgetsBinding.instance.addPostFrameCallback((_) => previous.dispose());
      }
    }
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

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final semanticLabel = widget.semanticLabel ?? widget.label;
    final placeholder = widget.hint;
    final unit = widget.suffixText;
    final baseStyle =
        widget.style ?? context.bullType.body.copyWith(color: colors.onSurface);
    final fieldStyle = unit != null && widget.error != null
        ? baseStyle.copyWith(color: colors.error)
        : baseStyle;
    final hintStyle = inputHintStyle(
      context,
      valueStyle: fieldStyle,
      override: widget.hintStyle,
    );
    // Numeric and obscured fields are never legitimately multiline, so they
    // default to a single line instead of Flutter's unlimited `null`.
    final effectiveMaxLines =
        widget.maxLines ?? (widget.obscure || widget.onlyNumbers ? 1 : null);
    final shouldPreventNewlines =
        effectiveMaxLines != null && effectiveMaxLines <= 2;

    final unitAction = widget.unitAction;
    final unitStyle = widget.hideBorder
        ? fieldStyle.copyWith(color: colors.textMuted).merge(widget.suffixStyle)
        : inputUnitStyle(context, fieldStyle, unit ?? '');
    final indicator = widget.rightDecoration;
    final trailing =
        widget.trailingAction ??
        (indicator == null
            ? null
            : GestureDetector(
                behavior: HitTestBehavior.opaque,
                excludeFromSemantics: true,
                // The field's selection gesture must not start on its indicator.
                onLongPress: () {},
                child: indicator,
              ));

    Widget field(InputDecoration decoration) => TextField(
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
        ...widget.inputFormatters,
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
      textAlign: widget.hideBorder || unit == null
          ? widget.textAlign
          : TextAlign.start,
      textAlignVertical: widget.hideBorder
          ? TextAlignVertical.center
          : TextAlignVertical.top,
      decoration: decoration.copyWith(
        hintText: semanticLabel == null ? placeholder : null,
        hint: semanticLabel != null && placeholder != null
            ? ExcludeSemantics(
                child: Text(
                  placeholder,
                  style: hintStyle,
                  textAlign: TextAlign.left,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              )
            : null,
        counterText: widget.showCounter ? null : '',
        suffixText: widget.hideBorder ? unit : null,
        suffixStyle: unitStyle,
        // The unit is an input affordance, not a floating label. It must
        // remain visible and tappable in an empty, unfocused field.
        floatingLabelBehavior: unit == null
            ? null
            : FloatingLabelBehavior.always,
        hintStyle: hintStyle,
        prefixText: widget.fixedPrefix,
        prefixStyle: context.bullType.body.copyWith(
          color: colors.onSurface,
          fontWeight: FontWeight.w500,
        ),
      ),
    );
    Widget named(Widget child) => Semantics(
      label: semanticLabel,
      hint: semanticLabel == null || semanticLabel == placeholder
          ? null
          : placeholder,
      child: child,
    );
    if (widget.hideBorder) {
      return named(
        field(
          InputDecoration(
            suffixIcon: trailing,
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
            disabledBorder: InputBorder.none,
            contentPadding: const EdgeInsets.all(BullSpacing.md),
            filled: widget.filled,
            fillColor: colors.cardBackground,
            errorText: widget.error,
          ),
        ),
      );
    }
    Widget frame([InputFrameUnit? inlineUnit]) => InputFrame.editable(
      label: widget.label,
      valueStyle: fieldStyle,
      error: widget.error,
      shaded: widget.disabled,
      filled: widget.filled,
      trailing: trailing,
      unit: inlineUnit,
      editor: (context, decoration) => named(field(decoration)),
    );
    if (unit == null) return frame();
    return ListenableBuilder(
      listenable: _controller,
      builder: (context, _) => frame((
        value: _controller.text.isEmpty ? placeholder ?? '' : _controller.text,
        text: unit,
        style: unitStyle,
        actionLabel: unitAction?.label,
        onTap: widget.disabled ? null : unitAction?.onPressed,
      )),
    );
  }
}
