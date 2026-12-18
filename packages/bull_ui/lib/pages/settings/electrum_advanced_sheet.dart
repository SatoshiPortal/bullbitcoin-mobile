import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'network_server_sheet.dart';

typedef ElectrumAdvancedDraft = ({
  String stopGap,
  String timeout,
  String retry,
  bool validateDomain,
});

typedef ElectrumAdvancedFieldCopy = ({
  String label,
  String empty,
  String tooLow,
  String? tooHigh,
  int min,
  int? max,
});

typedef ElectrumAdvancedCopy = ({
  String title,
  String close,
  String done,
  String confirm,
  String reset,
  String validateDomain,
  String tor,
  String invalidNumber,
  String highStopGap,
  String Function(String timeout, String recommended) lowTimeout,
  ElectrumAdvancedFieldCopy stopGap,
  ElectrumAdvancedFieldCopy timeout,
  ElectrumAdvancedFieldCopy retry,
});

/// The Electrum options editor. Saving and opening Tor belong to the caller.
class ElectrumAdvancedSheet extends StatefulWidget {
  final ElectrumAdvancedDraft saved;
  final ElectrumAdvancedCopy copy;
  final bool saving;
  final String? error;
  final VoidCallback? onTor;
  final ValueChanged<ElectrumAdvancedDraft> onSave;

  const ElectrumAdvancedSheet({
    super.key,
    required this.saved,
    required this.copy,
    required this.saving,
    required this.error,
    required this.onTor,
    required this.onSave,
  });

  @override
  State<ElectrumAdvancedSheet> createState() => _ElectrumAdvancedSheetState();
}

class _ElectrumAdvancedSheetState extends State<ElectrumAdvancedSheet> {
  final _formKey = GlobalKey<FormState>();
  final _stopGapNode = FocusNode();
  final _timeoutNode = FocusNode();
  final _retryNode = FocusNode();
  late final _stopGap = TextEditingController(text: widget.saved.stopGap);
  late final _timeout = TextEditingController(text: widget.saved.timeout);
  late final _retry = TextEditingController(text: widget.saved.retry);
  late bool _validateDomain = widget.saved.validateDomain;

  @override
  void dispose() {
    _stopGap.dispose();
    _timeout.dispose();
    _retry.dispose();
    _stopGapNode.dispose();
    _timeoutNode.dispose();
    _retryNode.dispose();
    super.dispose();
  }

  void _reset() {
    _formKey.currentState?.reset();
    setState(() {
      _stopGap.text = widget.saved.stopGap;
      _timeout.text = widget.saved.timeout;
      _retry.text = widget.saved.retry;
      _validateDomain = widget.saved.validateDomain;
    });
    FocusScope.of(context).unfocus();
  }

  void _confirm() {
    if (_formKey.currentState?.validate() != true) return;
    FocusScope.of(context).unfocus();
    widget.onSave((
      stopGap: _stopGap.text.trim(),
      timeout: _timeout.text.trim(),
      retry: _retry.text.trim(),
      validateDomain: _validateDomain,
    ));
  }

