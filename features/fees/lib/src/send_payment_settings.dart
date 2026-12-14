import 'package:fees/fees.dart';
import 'package:bull_ui/bull_ui.dart';

/// Shared mono/multi settings content. The owner applies each change and owns
/// navigation into the custom fee and change subviews.
class SendPaymentSettings extends StatelessWidget {
  const SendPaymentSettings({
    super.key,
    required this.title,
    required this.closeLabel,
    required this.feeLabel,
    required this.feeChoices,
    required this.selectedFee,
    required this.feeDetail,
    required this.editLabel,
    this.rbfLabel = '',
    this.replaceByFee = false,
    this.multipleLabel = '',
    this.multipleRecipients = false,
    this.coinsLabel = '',
    required this.onClose,
    required this.onFeeSelected,
    this.onReplaceByFee,
    this.onMultipleRecipients,
    this.showReplaceByFee = true,
    this.showMultipleRecipients = true,
    this.showCoins = true,
    this.extraSwitches = const [],
    this.onCoins,
    this.onCustomFeeEdit,
    this.change,
  });

  final String title;
  final String closeLabel;
  final String feeLabel;
  final Map<FeeSelection, String> feeChoices;
  final FeeSelection selectedFee;
  final Widget feeDetail;
  final String editLabel;
  final String rbfLabel;
  final bool replaceByFee;
  final String multipleLabel;
  final bool multipleRecipients;
  final String coinsLabel;
  final VoidCallback onClose;
  final ValueChanged<FeeSelection> onFeeSelected;
  final ValueChanged<bool>? onReplaceByFee;
  final ValueChanged<bool>? onMultipleRecipients;

  /// False hides the switch where recipients are managed elsewhere.
  final bool showReplaceByFee;
  final bool showMultipleRecipients;
  final bool showCoins;
  final List<
    ({String title, String? subtitle, bool value, ValueChanged<bool> onChanged})
  >
  extraSwitches;
  final VoidCallback? onCoins;
  final VoidCallback? onCustomFeeEdit;
  final Widget? change;

  @override
  Widget build(BuildContext context) {
    // The control's items and both lookups derive from the same entries, so
    // every name it emits resolves to a choice: the lookup stays total without
    // an assertion, and an unknown name is impossible rather than mapped to a
    // user-visible enum name.
    final choices = feeChoices.entries.toList(growable: false);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: BullSpacing.md),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const SizedBox(width: BullSpacing.xxl),
              Expanded(
                child: Text(
                  title,
                  textAlign: TextAlign.center,
                  style: context.bullType.subtitle,
                ),
              ),
              BullInlineIconButton(
                onPressed: onClose,
                tooltip: closeLabel,
                icon: const BullIcon(BullIcons.close),
              ),
            ],
          ),
          Flexible(
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Gap(BullSpacing.md),
                  Row(
                    children: [
                      const BullIcon(BullIcons.schedule),
                      const Gap(BullSpacing.xs),
                      Expanded(
                        child: Text(feeLabel, style: context.bullType.body),
                      ),
                    ],
                  ),
                  const Gap(BullSpacing.sm),
                  BullSegmented(
                    items: {for (final choice in choices) choice.key.name},
                    initialValue: selectedFee.name,
                    labelBuilder: (value) => choices
                        .firstWhere((choice) => choice.key.name == value)
                        .value,
                    onSelected: (value) => onFeeSelected(
                      choices
                          .firstWhere((choice) => choice.key.name == value)
                          .key,
                    ),
                    height: BullSpacing.xxl,
                    fitLabels: true,
                  ),
                  const Gap(BullSpacing.xs),
                  feeDetail,
                  if (onCustomFeeEdit case final edit?)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: BullInlineTextButton(
                        onPressed: edit,
                        child: Text(
                          editLabel,
                          style: context.bullType.label.copyWith(
                            color: context.bull.primary,
                          ),
                        ),
                      ),
                    ),
                  if (change case final destination?) ...[
                    const Gap(BullSpacing.lg),
                    destination,
                  ],
                  if (showReplaceByFee ||
                      showMultipleRecipients ||
                      extraSwitches.isNotEmpty ||
                      showCoins)
                    const Gap(BullSpacing.md),
                  if (showReplaceByFee)
                    _SettingSwitch(
                      label: rbfLabel,
                      value: replaceByFee,
                      onChanged: onReplaceByFee,
                    ),
                  if (showMultipleRecipients)
                    _SettingSwitch(
                      label: multipleLabel,
                      value: multipleRecipients,
                      onChanged: onMultipleRecipients,
                    ),
                  for (final item in extraSwitches)
                    _SettingSwitch(
                      label: item.title,
                      subtitle: item.subtitle,
                      value: item.value,
                      onChanged: item.onChanged,
                    ),
                  if (showCoins)
                    Semantics(
                      button: true,
                      enabled: onCoins != null,
                      label: coinsLabel,
                      excludeSemantics: true,
                      onTap: onCoins,
                      child: GestureDetector(
                        onTap: onCoins,
                        child: Container(
                          color: context.bull.transparent,
                          constraints: const BoxConstraints(
                            minHeight: BullSpacing.xxl,
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  coinsLabel,
                                  style: context.bullType.body,
                                ),
                              ),
                              const BullIcon(BullIcons.chevronRight),
                            ],
                          ),
                        ),
                      ),
                    ),
                  const Gap(BullSpacing.lg),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SettingSwitch extends StatelessWidget {
  const _SettingSwitch({
    required this.label,
    this.subtitle,
    required this.value,
    required this.onChanged,
  });
  final String label;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final sub = subtitle;
    final hasSub = sub != null && sub.isNotEmpty;
    return Semantics(
      label: hasSub ? '$label\n$sub' : label,
      toggled: value,
      enabled: onChanged != null,
      excludeSemantics: true,
      onTap: onChanged == null ? null : () => onChanged?.call(!value),
      child: GestureDetector(
        onTap: onChanged == null ? null : () => onChanged?.call(!value),
        child: Container(
          color: context.bull.transparent,
          constraints: const BoxConstraints(minHeight: BullSpacing.xxl),
          padding: const EdgeInsets.symmetric(vertical: BullSpacing.xs),
          child: Row(
            children: [
              Expanded(
                child: hasSub
                    ? Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(label, style: context.bullType.body),
                          const Gap(BullSpacing.xxs),
                          Text(
                            sub,
                            style: context.bullType.label.copyWith(
                              fontWeight: FontWeight.w400,
                              color: context.bull.onSurfaceVariant,
                            ),
                          ),
                        ],
                      )
                    : Text(label, style: context.bullType.body),
              ),
              BullSwitch(value: value, onChanged: onChanged),
            ],
          ),
        ),
      ),
    );
  }
}
