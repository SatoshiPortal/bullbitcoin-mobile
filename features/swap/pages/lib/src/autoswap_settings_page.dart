import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart'
    show ScrollViewKeyboardDismissBehavior;
import 'package:primitives/primitives.dart' show BitcoinUnit, ConvertAmount;

import '../generated/l10n/swap_localizations.dart';

typedef AutoSwapTargetFieldData = ({
  String value,
  int? minimumSatsError,
  ValueChanged<String> onChanged,
});

typedef AutoSwapTriggerFieldData = ({
  String value,
  bool tooLowError,
  ValueChanged<String> onChanged,
});

typedef AutoSwapMaxFeeFieldData = ({
  String value,
  int? maximumPercentError,
  ValueChanged<String> onChanged,
});

typedef AutoSwapWalletOption = ({String value, String name});

typedef AutoSwapWalletFieldData = ({
  String? value,
  List<AutoSwapWalletOption> items,
  ValueChanged<String> onChanged,
});

/// A balance setting retains the exact edit while the caller owns denomination.
final class AutoSwapBalanceInput extends StatefulWidget {
  final String label;
  final String value;
  final BitcoinUnit unit;
  final ValueChanged<String> onChanged;
  final VoidCallback? onToggleUnit;
  final FocusNode? focusNode;
  final bool invalid;

  const AutoSwapBalanceInput({
    super.key,
    required this.label,
    required this.value,
    required this.unit,
    required this.onChanged,
    required this.onToggleUnit,
    this.focusNode,
    this.invalid = false,
  });

  @override
  State<AutoSwapBalanceInput> createState() => _AutoSwapBalanceInputState();
}

final class _AutoSwapBalanceInputState extends State<AutoSwapBalanceInput> {
  late final _controller = TextEditingController(text: widget.value);

  @override
  void didUpdateWidget(AutoSwapBalanceInput oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.value != oldWidget.value && widget.value != _controller.text) {
      _controller.text = widget.value;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final copy = BullUiLocalizations.of(context);
    final onToggle = widget.onToggleUnit;
    return BullAmountInput.quoted(
      amountController: _controller,
      focusNode: widget.focusNode,
      label: widget.label,
      code: widget.unit.code,
      decimals: widget.unit.decimals,
      invalid: widget.invalid,
      onRawChanged: widget.onChanged,
      onCodeTap: onToggle,
      codeTooltip: onToggle == null
          ? null
          : widget.unit == BitcoinUnit.btc
          ? copy.amountSwitchToSats
          : copy.amountSwitchToBtc,
    );
  }
}

class AutoSwapSettingsPage extends StatelessWidget {
  final bool loading;
  final bool ready;
  final VoidCallback onBack;
  final String? error;
  final BitcoinUnit unit;
  final VoidCallback onToggleUnit;
  final AutoSwapTargetFieldData targetBalance;
  final AutoSwapTriggerFieldData triggerBalance;
  final AutoSwapMaxFeeFieldData maximumFee;
  final AutoSwapWalletFieldData wallet;

  const AutoSwapSettingsPage({
    super.key,
    required this.loading,
    required this.ready,
    required this.onBack,
    this.error,
    required this.unit,
    required this.onToggleUnit,
    required this.targetBalance,
    required this.triggerBalance,
    required this.maximumFee,
    required this.wallet,
  });

