import 'package:material_ui/material_ui.dart';

import '../theme/bull_icon.dart';
import '../theme/bull_theme.dart';
import '../theme/bull_tokens.dart';
import '../theme/bull_typography.dart';
import 'bull_input_action.dart';
import 'input_frame.dart';

/// A boxed value that opens a caller-owned picker or editor.
class BullSelectorField extends StatefulWidget {
  final String label;
  final String? value;
  final String hint;
  final VoidCallback onTap;
  final bool enabled;
  final String? errorText;
  final IconData indicator;
  final VoidCallback? onClear;
  final String? clearTooltip;

  const BullSelectorField({
    super.key,
    required this.label,
    this.value,
    required this.hint,
    required this.onTap,
    this.enabled = true,
    this.errorText,
    this.indicator = Icons.expand_more,
    this.onClear,
    this.clearTooltip,
  }) : assert(onClear == null || clearTooltip != null);

  @override
  State<BullSelectorField> createState() => _BullSelectorFieldState();
}

class _BullSelectorFieldState extends State<BullSelectorField> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final value = widget.value ?? widget.hint;
    final clear = widget.onClear;
    final tooltip = widget.clearTooltip;
    final showClear = clear != null && tooltip != null && widget.value != null;
    return Semantics(
      container: true,
      button: true,
      enabled: widget.enabled,
      label: widget.label,
      value: value,
      onTap: widget.enabled ? widget.onTap : null,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: widget.enabled ? widget.onTap : null,
          excludeFromSemantics: true,
          onFocusChange: (focused) => setState(() => _focused = focused),
          child: InputFrame(
            label: widget.label,
            shaded: !widget.enabled,
            focused: _focused && widget.enabled,
            error: widget.errorText,
            action: showClear
                ? BullInputAction(
                    icon: BullIcons.close,
                    tooltip: tooltip,
                    onPressed: widget.enabled ? clear : null,
                  )
                : null,
            trailing: showClear
                ? null
                : Icon(
                    widget.indicator,
                    size: BullSizes.buttonIcon,
                    color: colors.textMuted,
                  ),
            child: ExcludeSemantics(
              child: Text(
                value,
                style: context.bullType.body.copyWith(
                  color: widget.value == null && widget.enabled
                      ? colors.textMuted
                      : colors.text,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