  Widget _field(
    ElectrumAdvancedFieldCopy copy,
    TextEditingController controller,
    FocusNode focusNode, {
    FocusNode? next,
  }) {
    OutlineInputBorder border([double alpha = 1]) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(context.bullShapes.input),
      borderSide: BorderSide(
        color: context.bull.border.withValues(alpha: alpha),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ExcludeSemantics(
          child: Text(
            copy.label,
            style: context.bullType.body.copyWith(fontWeight: FontWeight.w600),
          ),
        ),
        const SizedBox(height: 8),
        Semantics(
          label: copy.label,
          child: TextFormField(
            controller: controller,
            focusNode: focusNode,
            textInputAction: next == null
                ? TextInputAction.done
                : TextInputAction.next,
            keyboardType: TextInputType.number,
            style: context.bullType.body.copyWith(fontWeight: FontWeight.w500),
            decoration: InputDecoration(
              hint: ExcludeSemantics(
                child: Text(
                  copy.label,
                  style: context.bullType.body.copyWith(
                    color: context.bull.textMuted,
                  ),
                ),
              ),
              fillColor: context.bull.surface,
              filled: true,
              border: border(),
              enabledBorder: border(),
              disabledBorder: border(0.5),
              contentPadding: const EdgeInsets.symmetric(horizontal: 16),
            ),
            onChanged: (_) => setState(() {}),
            validator: (value) {
              final input = value?.trim() ?? '';
              if (input.isEmpty) return copy.empty;
              final number = int.tryParse(input);
              if (number == null) return widget.copy.invalidNumber;
              if (number < copy.min) return copy.tooLow;
              if (copy.max case final max? when number > max) {
                return copy.tooHigh;
              }
              return null;
            },
            onFieldSubmitted: (_) {
              if (next == null) {
                _confirm();
              } else {
                next.requestFocus();
              }
            },
          ),
        ),
      ],
    );
  }

  Widget _warning(String message) => Column(
    children: [
      const SizedBox(height: 8),
      BullInfoCard(
        description: message,
        tagColor: context.bull.tertiary,
        bgColor: context.bull.tertiaryContainer,
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final copy = widget.copy;
    final stopGap = int.tryParse(_stopGap.text.trim());
    final timeout = int.tryParse(_timeout.text.trim());
    // Estimate two requests per address at 10 requests per second, with a
    // 2× safety factor and four seconds of fixed overhead.
    final recommended = stopGap == null || stopGap <= 20
        ? 5
        : (4 + (2 * stopGap) / 10 * 2).clamp(5.0, 300.0).round();
    final buttonStyle = context.bullType.subtitle.copyWith(
      fontWeight: FontWeight.w700,
    );
    return SafeArea(
      child: BullKeyboardActions(
        doneText: copy.done,
        child: Form(
          key: _formKey,
          autovalidateMode: AutovalidateMode.onUserInteraction,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                NetworkServerSheetHeader(
                  title: copy.title,
                  closeLabel: copy.close,
                  onClose: () => Navigator.of(context).pop(),
                ),
                const SizedBox(height: 8),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _field(
                      copy.stopGap,
                      _stopGap,
                      _stopGapNode,
                      next: _timeoutNode,
                    ),
                    if (stopGap != null && stopGap > 1000)
                      _warning(copy.highStopGap),
                    const SizedBox(height: 12),
                    _field(
                      copy.timeout,
                      _timeout,
                      _timeoutNode,
                      next: _retryNode,
                    ),
                    if (stopGap != null &&
                        timeout != null &&
                        timeout < recommended)
                      _warning(copy.lowTimeout('$timeout', '$recommended')),
                    const SizedBox(height: 12),
                    _field(copy.retry, _retry, _retryNode),
                    const SizedBox(height: 12),
                    SwitchListTile(
                      shape: const RoundedRectangleBorder(
                        side: BorderSide.none,
                      ),
                      tileColor: context.bull.transparent,
                      title: Text(copy.validateDomain),
                      contentPadding: EdgeInsets.zero,
                      value: _validateDomain,
                      onChanged: (value) =>
                          setState(() => _validateDomain = value),
                    ),
                    if (widget.onTor case final openTor?)
                      Column(
                        children: [
                          const SizedBox(height: 8),
                          BullSettingsEntryItem(
                            icon: Icons.vpn_lock,
                            title: copy.tor,
                            onTap: openTor,
                          ),
                        ],
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                if (widget.error case final error?) ...[
                  Text(
                    error,
                    style: context.bullType.label.copyWith(
                      fontWeight: FontWeight.w400,
                      color: context.bull.error,
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
                Row(
                  children: [
                    Expanded(
                      child: BullButton.secondary(
                        size: BullButtonSize.small,
                        label: copy.reset,
                        onPressed: widget.saving ? null : _reset,
                        textStyle: buttonStyle,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: BullButton.primary(
                        size: BullButtonSize.small,
                        label: copy.confirm,
                        onPressed: widget.saving ? null : _confirm,
                        textStyle: buttonStyle,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
