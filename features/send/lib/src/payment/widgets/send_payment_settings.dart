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
    required this.rbfLabel,
    required this.replaceByFee,
    required this.multipleLabel,
    required this.multipleRecipients,
    required this.coinsLabel,
    required this.onClose,
    required this.onFeeSelected,
    required this.onReplaceByFee,
    required this.onMultipleRecipients,
    this.showMultipleRecipients = true,
    required this.onCoins,
    this.onCustomFeeEdit,
    this.change,
    this.multipleCaption,
    this.coinsCaption,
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
  final bool showMultipleRecipients;
  final VoidCallback? onCoins;
  final VoidCallback? onCustomFeeEdit;
  final Widget? change;

  /// Captions under Multiple recipients and the coins row (prototype `s-adv`).
  final String? multipleCaption;
  final String? coinsCaption;

  @override
  Widget build(BuildContext context) {
    // The control's items and both lookups derive from the same entries, so
    // every name it emits resolves to a choice: the lookup stays total without
    // an assertion, and an unknown name is impossible rather than mapped to a
    // user-visible enum name.
    final choices = feeChoices.entries.toList(growable: false);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: BullSpacing.page),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Prototype `s-adv`: the title leads, Close on the right.
          Row(
            children: [
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(title, style: context.bullType.sheetTitle),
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
                  const Gap(BullSpacing.sm),
                  Row(
                    children: [
                      BullIcon(
                        BullIcons.schedule,
                        size: 14,
                        color: context.bull.textMuted,
                      ),
                      const Gap(BullSpacing.xs),
                      Expanded(
                        child: Text(
                          feeLabel.toUpperCase(),
                          style: context.bullType.sectionLabel.copyWith(
                            color: context.bull.textMuted,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const Gap(BullSpacing.xs),
                  BullSegmented(
                    outlined: true,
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
                  const Gap(BullSpacing.sm),
                  // Rows with hairlines between them (prototype `.list`).
                  BullListGroup(
                    children: [
                      _SettingSwitch(
                        label: rbfLabel,
                        value: replaceByFee,
                        onChanged: onReplaceByFee,
                      ),
                      if (showMultipleRecipients)
                        _SettingSwitch(
                          label: multipleLabel,
                          caption: multipleCaption,
                          value: multipleRecipients,
                          onChanged: onMultipleRecipients,
                        ),
                      Semantics(
                        button: true,
                        enabled: onCoins != null,
                        label: coinsLabel,
                        value: coinsCaption,
                        excludeSemantics: true,
                        onTap: onCoins,
                        child: GestureDetector(
                          onTap: onCoins,
                          child: Container(
                            color: context.bull.transparent,
                            constraints: const BoxConstraints(
                              minHeight: BullSpacing.xxl,
                            ),
                            padding: const EdgeInsets.symmetric(
                              vertical: BullSpacing.xs,
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: _Label(
                                    label: coinsLabel,
                                    caption: coinsCaption,
                                  ),
                                ),
                                BullIcon(
                                  BullIcons.chevronRight,
                                  size: 18,
                                  color: context.bull.textMuted,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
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
    required this.value,
    required this.onChanged,
    this.caption,
  });
  final String label;
  final String? caption;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) => Semantics(
    label: label,
    value: caption,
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
              child: _Label(label: label, caption: caption),
            ),
            BullSwitch(value: value, onChanged: onChanged),
          ],
        ),
      ),
    ),
  );
}

/// A row's title with its optional caption (prototype `.li .tx`).
class _Label extends StatelessWidget {
  const _Label({required this.label, this.caption});

  final String label;
  final String? caption;

  @override
  Widget build(BuildContext context) {
    final caption = this.caption;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: context.bullType.body.copyWith(fontWeight: FontWeight.w600),
        ),
        if (caption != null && caption.isNotEmpty)
          Text(
            caption,
            style: context.bullType.caption.copyWith(
              color: context.bull.textMuted,
            ),
          ),
      ],
    );
  }
}
