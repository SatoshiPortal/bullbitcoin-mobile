import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'network_server_sheet.dart';
import '../generated/l10n/network_localizations.dart';

typedef ElectrumAdvancedDraft = ({
  String stopGap,
  String timeout,
  String retry,
  bool validateDomain,
});

typedef _FieldSpec = ({
  String label,
  String? description,
  String empty,
  String tooLow,
  String? tooHigh,
  int min,
  int? max,
});

/// The Electrum options editor. Saving and opening Tor belong to the caller.
class ElectrumAdvancedSheet extends StatefulWidget {
  final ElectrumAdvancedDraft saved;
  final int stopGapMax;
  final int timeoutMax;
  final bool saving;
  final String? error;
  final VoidCallback? onTor;
  final ValueChanged<ElectrumAdvancedDraft> onSave;

  const ElectrumAdvancedSheet({
    super.key,
    required this.saved,
    required this.stopGapMax,
    required this.timeoutMax,
    required this.saving,
    required this.error,
    required this.onTor,
    required this.onSave,
  });

  @override
  State<ElectrumAdvancedSheet> createState() => _ElectrumAdvancedSheetState();
}

class _ElectrumAdvancedSheetState extends State<ElectrumAdvancedSheet> {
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

  _FieldSpec get _stopGapSpec {
    final copy = NetworkLocalizations.of(context);
    return (
      label: copy.electrumStopGap,
      description: copy.electrumStopGapDescription,
      empty: copy.electrumStopGapEmptyError,
      tooLow: copy.electrumStopGapNegativeError,
      tooHigh: copy.electrumStopGapTooHighError('${widget.stopGapMax}'),
      min: 0,
      max: widget.stopGapMax,
    );
  }

  _FieldSpec get _timeoutSpec {
    final copy = NetworkLocalizations.of(context);
    return (
      label: copy.electrumTimeout,
      description: null,
      empty: copy.electrumTimeoutEmptyError,
      tooLow: copy.electrumTimeoutPositiveError,
      tooHigh: copy.electrumTimeoutTooHighError('${widget.timeoutMax}'),
      min: 1,
      max: widget.timeoutMax,
    );
  }

  _FieldSpec get _retrySpec {
    final copy = NetworkLocalizations.of(context);
    return (
      label: copy.electrumRetryCount,
      description: null,
      empty: copy.electrumRetryCountEmptyError,
      tooLow: copy.electrumRetryCountNegativeError,
      tooHigh: null,
      min: 0,
      max: null,
    );
  }

  String? _errorOf(_FieldSpec copy, String value) {
    final input = value.trim();
    if (input.isEmpty) return copy.empty;
    final number = int.tryParse(input);
    if (number == null) {
      return NetworkLocalizations.of(context).electrumInvalidNumberError;
    }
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
    setState(() => _checked.addAll([_stopGap, _timeout, _retry]));
    final invalid =
        _errorOf(_stopGapSpec, _stopGap.text) != null ||
        _errorOf(_timeoutSpec, _timeout.text) != null ||
        _errorOf(_retrySpec, _retry.text) != null;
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
    _FieldSpec copy,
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        BullTextFormField(
          labelText: copy.label,
          controller: controller,
          focusNode: focusNode,
          textInputAction: next == null
              ? TextInputAction.done
              : TextInputAction.next,
          keyboardType: TextInputType.number,
          errorText: error,
          style: type.body.copyWith(color: colors.text),
          onChanged: (_) => setState(() => _checked.add(controller)),
          onFieldSubmitted: (_) {
            if (next == null) {
              _confirm();
            } else {
              next.requestFocus();
            }
          },
        ),
        if (copy.description case final description?) ...[
          const Gap(BullSpacing.xxs),
          Text(
            description,
            style: type.caption.copyWith(color: colors.textMuted),
          ),
        ],
        if (warning != null) ...[
          const Gap(BullSpacing.xs),
          BullNotice(body: warning, tone: BullNoticeTone.warning),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final copy = NetworkLocalizations.of(context);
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
        doneText: copy.doneButton,
        child: SingleChildScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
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
                  title: copy.electrumAdvancedOptions,
                  closeLabel: copy.electrumCloseTooltip,
                  onClose: () => Navigator.of(context).pop(),
                ),
                const Gap(BullSpacing.xxs),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _field(
                      _stopGapSpec,
                      _stopGap,
                      _stopGapNode,
                      next: _timeoutNode,
                      warning: stopGap != null && stopGap > 1000
                          ? copy.electrumStopGapHighWarning
                          : null,
                    ),
                    const Gap(BullSpacing.md),
                    _field(
                      _timeoutSpec,
                      _timeout,
                      _timeoutNode,
                      next: _retryNode,
                      warning:
                          stopGap != null &&
                              timeout != null &&
                              timeout < recommended
                          ? copy.electrumTimeoutWarning(
                              '$timeout',
                              '$recommended',
                            )
                          : null,
                    ),
                    const Gap(BullSpacing.md),
                    _field(_retrySpec, _retry, _retryNode),
                    const Gap(BullSpacing.md),
                    // One control: the row toggles on a tap anywhere and is
                    // announced once, as the switch with the row's title.
                    BullSwitchField(
                      label: copy.electrumValidateDomain,
                      value: _validateDomain,
                      onChanged: (value) =>
                          setState(() => _validateDomain = value),
                    ),
                    if (widget.onTor case final openTor?) ...[
                      const Gap(BullSpacing.md),
                      BullListRow(
                        icon: Icons.vpn_lock,
                        title: copy.torTitle,
                        density: BullListRowDensity.compact,
                        onTap: openTor,
                      ),
                    ],
                  ],
                ),
                if (widget.error case final error?) ...[
                  const Gap(BullSpacing.xs),
                  Text(
                    error,
                    style: context.bullType.caption.copyWith(
                      color: colors.error,
                    ),
                  ),
                ],
                const Gap(BullSpacing.md),
                Row(
                  children: [
                    Expanded(
                      child: BullButton.secondary(
                        label: copy.electrumReset,
                        onPressed: widget.saving ? null : _reset,
                      ),
                    ),
                    const Gap(BullSpacing.xs + 2),
                    Expanded(
                      child: BullButton.primary(
                        label: copy.networkServerSave,
                        onPressed: widget.saving ? null : _confirm,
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
