import '../buttons/bull_field_action.dart';
import '../buttons/bull_inline_buttons.dart';
import '../layout/bull_attached_card.dart';
import '../theme/bull_icon.dart';

import 'package:bull_ui/src/buttons/bull_button.dart';
import 'package:bull_ui/src/theme/bull_shapes.dart';
import 'package:bull_ui/src/theme/bull_theme.dart';
import 'package:bull_ui/src/theme/bull_typography.dart';
import 'package:material_ui/material_ui.dart';

/// A controlled payment destination field. Parsing and address verification are
/// owned by the caller; [validAddress] is its interactive verified-value view.
class BullPaymentDestinationInput extends StatefulWidget {
  const BullPaymentDestinationInput({
    super.key,
    required this.value,
    required this.onChanged,
    this.onCommitted,
    this.label,
    this.inlineLabel,
    this.attachTop = false,
    required this.hint,
    required this.pasteLabel,
    required this.scanLabel,
    required this.clearLabel,
    required this.onPaste,
    required this.onScan,
    required this.onClear,
    this.validAddress,
    this.kind,
    this.error,
    this.helper,
    this.onRemove,
    this.removeLabel,
    this.keyboardType = TextInputType.text,
    this.enabled = true,
    this.wrapValidAddress = false,
  }) : assert(onRemove == null || removeLabel != null),
       assert(label == null || inlineLabel == null);

  final String value;
  final ValueChanged<String> onChanged;

  /// When set, typing stays in the field and the text is reported here once
  /// the user leaves the field or submits it, instead of to [onChanged] on
  /// every keystroke. Paste (the button or the keyboard), scan and clear
  /// still report at once.
  final ValueChanged<String>? onCommitted;
  final String? label;

  /// Optional short direction label (e.g. `To`) rendered uppercase inside the
  /// field on the leading edge, matching [BullTransferPairCard].
  final String? inlineLabel;

  /// Connects cleanly under a top-attached card (such as [BullTransferPairCard]
  /// with `attachBottom: true`) using a top hairline and bottom-only corners.
  final bool attachTop;
  final String hint;
  final String pasteLabel;
  final String scanLabel;
  final String clearLabel;
  final VoidCallback onPaste;
  final VoidCallback onScan;
  final VoidCallback onClear;
  final Widget? validAddress;
  final String? kind;
  final String? error;
  final String? helper;
  final VoidCallback? onRemove;
  final String? removeLabel;
  final TextInputType keyboardType;
  final bool enabled;

  /// Lets the field grow so [validAddress] shows whole on as many lines as
  /// it needs, where the default keeps it on one line.
  final bool wrapValidAddress;

  @override
  State<BullPaymentDestinationInput> createState() =>
      _BullPaymentDestinationInputState();
}

