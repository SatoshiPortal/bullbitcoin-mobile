import 'package:flutter/scheduler.dart' show SchedulerBinding, SchedulerPhase;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/bull_theme.dart';
import '../theme/bull_typography.dart';
import 'bull_input_action.dart';
import 'input_frame.dart';

/// Theme-driven [TextFormField] with an optional caption label, prefix/suffix
/// adornments, validation, and explicit error override.
///
/// The caption is the field's accessible name: it is drawn inside the frame and
/// merged into the editable's semantics node rather than read as a separate
/// text.
///
/// A non-null validator message takes precedence over [errorText], which is
/// shown while the validator reports none.
///
/// Use this inside a `Form` when the field validates; use `BullInputText` for a
/// standalone themed field.
class BullTextFormField extends StatelessWidget {
  const BullTextFormField({
    super.key,
    this.labelText,
    this.controller,
    this.initialValue,
    this.focusNode,
    this.autofocus = false,
    this.readOnly = false,
    this.obscureText = false,
    this.protectValue = false,
    this.autocorrect = true,
    this.enableSuggestions = true,
    this.smartQuotesType,
    this.smartDashesType,
    this.autovalidateMode,
    this.maxLines = 1,
    this.keyboardType,
    this.inputFormatters,
    this.style,
    this.textInputAction,
    this.textAlignVertical,
    this.hintText,
    this.onChanged,
    this.onTap,
    this.onFieldSubmitted,
    this.validator,
    this.prefix,
    this.prefixText,
    this.indicator,
    this.action,
    this.suffixText,
    this.disabled = false,
    this.errorText,
    this.forceErrorText,
    this.errorMaxLines = 3,
    this.helperText,
  }) : assert(indicator == null || action == null),
       assert(errorText == null || forceErrorText == null),
       assert(!obscureText || protectValue);

  final String? labelText;
  final TextEditingController? controller;
  final String? initialValue;
  final FocusNode? focusNode;
  final bool autofocus;
  final bool readOnly;
  final bool obscureText;

  /// Excludes the value from accessibility even while it is visible.
  final bool protectValue;
  final bool autocorrect;
  final bool enableSuggestions;
  final SmartQuotesType? smartQuotesType;
  final SmartDashesType? smartDashesType;
  final AutovalidateMode? autovalidateMode;
  final int? maxLines;
  final TextInputType? keyboardType;
  final List<TextInputFormatter>? inputFormatters;
  final TextStyle? style;
  final TextInputAction? textInputAction;
  final TextAlignVertical? textAlignVertical;
  final String? hintText;
  final void Function(String)? onChanged;
  final VoidCallback? onTap;
  final void Function(String)? onFieldSubmitted;
  final String? Function(String?)? validator;
  final String? prefixText;
  final Widget? prefix;
  final String? suffixText;
  final Widget? indicator;
  final BullInputAction? action;
  final bool disabled;

  /// An error to show under the field when its validator has none, such as
  /// the exchange refusing the value on the last save.
  final String? errorText;

