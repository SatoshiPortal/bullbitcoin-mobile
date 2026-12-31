import 'package:bull_ui/src/theme/bull_typography.dart';
import 'package:bull_ui/src/theme/bull_icon.dart';
import 'package:bull_ui/src/theme/bull_theme.dart';
import 'package:bull_ui/src/theme/bull_tokens.dart';
import 'package:material_ui/material_ui.dart';

import 'bull_input_action.dart';
import 'input_frame.dart';

/// A framed search control with a magnifier and a muted hint.
///
/// Two modes share the look:
/// - [BullSearchBar.button] is an entry point. Its label is static text and
///   tapping it opens a search screen, so no keyboard rises where it sits.
/// - [BullSearchBar.new] is a field: typing searches in place, and a clear
///   button appears while there is a query.
class BullSearchBar extends StatefulWidget {
  /// A field that reports every change of its text through [onChanged].
  const BullSearchBar({
    super.key,
    required String this.hint,
    required String this.value,
    required ValueChanged<String> this.onChanged,
    required VoidCallback this.onCleared,
    required String this.clearTooltip,
    this.focusNode,
    this.fieldKey,
  }) : label = null,
       onTap = null;

  /// An entry point that opens search elsewhere.
  ///
  /// The icon is decorative and [label] already names the action, so the bar
  /// reports itself as a single button rather than as an icon plus a string.
  const BullSearchBar.button({
    super.key,
    required String this.label,
    required VoidCallback this.onTap,
  }) : hint = null,
       value = null,
       onChanged = null,
       onCleared = null,
       clearTooltip = null,
       focusNode = null,
       fieldKey = null;

  /// The button's text.
  final String? label;

  /// Fired when the button is tapped.
  final VoidCallback? onTap;

  /// The field's placeholder.
  final String? hint;

  /// The field's text, owned by the caller; the field follows it when it
  /// changes elsewhere (cleared by a state change, for example).
  final String? value;

  final ValueChanged<String>? onChanged;

  /// Fired by the clear button.
  final VoidCallback? onCleared;

  /// Tooltip and accessible label of the clear button.
  final String? clearTooltip;
  final FocusNode? focusNode;

  /// Key of the inner text field, for tests.
  final Key? fieldKey;

  @override
  State<BullSearchBar> createState() => _BullSearchBarState();
}

class _BullSearchBarState extends State<BullSearchBar> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.value ?? '',
  );

  @override
  void didUpdateWidget(BullSearchBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    final value = widget.value;
    if (value != null && value != _controller.text) {
      _controller.value = TextEditingValue(
        text: value,
        selection: TextSelection.collapsed(offset: value.length),
      );
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final label = widget.label;
    final onTap = widget.onTap;
    final colors = context.bull;
    final magnifier = ExcludeSemantics(
      child: BullIcon(BullIcons.search, color: colors.textMuted),
    );
    if (label != null && onTap != null) {
      return Semantics(
        button: true,
        enabled: true,
        focusable: true,
        label: label,
        onTap: onTap,
        excludeSemantics: true,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: onTap,
            excludeFromSemantics: true,
            child: InputFrame(
              leading: magnifier,
              child: Text(label, style: _hintStyle(context)),
            ),
          ),
        ),
      );
    }

    final textStyle = context.bullType.body.copyWith(
      fontWeight: FontWeight.w500,
    );
    final onCleared = widget.onCleared;
    final hint = widget.hint;
    return ListenableBuilder(
      listenable: _controller,
      builder: (context, _) => InputFrame.editable(
        valueStyle: textStyle,
        leading: Padding(
          padding: const EdgeInsetsDirectional.only(
            start: BullSpacing.sm,
            end: BullSpacing.xs,
          ),
          child: magnifier,
        ),
        action: _controller.text.isNotEmpty && onCleared != null
            ? BullInputAction(
                icon: BullIcons.close,
                tooltip:
                    widget.clearTooltip ??
                    MaterialLocalizations.of(context).deleteButtonTooltip,
                onPressed: onCleared,
              )
            : null,
        editor: (context, decoration) => Semantics(
          label: hint,
          child: TextField(
            key: widget.fieldKey,
            controller: _controller,
            focusNode: widget.focusNode,
            onChanged: widget.onChanged,
            textInputAction: TextInputAction.search,
            textAlignVertical: TextAlignVertical.top,
            style: textStyle.copyWith(color: colors.text),
            cursorColor: colors.primary,
            decoration: decoration.copyWith(
              hint: hint == null
                  ? null
                  : ExcludeSemantics(
                      child: Text(
                        hint,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: _hintStyle(context),
                      ),
                    ),
            ),
          ),
        ),
      ),
    );
  }

  static TextStyle? _hintStyle(BuildContext context) => context.bullType.body
      .copyWith(fontWeight: FontWeight.w500)
      .copyWith(color: context.bull.textMuted);
}