class _BullPaymentDestinationInputState
    extends State<BullPaymentDestinationInput> {
  late final TextEditingController _controller;
  final _focus = FocusNode();
  String? _committed;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.value);
    _hadText = widget.value.isNotEmpty;
    _controller.addListener(_onTextChanged);
    _focus.addListener(_onFocusChanged);
  }

  bool _hadText = false;
  late String _lastText = widget.value;
  int _lastInserted = 0;

  // The clear button shows while the field holds any text, valid or not.
  void _onTextChanged() {
    final text = _controller.text;
    _lastInserted = _insertedLength(_lastText, text);
    _lastText = text;
    final hasText = text.isNotEmpty;
    if (hasText != _hadText && mounted) setState(() => _hadText = hasText);
  }

  /// How many characters the edit from [before] to [after] put in, whatever
  /// it replaced: one for a keystroke, more for a paste or an autofill.
  static int _insertedLength(String before, String after) {
    var prefix = 0;
    while (prefix < before.length &&
        prefix < after.length &&
        before.codeUnitAt(prefix) == after.codeUnitAt(prefix)) {
      prefix++;
    }
    var suffix = 0;
    while (suffix < before.length - prefix &&
        suffix < after.length - prefix &&
        before.codeUnitAt(before.length - 1 - suffix) ==
            after.codeUnitAt(after.length - 1 - suffix)) {
      suffix++;
    }
    return after.length - prefix - suffix;
  }

  /// Typing waits for the user to leave the field, but a paste from the
  /// keyboard or the system menu is reported at once, like the Paste button.
  void _onTyped(String text) {
    final onCommitted = widget.onCommitted;
    if (onCommitted == null || _lastInserted <= 1) return;
    _replacing(() => onCommitted(text))();
  }

  /// Empties the field, typed text included, then reports the clear.
  void _clear() {
    _controller.clear();
    _replacing(widget.onClear)();
  }

  /// Prototype `s-manual`: a plain muted "x" inside the field.
  Widget _clearButton(BuildContext context) => Semantics(
    button: true,
    enabled: widget.enabled,
    label: widget.clearLabel,
    onTap: widget.enabled ? _clear : null,
    excludeSemantics: true,
    child: BullInlineIconButton(
      onPressed: widget.enabled ? _clear : null,
      tooltip: widget.clearLabel,
      icon: BullIcon(BullIcons.close, size: 20, color: context.bull.textMuted),
    ),
  );

  void _onFocusChanged() {
    if (!mounted) return;
    if (!_focus.hasFocus) _commit();
    setState(() {});
  }

  void _commit() {
    final onCommitted = widget.onCommitted;
    final text = _controller.text;
    if (onCommitted == null || text == (_committed ?? widget.value)) return;
    _committed = text;
    onCommitted(text);
  }

  VoidCallback _replacing(VoidCallback action) => () {
    _committed = _controller.text;
    _focus.unfocus();
    action();
  };

  @override
  void didUpdateWidget(covariant BullPaymentDestinationInput oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.value != oldWidget.value) _committed = null;
    if (_focus.hasFocus && widget.onCommitted != null) return;
    if (_controller.text != widget.value) {
      _controller.value = TextEditingValue(
        text: widget.value,
        selection: TextSelection.collapsed(offset: widget.value.length),
      );
    }
  }

  @override
  void dispose() {
    _focus
      ..removeListener(_onFocusChanged)
      ..dispose();
    _controller
      ..removeListener(_onTextChanged)
      ..dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    // While the user types, a prefix that already parses (ishi@w) must not
    // replace the field; the recognised destination shows once they leave it.
    final valid =
        widget.validAddress != null && widget.error == null && !_focus.hasFocus;
    final error = widget.onCommitted != null && _focus.hasFocus
        ? null
        : widget.error;
    final messageStyle = context.bullType.label.copyWith(
      fontWeight: FontWeight.w400,
    );
    final prefixLabel = widget.inlineLabel;
    final borderColor = error == null ? colors.border : colors.error;
    final prefixWidth = MediaQuery.textScalerOf(context)
        .scale(BullAttachedCard.directionLabelWidth);
    final leadingPrefix = prefixLabel == null
        ? null
        : Padding(
            padding: const EdgeInsetsDirectional.only(start: 16, end: 8),
            child: SizedBox(
              width: prefixWidth,
              child: ExcludeSemantics(
                excluding: !valid,
                child: Text(
                  prefixLabel.toUpperCase(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.bullType.sectionLabel.copyWith(
                    color: colors.textMuted,
                  ),
                ),
              ),
            ),
          );
    final editableField = Semantics(
      label: widget.label ?? prefixLabel ?? widget.hint,
      hint:
          (widget.label ?? prefixLabel) == null ||
              (widget.label ?? prefixLabel) == widget.hint
          ? null
          : widget.hint,
      child: TextField(
        controller: _controller,
        focusNode: _focus,
        enabled: widget.enabled,
        onChanged: widget.onCommitted == null ? widget.onChanged : _onTyped,
        onSubmitted: widget.onCommitted == null
            ? null
            : (_) => _focus.unfocus(),
        keyboardType: widget.keyboardType,
        autocorrect: false,
        enableSuggestions: false,
        smartQuotesType: SmartQuotesType.disabled,
        smartDashesType: SmartDashesType.disabled,
        textCapitalization: TextCapitalization.none,
        maxLines: 1,
        style: context.bullType.body.copyWith(color: colors.text),
        decoration: InputDecoration(
          hint: ExcludeSemantics(
            child: Text(
              widget.hint,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: context.bullType.body.copyWith(color: colors.textMuted),
            ),
          ),
          suffixIcon: _controller.text.isEmpty
              ? null
              : Padding(
                  padding: const EdgeInsetsDirectional.only(end: 4),
                  child: _clearButton(context),
                ),
          border: InputBorder.none,
          contentPadding: EdgeInsetsDirectional.fromSTEB(
            leadingPrefix == null ? 16 : 0,
            16,
            16,
            16,
          ),
          isDense: true,
        ),
      ),
    );
    final fieldBody = valid
        ? Row(
            children: [
              ?leadingPrefix,
              Expanded(
                child: Padding(
                  padding: EdgeInsetsDirectional.only(
                    start: leadingPrefix == null ? 16 : 0,
                    top: widget.wrapValidAddress ? 12 : 0,
                    bottom: widget.wrapValidAddress ? 12 : 0,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      DefaultTextStyle(
                        style: context.bullType.body.copyWith(
                          color: colors.text,
                        ),
                        maxLines: widget.wrapValidAddress ? null : 1,
                        overflow: widget.wrapValidAddress
                            ? TextOverflow.clip
                            : TextOverflow.ellipsis,
                        child: IgnorePointer(
                          ignoring: !widget.enabled,
                          child: widget.validAddress ?? const SizedBox(),
                        ),
                      ),
                      if (widget.kind case final kind?)
                        Text(
                          kind,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: messageStyle.copyWith(color: colors.textMuted),
                        ),
                    ],
                  ),
                ),
              ),
              _clearButton(context),
              const SizedBox(width: 4),
            ],
          )
        : leadingPrefix == null
        ? editableField
        : Row(
            children: [
              leadingPrefix,
              Expanded(child: editableField),
            ],
          );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if ((widget.label != null && prefixLabel == null) ||
            widget.onRemove != null) ...[
          Row(
            children: [
              Expanded(
                child: ExcludeSemantics(
                  excluding: !valid,
                  child: Text(
                    widget.label ?? '',
                    style: context.bullType.body.copyWith(color: colors.text),
                  ),
                ),
              ),
              if (widget.onRemove != null)
                BullFieldAction(
                  label: widget.removeLabel ?? widget.clearLabel,
                  onPressed: widget.enabled ? widget.onRemove : null,
                  icon: Icons.close,
                ),
            ],
          ),
          const SizedBox(height: 8),
        ],
        if (widget.attachTop)
          BullAttachedCard(
            backgroundColor: colors.cardBackground,
            borderColor: borderColor,
            topHairlineColor: error == null
                ? colors.outlineVariant
                : colors.error,
            radius: context.bullShapes.input,
            attachTop: true,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 62),
              child: fieldBody,
            ),
          )
        else
          Container(
            constraints: BoxConstraints(
              minHeight: 56,
              maxHeight: widget.wrapValidAddress && valid
                  ? double.infinity
                  : 56,
            ),
            decoration: BoxDecoration(
              // Fields share the card white (prototype `.field`).
              color: colors.cardBackground,
              borderRadius: BorderRadius.circular(context.bullShapes.input),
              border: Border.all(color: borderColor),
            ),
            child: fieldBody,
          ),
        if (error case final error?) ...[
          const SizedBox(height: 8),
          Text(error, style: messageStyle.copyWith(color: colors.error)),
        ] else if (!valid) ...[
          if (widget.helper case final helper?) ...[
            const SizedBox(height: 8),
            Text(helper, style: messageStyle.copyWith(color: colors.textMuted)),
          ],
        ],
        // Prototype `#s-manual`: Paste and Scan stay under the address line,
        // so a recognised address can still be replaced.
        ...[
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: BullButton.secondary(
                  label: widget.pasteLabel,
                  onPressed: (!widget.enabled)
                      ? null
                      : _replacing(widget.onPaste),
                  iconData: Icons.paste_sharp,
                  iconFirst: true,
                  height: 44,
                  uppercase: true,
                  // Prototype `.btn.line.sm`.
                  textStyle: context.bullType.caption.copyWith(
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.2,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: BullButton.secondary(
                  label: widget.scanLabel,
                  onPressed: (!widget.enabled)
                      ? null
                      : _replacing(widget.onScan),
                  iconData: Icons.qr_code_scanner,
                  iconFirst: true,
                  height: 44,
                  uppercase: true,
                  // Prototype `.btn.line.sm`.
                  textStyle: context.bullType.caption.copyWith(
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.2,
                  ),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }
}