  Widget _buildField(
    BuildContext context, {
    required String label,
    required String value,
    required String unitLabel,
    required VoidCallback? onToggleUnit,
    required String? errorText,
    required String description,
    required ValueChanged<String> onChanged,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: double.infinity,
          child: unitLabel == '%'
              ? BullInputText(
                  value: value,
                  label: label,
                  onlyNumbers: true,
                  suffixText: unitLabel,
                  error: errorText,
                  onChanged: onChanged,
                )
              : AutoSwapBalanceInput(
                  value: value,
                  label: label,
                  unit: unit,
                  invalid: errorText != null,
                  onChanged: onChanged,
                  onToggleUnit: onToggleUnit,
                ),
        ),
        if (unitLabel != '%' && errorText != null) ...[
          const Gap(8),
          BullText(
            errorText,
            style: context.bullType.label
                .copyWith(fontWeight: FontWeight.w400)
                .copyWith(color: context.bull.error),
          ),
        ],
        const Gap(4),
        BullText(
          description,
          style: context.bullType.caption.copyWith(
            color: context.bull.textMuted,
          ),
        ),
      ],
    );
  }

  Widget _buildWallet(
    BuildContext context,
    SwapLocalizations copy,
    AutoSwapWalletFieldData data,
  ) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      MergeSemantics(
        child: Semantics(
          label: copy.autoswapRecipientWalletLabel,
          child: BullDropdown<String>(
            label: copy.autoswapRecipientWalletLabel,
            items: [
              for (final item in data.items)
                BullPickerItem(value: item.value, label: item.name),
            ],
            value: data.value,
            hint: copy.autoswapRecipientWalletPlaceholderRequired,
            onChanged: data.items.isEmpty ? null : data.onChanged,
          ),
        ),
      ),
      const Gap(4),
      BullText(
        copy.autoswapRecipientWalletInfoText,
        style: context.bullType.caption.copyWith(color: context.bull.textMuted),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final copy = SwapLocalizations.of(context);
    final unitLabel = unit == BitcoinUnit.btc ? 'BTC' : 'sats';
    final targetError = switch (targetBalance.minimumSatsError) {
      final min? =>
        unit == BitcoinUnit.btc
            ? copy.autoswapMinimumThresholdErrorBtc(
                ConvertAmount.satsToBtc(min).toString(),
              )
            : copy.autoswapMinimumThresholdErrorSats('$min'),
      null => null,
    };
    final triggerError = triggerBalance.tooLowError
        ? copy.autoswapTriggerBalanceError
        : null;
    final maxFeeError = switch (maximumFee.maximumPercentError) {
      final max? => copy.autoswapMaximumFeeError('$max'),
      null => null,
    };

    return BullPageShell(
      title: copy.swapSettingsAutoSwap,
      onBack: onBack,
      progress: BullFadingLinearProgress(trigger: loading),
      scrollable: false,
      body: BullKeyboardActions(
        doneText: copy.doneButton,
        disableScroll: true,
        child: SingleChildScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          child: Column(
            crossAxisAlignment: .stretch,
            children: [
              if (error case final message?)
                BullInfoCard(
                  description: message,
                  tagColor: context.bull.error,
                  bgColor: context.bull.errorContainer,
                ),
              if (ready && !loading) ...[
                const Gap(BullSpacing.md),
                _buildField(
                  context,
                  label: copy.autoswapTargetBalanceLabel,
                  value: targetBalance.value,
                  unitLabel: unitLabel,
                  onToggleUnit: onToggleUnit,
                  errorText: targetError,
                  description: copy.autoswapBaseBalanceInfoText,
                  onChanged: targetBalance.onChanged,
                ),
                const Gap(BullSpacing.md),
                _buildField(
                  context,
                  label: copy.autoswapMaximumBalanceLabel,
                  value: triggerBalance.value,
                  unitLabel: unitLabel,
                  onToggleUnit: onToggleUnit,
                  errorText: triggerError,
                  description: copy.autoswapTriggerAtBalanceInfoText,
                  onChanged: triggerBalance.onChanged,
                ),
                const Gap(BullSpacing.md),
                _buildField(
                  context,
                  label: copy.autoswapMaxFeeLabel,
                  value: maximumFee.value,
                  unitLabel: '%',
                  onToggleUnit: null,
                  errorText: maxFeeError,
                  description: copy.autoswapMaxFeeInfoText,
                  onChanged: maximumFee.onChanged,
                ),
                const Gap(BullSpacing.md),
                _buildWallet(context, copy, wallet),
              ],
              const Gap(BullSpacing.lg),
            ],
          ),
        ),
      ),
    );
  }
}
