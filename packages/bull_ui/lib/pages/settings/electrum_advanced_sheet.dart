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
  String? description,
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

/// The Electrum options editor (prototype `st-electrum-adv`): one row per
/// option with its value on the right. Saving and opening Tor belong to the
/// caller.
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
  static const double _fieldWidth = 84;

  final _stopGapNode = FocusNode();
  final _timeoutNode = FocusNode();
  final _retryNode = FocusNode();
  late final _stopGap = TextEditingController(text: widget.saved.stopGap);
  late final _timeout = TextEditingController(text: widget.saved.timeout);
  late final _retry = TextEditingController(text: widget.saved.retry);
  late bool _validateDomain = widget.saved.validateDomain;

  /// Fields whose error is shown: the ones edited, or all after a save attempt.
  final _checked = <TextEditingController>{};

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

  String? _errorOf(ElectrumAdvancedFieldCopy copy, String value) {
    final input = value.trim();
    if (input.isEmpty) return copy.empty;
    final number = int.tryParse(input);
    if (number == null) return widget.copy.invalidNumber;
    if (number < copy.min) return copy.tooLow;
    if (copy.max case final max? when number > max) return copy.tooHigh;
    return null;
  }

  void _reset() {
    setState(() {
      _checked.clear();
      _stopGap.text = widget.saved.stopGap;
      _timeout.text = widget.saved.timeout;
      _retry.text = widget.saved.retry;
      _validateDomain = widget.saved.validateDomain;
    });
    FocusScope.of(context).unfocus();
  }

  void _confirm() {
    final copy = widget.copy;
    setState(() => _checked.addAll([_stopGap, _timeout, _retry]));
    final invalid =
        _errorOf(copy.stopGap, _stopGap.text) != null ||
        _errorOf(copy.timeout, _timeout.text) != null ||
        _errorOf(copy.retry, _retry.text) != null;
    if (invalid) return;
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
    String? warning,
  }) {
    final colors = context.bull;
    final type = context.bullType;
    final error = _checked.contains(controller)
        ? _errorOf(copy, controller.text)
        : null;
    OutlineInputBorder border(Color color, [double width = 1]) =>
        OutlineInputBorder(
          borderRadius: BorderRadius.circular(context.bullShapes.input),
          borderSide: BorderSide(color: color, width: width),
        );
    final idle = error == null ? colors.outline : colors.error;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: BullSpacing.xs),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: ExcludeSemantics(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        copy.label,
                        style: type.body.copyWith(
                          color: colors.text,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (copy.description case final description?) ...[
                        const Gap(2),
                        Text(
                          description,
                          style: type.caption.copyWith(color: colors.textMuted),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const Gap(BullSpacing.sm),
              SizedBox(
                width: _fieldWidth,
                child: Semantics(
                  label: copy.label,
                  hint: copy.description,
                  child: TextField(
                    controller: controller,
                    focusNode: focusNode,
                    textInputAction: next == null
                        ? TextInputAction.done
                        : TextInputAction.next,
                    keyboardType: TextInputType.number,
                    style: type.body.copyWith(
                      color: colors.text,
                      fontWeight: FontWeight.w500,
                    ),
                    decoration: InputDecoration(
                      fillColor: colors.surfaceBright,
                      filled: true,
                      border: border(idle),
                      enabledBorder: border(idle, error == null ? 1 : 2),
                      focusedBorder: border(
                        error == null ? colors.text : colors.error,
                        2,
                      ),
                      constraints: const BoxConstraints(
                        minHeight: BullSizes.touchTarget,
                      ),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: BullSpacing.sm,
                      ),
                    ),
                    onChanged: (_) => setState(() => _checked.add(controller)),
                    onSubmitted: (_) {
                      if (next == null) {
                        _confirm();
                      } else {
                        next.requestFocus();
                      }
                    },
                  ),
                ),
              ),
            ],
          ),
          if (error != null) ...[
            const Gap(BullSpacing.xxs),
            Semantics(
              liveRegion: true,
              child: Text(
                error,
                style: type.caption.copyWith(color: colors.error),
              ),
            ),
          ],
          if (warning != null) ...[
            const Gap(BullSpacing.xs),
            BullNotice(body: warning, tone: BullNoticeTone.warning),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final copy = widget.copy;
    final colors = context.bull;
    final stopGap = int.tryParse(_stopGap.text.trim());
    final timeout = int.tryParse(_timeout.text.trim());
    // Estimate two requests per address at 10 requests per second, with a
    // 2× safety factor and four seconds of fixed overhead.
    final recommended = stopGap == null || stopGap <= 20
        ? 5
        : (4 + (2 * stopGap) / 10 * 2).clamp(5.0, 300.0).round();
    return SafeArea(
      child: BullKeyboardActions(
        doneText: copy.done,
        child: Padding(
          padding: const EdgeInsetsDirectional.only(
            start: BullSpacing.page,
            end: BullSpacing.page,
            bottom: BullSpacing.md,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              NetworkServerSheetHeader(
                title: copy.title,
                closeLabel: copy.close,
                onClose: () => Navigator.of(context).pop(),
              ),
              const Gap(BullSpacing.xxs),
              BullListGroup(
                children: [
                  _field(
                    copy.stopGap,
                    _stopGap,
                    _stopGapNode,
                    next: _timeoutNode,
                    warning: stopGap != null && stopGap > 1000
                        ? copy.highStopGap
                        : null,
                  ),
                  _field(
                    copy.timeout,
                    _timeout,
                    _timeoutNode,
                    next: _retryNode,
                    warning:
                        stopGap != null &&
                            timeout != null &&
                            timeout < recommended
                        ? copy.lowTimeout('$timeout', '$recommended')
                        : null,
                  ),
                  _field(copy.retry, _retry, _retryNode),
                  // One control: the row toggles on a tap anywhere and is
                  // announced once, as the switch with the row's title.
                  MergeSemantics(
                    child: BullListRow(
                      title: copy.validateDomain,
                      density: BullListRowDensity.compact,
                      padding: const EdgeInsets.symmetric(
                        vertical: BullSpacing.xxs,
                      ),
                      onTap: () =>
                          setState(() => _validateDomain = !_validateDomain),
                      trailing: BullSwitch(
                        value: _validateDomain,
                        onChanged: (value) =>
                            setState(() => _validateDomain = value),
                      ),
                    ),
                  ),
                  if (widget.onTor case final openTor?)
                    BullListRow(
                      icon: Icons.vpn_lock,
                      title: copy.tor,
                      density: BullListRowDensity.compact,
                      onTap: openTor,
                    ),
                ],
              ),
              if (widget.error case final error?) ...[
                const Gap(BullSpacing.xs),
                Text(
                  error,
                  style: context.bullType.caption.copyWith(color: colors.error),
                ),
              ],
              const Gap(BullSpacing.md),
              Row(
                children: [
                  Expanded(
                    child: BullButton.secondary(
                      label: copy.reset,
                      onPressed: widget.saving ? null : _reset,
                    ),
                  ),
                  const Gap(BullSpacing.xs + 2),
                  Expanded(
                    child: BullButton.primary(
                      label: copy.confirm,
                      onPressed: widget.saving ? null : _confirm,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