  /// A server error that makes the enclosing form invalid.
  final String? forceErrorText;
  final int? errorMaxLines;
  final String? helperText;

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final valueStyle = (style ?? context.bullType.body).copyWith(
      color: disabled || readOnly ? colors.text : null,
    );
    final suppliedAction = action;
    final fieldAction = disabled && suppliedAction != null
        ? BullInputAction(
            icon: suppliedAction.icon,
            tooltip: suppliedAction.tooltip,
            onPressed: null,
          )
        : suppliedAction;
    TextFormField field(
      InputDecoration decoration,
      FocusNode? focus, {
      bool inlineUnit = false,
      ValueChanged<String>? handleChange,
      WidgetStatesController? states,
      TextStyle? textStyle,
    }) => TextFormField(
      controller: controller,
      initialValue: initialValue,
      focusNode: focus,
      statesController: states,
      autofocus: autofocus,
      readOnly: readOnly,
      obscureText: obscureText,
      autocorrect: !protectValue && autocorrect,
      enableSuggestions: !protectValue && enableSuggestions,
      enableIMEPersonalizedLearning: !protectValue,
      smartQuotesType: protectValue
          ? SmartQuotesType.disabled
          : smartQuotesType,
      smartDashesType: protectValue
          ? SmartDashesType.disabled
          : smartDashesType,
      autovalidateMode: autovalidateMode,
      maxLines: maxLines,
      keyboardType: keyboardType,
      textInputAction: textInputAction,
      textAlignVertical: textAlignVertical ?? TextAlignVertical.top,
      inputFormatters: inputFormatters,
      style: textStyle ?? valueStyle,
      enabled: !disabled,
      decoration: decoration.copyWith(
        hintText: hintText,
        hintStyle: inputHintStyle(context, valueStyle: valueStyle),
        prefixText: prefixText,
        prefixStyle: valueStyle,
        suffix: switch (suffixText) {
          final unit? when !inlineUnit => Text(
            inputUnitText(context, unit),
            style: inputUnitStyle(context, valueStyle, unit),
            semanticsLabel: unit,
          ),
          _ => null,
        },
        errorMaxLines: errorMaxLines,
      ),
      onFieldSubmitted: onFieldSubmitted,
      validator: validator,
      forceErrorText: forceErrorText,
      onChanged: handleChange ?? onChanged,
      onTap: onTap,
    );
    if (protectValue) {
      return _ProtectedFormEditor(
        focusNode: focusNode,
        builder: (context, focus) => InputFrame(
          label: labelText,
          shaded: disabled || readOnly,
          hasMutedValue: true,
          focused: focus.hasFocus,
          error: errorText,
          helper: helperText,
          action: fieldAction,
          leading: prefixText == null ? prefix : null,
          trailing: indicator,
          child: Semantics(
            label: labelText,
            hint: hintText,
            textField: true,
            obscured: true,
            enabled: !disabled,
            readOnly: readOnly,
            focusable: !disabled,
            focused: focus.hasFocus,
            onTap: disabled ? null : focus.requestFocus,
            excludeSemantics: true,
            child: field(
              const InputDecoration(
                isCollapsed: true,
                filled: false,
                border: InputBorder.none,
              ),
              focus,
            ),
          ),
        ),
      );
    }
    Widget frame({InputFrameUnit? unit, ValueChanged<String>? handleChange}) =>
        _FormEditorStates(
          builder: (states, validatorHasError) {
            final hasUnitError =
                suffixText != null &&
                (errorText != null ||
                    forceErrorText != null ||
                    validatorHasError);
            final editorStyle = hasUnitError
                ? valueStyle.copyWith(color: colors.error)
                : valueStyle;
            return InputFrame.editable(
              label: labelText,
              valueStyle: editorStyle,
              shaded: disabled || readOnly,
              error: errorText,
              helper: helperText,
              errorMaxLines: errorMaxLines,
              leading: prefixText == null ? prefix : null,
              trailing: indicator,
              action: fieldAction,
              unit: unit,
              editorStates: states,
              editor: (context, decoration) => Semantics(
                label: labelText,
                child: field(
                  decoration,
                  focusNode,
                  inlineUnit: unit != null,
                  handleChange: handleChange,
                  states: states,
                  textStyle: editorStyle,
                ),
              ),
            );
          },
        );
    final unit = suffixText;
    if (unit == null) return frame();
    InputFrameUnit describeUnit(String value) => (
      value: value.isEmpty ? hintText ?? '' : value,
      text: unit,
      style: inputUnitStyle(context, valueStyle, unit),
      actionLabel: null,
      onTap: null,
    );
    final ownerController = controller;
    if (ownerController != null) {
      return ListenableBuilder(
        listenable: ownerController,
        builder: (context, _) =>
            frame(unit: describeUnit(ownerController.text)),
      );
    }
    return _UncontrolledFormUnit(
      initialValue: initialValue ?? '',
      onChanged: onChanged,
      builder: (value, handleChange) =>
          frame(unit: describeUnit(value), handleChange: handleChange),
    );
  }
}

final class _UncontrolledFormUnit extends StatefulWidget {
  final String initialValue;
  final ValueChanged<String>? onChanged;
  final Widget Function(String, ValueChanged<String>) builder;

  const _UncontrolledFormUnit({
    required this.initialValue,
    required this.onChanged,
    required this.builder,
  });

  @override
  State<_UncontrolledFormUnit> createState() => _UncontrolledFormUnitState();
}

final class _UncontrolledFormUnitState extends State<_UncontrolledFormUnit> {
  late String _value = widget.initialValue;

  @override
  Widget build(BuildContext context) => widget.builder(_value, (value) {
    setState(() => _value = value);
    widget.onChanged?.call(value);
  });
}

final class _FormEditorStates extends StatefulWidget {
  const _FormEditorStates({required this.builder});

  final Widget Function(WidgetStatesController, bool hasError) builder;

  @override
  State<_FormEditorStates> createState() => _FormEditorStatesState();
}

final class _FormEditorStatesState extends State<_FormEditorStates> {
  final _states = WidgetStatesController();
  bool _hasError = false;

  @override
  void initState() {
    super.initState();
    _states.addListener(_onStatesChanged);
  }

  void _onStatesChanged() {
    final next = _states.value.contains(WidgetState.error);
    if (next == _hasError) return;
    _hasError = next;
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() {});
      });
    } else if (mounted) {
      setState(() {});
    }
  }

  @override
  void dispose() {
    _states.removeListener(_onStatesChanged);
    _states.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(_states, _hasError);
}

final class _ProtectedFormEditor extends StatefulWidget {
  final FocusNode? focusNode;
  final Widget Function(BuildContext, FocusNode) builder;

  const _ProtectedFormEditor({required this.focusNode, required this.builder});

  @override
  State<_ProtectedFormEditor> createState() => _ProtectedFormEditorState();
}

final class _ProtectedFormEditorState extends State<_ProtectedFormEditor> {
  final _ownedFocus = FocusNode();

  @override
  void dispose() {
    _ownedFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final focus = widget.focusNode ?? _ownedFocus;
    return ListenableBuilder(
      listenable: focus,
      builder: (context, _) => widget.builder(context, focus),
    );
  }
}
