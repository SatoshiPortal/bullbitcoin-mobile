import '../data_display/bull_value_link.dart';
import '../../generated/l10n/bull_ui_localizations.dart';
import '../theme/bull_icon.dart';

import 'package:bull_ui/src/theme/bull_theme.dart';
import 'package:bull_ui/src/theme/bull_typography.dart';
import 'package:material_ui/material_ui.dart';

import 'bull_input_action.dart';
import 'input_frame.dart';

/// A controlled payment destination field. Parsing and address verification are
/// owned by the caller; [recognised] marks a verified destination.
class BullPaymentDestinationInput extends StatefulWidget {
  const BullPaymentDestinationInput({
    super.key,
    required this.value,
    required this.onChanged,
    this.onCommitted,
    this.label,
    this.attachTop = false,
    required this.hint,
    required this.scanLabel,
    this.clearLabel,
    required this.onScan,
    this.recognised = false,
    this.recognisedDisplayValue,
    this.valueActions = const [],
    this.kind,
    this.error,
    this.helper,
    this.keyboardType = TextInputType.text,
    this.enabled = true,
  }) : assert(!recognised || !enabled || clearLabel != null);

  final String value;
  final ValueChanged<String> onChanged;

  /// When set, typing stays in the field and the text is reported here once
  /// the user leaves the field or submits it, instead of to [onChanged] on
  /// every keystroke. System paste, scan and clear
  /// still report at once.
  final ValueChanged<String>? onCommitted;
  final String? label;

  /// Connects under a transfer card using a top hairline and bottom-only corners.
  final bool attachTop;
  final String hint;

  final String scanLabel;
  final String? clearLabel;

  final VoidCallback onScan;
  final bool recognised;
  final String? recognisedDisplayValue;
  final List<BullValueAction> valueActions;
  final String? kind;
  final String? error;
  final String? helper;
  final TextInputType keyboardType;
  final bool enabled;

  @override
  State<BullPaymentDestinationInput> createState() =>
      _BullPaymentDestinationInputState();
}

class _BullPaymentDestinationInputState
    extends State<BullPaymentDestinationInput> {
  late final TextEditingController _controller;
  final _focus = FocusNode();
  String? _committed;
  bool _editing = false;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.value);
    _controller.addListener(_onTextChanged);
    _focus.addListener(_onFocusChanged);
  }

  late String _lastText = widget.value;
  int _lastInserted = 0;

  void _onTextChanged() {
    final text = _controller.text;
    _lastInserted = _insertedLength(_lastText, text);
    _lastText = text;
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
  /// keyboard or the system menu is reported at once.
  void _onTyped(String text) {
    final onCommitted = widget.onCommitted;
    if (onCommitted == null || _lastInserted <= 1) return;
    _replacing(() => onCommitted(text))();
  }

  /// Empties the field, typed text included, then reports the clear.
  void _clear() {
    _controller.clear();
    _replacing(() => (widget.onCommitted ?? widget.onChanged)(''))();
  }

  void _edit() {
    setState(() => _editing = true);
    _controller.selection = TextSelection.collapsed(
      offset: _controller.text.length,
    );
    _focus.requestFocus();
  }

  void _onFocusChanged() {
    if (!mounted) return;
    if (!_focus.hasFocus) _commit();
    setState(() {
      if (!_focus.hasFocus) _editing = false;
    });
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
    final copy = BullUiLocalizations.of(context);
    // While the user types, a prefix that already parses (ishi@w) must not
    // replace the field; the recognised destination shows once they leave it.
    final value = widget.value;
    final valid =
        widget.recognised &&
        value.trim().isNotEmpty &&
        widget.error == null &&
        !_focus.hasFocus &&
        !_editing;
    final error = widget.onCommitted != null && _focus.hasFocus
        ? null
        : widget.error;
    final fieldLabel = widget.label;
    final semanticLabel = fieldLabel ?? widget.hint;
    final scan = BullInputAction(
      icon: BullIcons.qrCodeScanner,
      tooltip: widget.scanLabel,
      onPressed: widget.enabled ? _replacing(widget.onScan) : null,
    );
    final clearLabel = widget.clearLabel;
    return valid
        ? InputFrame(
            label: fieldLabel,
            attachTop: widget.attachTop,
            valueLink: widget.enabled,
            shaded: !widget.enabled,
            action: scan,
            helper: widget.kind,
            child: widget.enabled
                ? BullValueLink(
                    value: value,
                    displayValue: widget.recognisedDisplayValue,
                    semanticsLabel: semanticLabel,
                    copyLabel: copy.copyDialogButton,
                    copiedMessage: copy.copiedToClipboard,
                    actions: [
                      BullValueAction(
                        label: copy.editValueAction,
                        onPressed: _edit,
                      ),
                      if (clearLabel != null)
                        BullValueAction(
                          label: clearLabel,
                          onPressed: _clear,
                          destructive: true,
                        ),
                      ...widget.valueActions,
                    ],
                  )
                : Semantics(
                    enabled: false,
                    label: semanticLabel,
                    value: value,
                    excludeSemantics: true,
                    child: Text(
                      widget.recognisedDisplayValue ?? value,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.bullType.body.copyWith(color: colors.text),
                    ),
                  ),
          )
        : InputFrame.editable(
            label: fieldLabel,
            attachTop: widget.attachTop,
            shaded: !widget.enabled,
            error: error,
            helper: widget.helper,
            action: scan,
            editor: (context, decoration) => Semantics(
              label: semanticLabel,
              hint: fieldLabel == widget.hint || fieldLabel == null
                  ? null
                  : widget.hint,
              child: TextField(
                controller: _controller,
                focusNode: _focus,
                enabled: widget.enabled,
                onChanged: widget.onCommitted == null
                    ? widget.onChanged
                    : _onTyped,
                onSubmitted: (_) => _focus.unfocus(),
                keyboardType: widget.keyboardType,
                textInputAction: TextInputAction.done,
                autocorrect: false,
                enableSuggestions: false,
                smartQuotesType: SmartQuotesType.disabled,
                smartDashesType: SmartDashesType.disabled,
                textCapitalization: TextCapitalization.none,
                maxLines: 1,
                textAlignVertical: TextAlignVertical.top,
                style: context.bullType.body.copyWith(color: colors.text),
                decoration: decoration.copyWith(
                  hint: ExcludeSemantics(
                    child: Text(
                      widget.hint,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.bullType.body.copyWith(
                        color: widget.enabled ? colors.textMuted : colors.text,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
  }
}
